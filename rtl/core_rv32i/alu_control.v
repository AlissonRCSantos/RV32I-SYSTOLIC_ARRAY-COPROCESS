`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// alu_control (estagio EX) - ALUOp + funct3 + funct7[5] -> codigo da ALU
// Codigos da ALU = {funct7[5], funct3} (ver alu.v)
// -----------------------------------------------------------------------------
module alu_control (
    input  wire [1:0] alu_op_i,    // 00 ADD | 01 SUB | 10 tipo R | 11 tipo I
    input  wire [2:0] funct3_i,
    input  wire       funct7_5_i,
    output reg  [3:0] alu_ctrl_o
);
    always @(*) begin
        case (alu_op_i)
            2'b00:   alu_ctrl_o = 4'b0000;                       // ADD
            2'b01:   alu_ctrl_o = 4'b1000;                       // SUB
            2'b10:   alu_ctrl_o = {(funct3_i == 3'b000 || funct3_i == 3'b101) ? funct7_5_i : 1'b0,
                                   funct3_i};                    // tipo R: SUB/SRA usam funct7[5]
            default: alu_ctrl_o = {(funct3_i == 3'b101) ? funct7_5_i : 1'b0,
                                   funct3_i};                    // tipo I: so SRAI usa funct7[5]
        endcase
    end
endmodule
