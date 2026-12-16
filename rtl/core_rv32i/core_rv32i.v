`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// core_rv32i - RV32I + Zicsr + M-Mode (interrupcao externa), pipeline 5 estagios
// Harvard: imem_* (instrucoes) e dmem_* (memory_front_end). Interface conforme
// a "Especificacao de Microarquitetura - Core RV32I" (secao 7).
//
// IMEM_SYNC = 0 : IMEM combinacional (rdata no mesmo ciclo do addr)
// IMEM_SYNC = 1 : IMEM/BRAM sincrona (rdata no ciclo seguinte); imem_addr_o
//                 recebe o next_pc antes do registrador de PC e imem_en_o=0
//                 durante stall para segurar a instrucao atual.
// Acessos de dados devem ser alinhados ao tamanho (LH/SH em multiplo de 2,
// LW/SW em multiplo de 4).
// -----------------------------------------------------------------------------
module core_rv32i #(
    parameter IMEM_SYNC = 0
) (
    input  wire        clk_i,
    input  wire        rst_n_i,

    // Memoria de instrucoes
    output wire        imem_en_o,
    output wire [31:0] imem_addr_o,
    input  wire [31:0] imem_rdata_i,

    // Memoria de dados / MMIO (memory_front_end)
    output wire        dmem_req_o,
    output wire        dmem_we_o,
    output wire [3:0]  dmem_be_o,
    output wire [31:0] dmem_addr_o,
    output wire [31:0] dmem_wdata_o,
    input  wire [31:0] dmem_rdata_i,
    input  wire        dmem_ready_i,

    // Interrupcao externa (nivel, ativo alto)
    input  wire        irq_i
);
    // ------------------------------------------------------------------ sinais
    // IF
    wire [31:0] if_pc, if_pc4, next_pc, if_instr;
    // ID
    wire [31:0] id_pc, id_pc4, id_instr, id_imm, id_rs1_data, id_rs2_data;
    wire        id_valid;
    wire [4:0]  id_rs1_addr;
    wire [1:0]  id_alu_op, id_reg_sel;
    wire        id_rs1_sel, id_rs2_sel, id_reg_we, id_mem_we, id_mem_re;
    wire        id_is_branch, id_is_jal, id_is_jalr, id_is_csr, id_is_mret, id_rs1_zero;
    // EX
    wire        ex_valid;
    wire [31:0] ex_pc, ex_pc4, ex_rs1_data, ex_rs2_data, ex_imm;
    wire [4:0]  ex_rs1_addr, ex_rs2_addr, ex_rd;
    wire [2:0]  ex_funct3;
    wire        ex_funct7_5;
    wire [11:0] ex_csr_addr;
    wire [1:0]  ex_alu_op, ex_reg_sel;
    wire        ex_rs1_sel, ex_rs2_sel, ex_mem_we, ex_mem_re, ex_reg_we;
    wire        ex_is_branch, ex_is_jal, ex_is_jalr, ex_is_csr, ex_is_mret;
    wire [1:0]  fwd_sel_a, fwd_sel_b;
    wire [31:0] fwd_a, fwd_b, alu_a, alu_b, alu_result, ex_result, mem_fwd;
    wire [3:0]  alu_ctrl;
    wire        alu_zero, alu_neg, alu_carry, alu_ovf;
    wire        branch_taken, br_redirect;
    wire [31:0] br_target;
    wire [31:0] csr_rdata, csr_mtvec, csr_mepc;
    wire        csr_int_pending;
    // MEM
    wire [31:0] mem_result, mem_store_data, mem_pc4, mem_load_data;
    wire [4:0]  mem_rd;
    wire [2:0]  mem_funct3;
    wire        mem_mem_we, mem_mem_re, mem_reg_we;
    wire [1:0]  mem_reg_sel;
    // WB
    wire [31:0] wb_rdata, wb_result, wb_pc4;
    reg  [31:0] wb_data;
    wire [4:0]  wb_rd;
    wire        wb_reg_we;
    wire [1:0]  wb_reg_sel;
    // Controle global
    wire load_use, pc_stall, ifid_stall, idex_stall, exmem_stall, memwb_stall;
    wire ifid_flush, idex_flush, exmem_flush;
    wire mem_stall, redirect, trap_take, mret_fire, csr_we;
    wire [31:0] trap_epc;

    // =============================================================== IF
    assign if_pc4 = if_pc + 32'd4;

    pc_reg u_pc (.clk_i(clk_i), .rst_n_i(rst_n_i), .pc_en_i(!pc_stall),
                 .pc_next_i(next_pc), .pc_o(if_pc));

    // PC mux: trap > MRET > desvio/salto > PC+4
    assign next_pc = csr_int_pending ? csr_mtvec :
                     ex_is_mret      ? csr_mepc  :
                     br_redirect     ? br_target : if_pc4;

    assign imem_en_o   = !ifid_stall;
    assign imem_addr_o = (IMEM_SYNC != 0 && !pc_stall) ? {next_pc[31:2], 2'b00}
                                                       : {if_pc[31:2], 2'b00};
    assign if_instr    = imem_rdata_i;

    pipe_if_id u_if_id (.clk_i(clk_i), .rst_n_i(rst_n_i), .en_i(!ifid_stall), .clr_i(ifid_flush),
        .pc_i(if_pc), .pc_plus_4_i(if_pc4), .inst_i(if_instr),
        .pc_o(id_pc), .pc_plus_4_o(id_pc4), .inst_o(id_instr), .valid_o(id_valid));

    // =============================================================== ID
    control_unit u_ctrl (.instr_i(id_instr), .alu_op_o(id_alu_op), .rs1_sel_o(id_rs1_sel),
        .rs2_sel_o(id_rs2_sel), .reg_we_o(id_reg_we), .reg_sel_o(id_reg_sel),
        .mem_we_o(id_mem_we), .mem_re_o(id_mem_re), .is_branch_o(id_is_branch),
        .is_jal_o(id_is_jal), .is_jalr_o(id_is_jalr), .is_csr_o(id_is_csr),
        .is_mret_o(id_is_mret), .rs1_zero_o(id_rs1_zero));

    imm_gen u_imm (.instr_i(id_instr), .imm_o(id_imm));

    assign id_rs1_addr = id_rs1_zero ? 5'd0 : id_instr[19:15];   // LUI: A = x0

    reg_file #(.DATA_WIDTH(32), .ADDR_WIDTH(5), .REG_COUNT(32)) u_rf (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .we_i(wb_reg_we), .wr_addr_i(wb_rd), .wr_data_i(wb_data),
        .rs1_addr_i(id_rs1_addr), .rs2_addr_i(id_instr[24:20]),
        .rs1_data_o(id_rs1_data), .rs2_data_o(id_rs2_data));

    pipe_id_ex u_id_ex (.clk_i(clk_i), .rst_n_i(rst_n_i), .en_i(!idex_stall), .clr_i(idex_flush),
        .valid_i(id_valid),
        .pc_i(id_pc), .pc_plus_4_i(id_pc4), .rs1_data_i(id_rs1_data), .rs2_data_i(id_rs2_data), .imm_i(id_imm),
        .rs1_addr_i(id_rs1_addr), .rs2_addr_i(id_instr[24:20]), .rd_addr_i(id_instr[11:7]),
        .funct3_i(id_instr[14:12]), .funct7_5_i(id_instr[30]), .csr_addr_i(id_instr[31:20]),
        .alu_op_i(id_alu_op), .rs1_sel_i(id_rs1_sel), .rs2_sel_i(id_rs2_sel),
        .mem_we_i(id_mem_we), .mem_re_i(id_mem_re), .reg_we_i(id_reg_we), .reg_sel_i(id_reg_sel),
        .is_branch_i(id_is_branch), .is_jal_i(id_is_jal), .is_jalr_i(id_is_jalr),
        .is_csr_i(id_is_csr), .is_mret_i(id_is_mret),
        .valid_o(ex_valid),
        .pc_o(ex_pc), .pc_plus_4_o(ex_pc4), .rs1_data_o(ex_rs1_data), .rs2_data_o(ex_rs2_data), .imm_o(ex_imm),
        .rs1_addr_o(ex_rs1_addr), .rs2_addr_o(ex_rs2_addr), .rd_addr_o(ex_rd),
        .funct3_o(ex_funct3), .funct7_5_o(ex_funct7_5), .csr_addr_o(ex_csr_addr),
        .alu_op_o(ex_alu_op), .rs1_sel_o(ex_rs1_sel), .rs2_sel_o(ex_rs2_sel),
        .mem_we_o(ex_mem_we), .mem_re_o(ex_mem_re), .reg_we_o(ex_reg_we), .reg_sel_o(ex_reg_sel),
        .is_branch_o(ex_is_branch), .is_jal_o(ex_is_jal), .is_jalr_o(ex_is_jalr),
        .is_csr_o(ex_is_csr), .is_mret_o(ex_is_mret));

    // =============================================================== EX
    forwarding_control u_fwd (.ex_rs1_addr_i(ex_rs1_addr), .ex_rs2_addr_i(ex_rs2_addr),
        .exmem_reg_we_i(mem_reg_we), .exmem_is_load_i(mem_reg_sel == 2'b01), .exmem_rd_i(mem_rd),
        .memwb_reg_we_i(wb_reg_we), .memwb_rd_i(wb_rd),
        .forward_a_o(fwd_sel_a), .forward_b_o(fwd_sel_b));

    assign mem_fwd = (mem_reg_sel == 2'b10) ? mem_pc4 : mem_result;
    assign fwd_a = (fwd_sel_a == 2'b10) ? mem_fwd : (fwd_sel_a == 2'b01) ? wb_data : ex_rs1_data;
    assign fwd_b = (fwd_sel_b == 2'b10) ? mem_fwd : (fwd_sel_b == 2'b01) ? wb_data : ex_rs2_data;

    assign alu_a = ex_rs1_sel ? ex_pc  : fwd_a;
    assign alu_b = ex_rs2_sel ? ex_imm : fwd_b;

    alu_control u_alu_ctrl (.alu_op_i(ex_alu_op), .funct3_i(ex_funct3), .funct7_5_i(ex_funct7_5),
                            .alu_ctrl_o(alu_ctrl));
    alu #(.WIDTH(32), .REG_N(32), .REG_ADDR(5)) u_alu (.a_i(alu_a), .b_i(alu_b), .alu_op_i(alu_ctrl),
        .result_o(alu_result), .zero_o(alu_zero), .negative_o(alu_neg),
        .carry_o(alu_carry), .overflow_o(alu_ovf));

    branch_unit u_branch (.is_branch_i(ex_is_branch), .is_jal_i(ex_is_jal), .is_jalr_i(ex_is_jalr),
        .funct3_i(ex_funct3), .rs1_i(fwd_a), .rs2_i(fwd_b), .pc_i(ex_pc), .imm_i(ex_imm),
        .branch_taken_o(branch_taken), .redirect_o(br_redirect), .target_o(br_target));

    // ---- CSR / interrupcao
    assign mem_stall = dmem_req_o & ~dmem_ready_i;
    assign trap_take = csr_int_pending & ~mem_stall;
    assign mret_fire = ex_is_mret & ~mem_stall & ~trap_take;
    // CSRRW/CSRRWI sempre escrevem; CSRRS/CSRRSI so escrevem se rs1/uimm != 0
    assign csr_we    = ex_is_csr & ~mem_stall & ~trap_take &
                       ((ex_funct3[1:0] == 2'b01) | (ex_rs1_addr != 5'd0));
    // PC da instrucao valida mais antiga ainda nao concluida (EX > ID > IF)
    assign trap_epc  = ex_valid ? ex_pc : (id_valid ? id_pc : if_pc);

    csr_unit u_csr (.clk_i(clk_i), .rst_n_i(rst_n_i), .irq_i(irq_i),
        .csr_addr_i(ex_csr_addr), .csr_op_i(ex_funct3[1:0]),
        .csr_wsrc_i(ex_funct3[2] ? ex_imm : fwd_a), .csr_we_i(csr_we), .csr_rdata_o(csr_rdata),
        .trap_i(trap_take), .trap_epc_i(trap_epc), .mret_i(mret_fire),
        .int_pending_o(csr_int_pending), .mtvec_o(csr_mtvec), .mepc_o(csr_mepc));

    // Valor que segue pelo campo "alu_result": ALU ou valor antigo do CSR
    assign ex_result = ex_is_csr ? csr_rdata : alu_result;

    // ---- hazards
    assign redirect = csr_int_pending | ex_is_mret | br_redirect;
    hazard_control u_hazard (.idex_valid_i(ex_valid), .idex_is_load_i(ex_mem_re), .idex_rd_i(ex_rd),
        .ifid_instr_i(id_instr), .ifid_valid_i(id_valid), .redirect_i(redirect), .trap_i(csr_int_pending),
        .mem_stall_i(mem_stall), .load_use_o(load_use), .pc_stall_o(pc_stall),
        .ifid_stall_o(ifid_stall), .idex_stall_o(idex_stall), .exmem_stall_o(exmem_stall),
        .memwb_stall_o(memwb_stall), .ifid_flush_o(ifid_flush), .idex_flush_o(idex_flush),
        .exmem_flush_o(exmem_flush));

    pipe_ex_mem u_ex_mem (.clk_i(clk_i), .rst_n_i(rst_n_i), .en_i(!exmem_stall), .clr_i(exmem_flush),
        .alu_result_i(ex_result), .rs2_data_i(fwd_b), .pc_plus_4_i(ex_pc4), .rd_addr_i(ex_rd),
        .funct3_i(ex_funct3), .mem_we_i(ex_mem_we), .mem_re_i(ex_mem_re),
        .reg_we_i(ex_reg_we), .reg_sel_i(ex_reg_sel),
        .alu_result_o(mem_result), .rs2_data_o(mem_store_data), .pc_plus_4_o(mem_pc4), .rd_addr_o(mem_rd),
        .funct3_o(mem_funct3), .mem_we_o(mem_mem_we), .mem_re_o(mem_mem_re),
        .reg_we_o(mem_reg_we), .reg_sel_o(mem_reg_sel));

    // =============================================================== MEM
    lsu u_lsu (.mem_we_i(mem_mem_we), .mem_re_i(mem_mem_re), .funct3_i(mem_funct3),
        .addr_i(mem_result), .wdata_i(mem_store_data), .rdata_i(dmem_rdata_i),
        .dmem_req_o(dmem_req_o), .dmem_we_o(dmem_we_o), .dmem_be_o(dmem_be_o),
        .dmem_addr_o(dmem_addr_o), .dmem_wdata_o(dmem_wdata_o), .load_data_o(mem_load_data));

    pipe_mem_wb u_mem_wb (.clk_i(clk_i), .rst_n_i(rst_n_i), .en_i(!memwb_stall), .clr_i(1'b0),
        .mem_read_data_i(mem_load_data), .alu_result_i(mem_result), .pc_plus_4_i(mem_pc4),
        .rd_addr_i(mem_rd), .reg_we_i(mem_reg_we), .reg_sel_i(mem_reg_sel),
        .mem_read_data_o(wb_rdata), .alu_result_o(wb_result), .pc_plus_4_o(wb_pc4),
        .rd_addr_o(wb_rd), .reg_we_o(wb_reg_we), .reg_sel_o(wb_reg_sel));

    // =============================================================== WB
    always @(*) begin
        case (wb_reg_sel)
            2'b00:   wb_data = wb_result;   // ALU
            2'b01:   wb_data = wb_rdata;    // memoria (load)
            2'b10:   wb_data = wb_pc4;      // JAL/JALR
            default: wb_data = wb_result;   // 11: valor antigo do CSR (via campo alu_result)
        endcase
    end
endmodule
