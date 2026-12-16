`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// hazard_control
//  - Load-use: 1 bolha (stall PC/IF-ID + flush ID/EX)
//  - Redirect (desvio tomado, JAL, JALR, MRET, trap): flush IF/ID e ID/EX
//    (penalidade de 2 ciclos); em trap tambem limpa EX/MEM (a instrucao em EX
//    ainda nao foi concluida e sera reexecutada apos o MRET)
//  - Stall global por memoria (dmem_req && !dmem_ready): congela todo o
//    pipeline; flushes sao suprimidos enquanto congelado
// -----------------------------------------------------------------------------
module hazard_control (
    input  wire        idex_valid_i,
    input  wire        idex_is_load_i,
    input  wire [4:0]  idex_rd_i,
    input  wire [31:0] ifid_instr_i,
    input  wire        ifid_valid_i,
    input  wire        redirect_i,     // desvio/JAL/JALR/MRET/trap resolvido em EX
    input  wire        trap_i,
    input  wire        mem_stall_i,
    output wire        load_use_o,
    output wire        pc_stall_o,
    output wire        ifid_stall_o,
    output wire        idex_stall_o,
    output wire        exmem_stall_o,
    output wire        memwb_stall_o,
    output wire        ifid_flush_o,
    output wire        idex_flush_o,
    output wire        exmem_flush_o
);
    wire [6:0] opcode = ifid_instr_i[6:0];
    wire [2:0] funct3 = ifid_instr_i[14:12];
    wire csr_reg = (opcode == 7'b1110011) && (funct3 == 3'b001 || funct3 == 3'b010);
    wire uses_rs1 = (opcode == 7'b0110011) || (opcode == 7'b0010011) ||
                    (opcode == 7'b0000011) || (opcode == 7'b0100011) ||
                    (opcode == 7'b1100011) || (opcode == 7'b1100111) || csr_reg;
    wire uses_rs2 = (opcode == 7'b0110011) || (opcode == 7'b0100011) ||
                    (opcode == 7'b1100011);

    wire load_use = idex_valid_i && idex_is_load_i && (idex_rd_i != 5'd0) && ifid_valid_i &&
                    ((uses_rs1 && (ifid_instr_i[19:15] == idex_rd_i)) ||
                     (uses_rs2 && (ifid_instr_i[24:20] == idex_rd_i)));

    assign load_use_o    = load_use;
    assign pc_stall_o    = mem_stall_i || (load_use && !redirect_i);
    assign ifid_stall_o  = mem_stall_i || (load_use && !redirect_i);
    assign idex_stall_o  = mem_stall_i;
    assign exmem_stall_o = mem_stall_i;
    assign memwb_stall_o = mem_stall_i;
    assign ifid_flush_o  = !mem_stall_i && redirect_i;
    assign idex_flush_o  = !mem_stall_i && (redirect_i || load_use);
    assign exmem_flush_o = !mem_stall_i && trap_i;
endmodule
