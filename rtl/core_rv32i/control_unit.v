`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// control_unit (estagio ID) - decodificador principal RV32I + Zicsr + MRET
//   alu_op_o: 00 = ADD | 01 = SUB (branch) | 10 = tipo R | 11 = tipo I
//   reg_sel_o: 00 = ALU | 01 = memoria | 10 = PC+4 | 11 = valor antigo do CSR
// -----------------------------------------------------------------------------
module control_unit (
    input  wire [31:0] instr_i,
    output reg  [1:0]  alu_op_o,
    output reg         rs1_sel_o,    // 1: operando A da ALU = PC
    output reg         rs2_sel_o,    // 1: operando B da ALU = imediato
    output reg         reg_we_o,
    output reg  [1:0]  reg_sel_o,
    output reg         mem_we_o,     // store
    output reg         mem_re_o,     // load
    output reg         is_branch_o,
    output reg         is_jal_o,
    output reg         is_jalr_o,
    output reg         is_csr_o,     // CSRRW/CSRRS/CSRRWI/CSRRSI
    output reg         is_mret_o,
    output reg         rs1_zero_o    // LUI: operando A = x0 (campo rs1 da instrucao e imediato)
);
    wire [6:0] opcode = instr_i[6:0];
    wire [2:0] funct3 = instr_i[14:12];

    always @(*) begin
        alu_op_o = 2'b00; rs1_sel_o = 1'b0; rs2_sel_o = 1'b0;
        reg_we_o = 1'b0;  reg_sel_o = 2'b00;
        mem_we_o = 1'b0;  mem_re_o  = 1'b0;
        is_branch_o = 1'b0; is_jal_o = 1'b0; is_jalr_o = 1'b0;
        is_csr_o = 1'b0;  is_mret_o = 1'b0; rs1_zero_o = 1'b0;

        case (opcode)
            7'b0110111: begin // LUI  : rd = 0 + imm
                reg_we_o = 1'b1; rs2_sel_o = 1'b1; rs1_zero_o = 1'b1;
            end
            7'b0010111: begin // AUIPC: rd = PC + imm
                reg_we_o = 1'b1; rs1_sel_o = 1'b1; rs2_sel_o = 1'b1;
            end
            7'b1101111: begin // JAL
                reg_we_o = 1'b1; reg_sel_o = 2'b10; is_jal_o = 1'b1;
            end
            7'b1100111: begin // JALR
                reg_we_o = 1'b1; reg_sel_o = 2'b10; is_jalr_o = 1'b1;
                rs2_sel_o = 1'b1;
            end
            7'b1100011: begin // BRANCH
                alu_op_o = 2'b01; is_branch_o = 1'b1;
            end
            7'b0000011: begin // LOAD
                reg_we_o = 1'b1; reg_sel_o = 2'b01; mem_re_o = 1'b1; rs2_sel_o = 1'b1;
            end
            7'b0100011: begin // STORE
                mem_we_o = 1'b1; rs2_sel_o = 1'b1;
            end
            7'b0010011: begin // OP-IMM
                reg_we_o = 1'b1; rs2_sel_o = 1'b1; alu_op_o = 2'b11;
            end
            7'b0110011: begin // OP
                reg_we_o = 1'b1; alu_op_o = 2'b10;
            end
            7'b1110011: begin // SYSTEM
                if (funct3 == 3'b000) begin
                    if (instr_i[31:20] == 12'h302) is_mret_o = 1'b1; // MRET
                end else if (funct3 == 3'b001 || funct3 == 3'b010 ||
                             funct3 == 3'b101 || funct3 == 3'b110) begin
                    is_csr_o = 1'b1; reg_we_o = 1'b1; reg_sel_o = 2'b11;
                end
            end
            default: ; // FENCE e demais: comportam-se como NOP
        endcase
    end
endmodule
