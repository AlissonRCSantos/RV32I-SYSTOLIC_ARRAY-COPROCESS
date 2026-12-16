`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// forwarding_control (EX) - dependencias RAW: EX/MEM -> EX e MEM/WB -> EX
// Codificacao: 00 = ID/EX | 10 = EX/MEM | 01 = MEM/WB
// EX/MEM tem prioridade (produtor mais novo). Loads em EX/MEM nao sao
// encaminhados (o dado so existe em MEM/WB; o hazard_control insere a bolha).
// -----------------------------------------------------------------------------
module forwarding_control (
    input  wire [4:0] ex_rs1_addr_i,
    input  wire [4:0] ex_rs2_addr_i,
    input  wire       exmem_reg_we_i,
    input  wire       exmem_is_load_i,
    input  wire [4:0] exmem_rd_i,
    input  wire       memwb_reg_we_i,
    input  wire [4:0] memwb_rd_i,
    output reg  [1:0] forward_a_o,
    output reg  [1:0] forward_b_o
);
    wire exmem_ok = exmem_reg_we_i && !exmem_is_load_i && (exmem_rd_i != 5'd0);
    wire memwb_ok = memwb_reg_we_i && (memwb_rd_i != 5'd0);
    always @(*) begin
        forward_a_o = 2'b00;
        forward_b_o = 2'b00;
        if (exmem_ok && (exmem_rd_i == ex_rs1_addr_i))      forward_a_o = 2'b10;
        else if (memwb_ok && (memwb_rd_i == ex_rs1_addr_i)) forward_a_o = 2'b01;
        if (exmem_ok && (exmem_rd_i == ex_rs2_addr_i))      forward_b_o = 2'b10;
        else if (memwb_ok && (memwb_rd_i == ex_rs2_addr_i)) forward_b_o = 2'b01;
    end
endmodule
