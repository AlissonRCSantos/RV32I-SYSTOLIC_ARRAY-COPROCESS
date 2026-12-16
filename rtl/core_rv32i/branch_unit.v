`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// branch_unit (estagio EX)
//   - avalia BEQ/BNE/BLT/BGE/BLTU/BGEU sobre os operandos ja encaminhados
//   - calcula o alvo: PC+imm (branch/JAL) ou (rs1+imm)&~1 (JALR)
//   - redirect_o = desvio tomado | JAL | JALR
// -----------------------------------------------------------------------------
module branch_unit (
    input  wire        is_branch_i,
    input  wire        is_jal_i,
    input  wire        is_jalr_i,
    input  wire [2:0]  funct3_i,
    input  wire [31:0] rs1_i,
    input  wire [31:0] rs2_i,
    input  wire [31:0] pc_i,
    input  wire [31:0] imm_i,
    output reg         branch_taken_o,
    output wire        redirect_o,
    output wire [31:0] target_o
);
    wire eq  = (rs1_i == rs2_i);
    wire lt  = ($signed(rs1_i) < $signed(rs2_i));
    wire ltu = (rs1_i < rs2_i);

    always @(*) begin
        branch_taken_o = 1'b0;
        if (is_branch_i) begin
            case (funct3_i)
                3'b000:  branch_taken_o = eq;      // BEQ
                3'b001:  branch_taken_o = !eq;     // BNE
                3'b100:  branch_taken_o = lt;      // BLT
                3'b101:  branch_taken_o = !lt;     // BGE
                3'b110:  branch_taken_o = ltu;     // BLTU
                3'b111:  branch_taken_o = !ltu;    // BGEU
                default: branch_taken_o = 1'b0;
            endcase
        end
    end

    wire [31:0] jalr_sum = rs1_i + imm_i;
    assign target_o   = is_jalr_i ? {jalr_sum[31:1], 1'b0} : (pc_i + imm_i);
    assign redirect_o = branch_taken_o | is_jal_i | is_jalr_i;
endmodule
