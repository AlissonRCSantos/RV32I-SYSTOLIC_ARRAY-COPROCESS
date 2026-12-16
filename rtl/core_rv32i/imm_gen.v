`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// imm_gen - extensor de imediato: formatos I, S, B, U, J e Zicsr (uimm)
// -----------------------------------------------------------------------------
module imm_gen (
    input  wire [31:0] instr_i,
    output reg  [31:0] imm_o
);
    always @(*) begin
        case (instr_i[6:0])
            7'b0000011, 7'b0010011, 7'b1100111:   // I: LOAD, OP-IMM, JALR
                imm_o = {{20{instr_i[31]}}, instr_i[31:20]};
            7'b0100011:                           // S
                imm_o = {{20{instr_i[31]}}, instr_i[31:25], instr_i[11:7]};
            7'b1100011:                           // B
                imm_o = {{19{instr_i[31]}}, instr_i[31], instr_i[7], instr_i[30:25], instr_i[11:8], 1'b0};
            7'b0110111, 7'b0010111:               // U
                imm_o = {instr_i[31:12], 12'b0};
            7'b1101111:                           // J
                imm_o = {{11{instr_i[31]}}, instr_i[31], instr_i[19:12], instr_i[20], instr_i[30:21], 1'b0};
            7'b1110011:                           // SYSTEM: uimm do Zicsr (zero-extend)
                imm_o = {27'b0, instr_i[19:15]};
            default: imm_o = 32'b0;
        endcase
    end
endmodule
