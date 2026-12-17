`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// reg_file - 32 x 32 bits, x0 = 0, 2 leituras assincronas, 1 escrita sincrona,
// com BYPASS INTERNO (write-first): se WB escreve no mesmo registrador que ID
// le no mesmo ciclo, o dado novo e encaminhado diretamente.
// -----------------------------------------------------------------------------
module reg_file #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 5,
    parameter REG_COUNT  = 32
) (
    input  wire                  clk_i,
    input  wire                  rst_n_i,
    input  wire                  we_i,
    input  wire [ADDR_WIDTH-1:0] wr_addr_i,
    input  wire [DATA_WIDTH-1:0] wr_data_i,
    input  wire [ADDR_WIDTH-1:0] rs1_addr_i,
    input  wire [ADDR_WIDTH-1:0] rs2_addr_i,
    output wire [DATA_WIDTH-1:0] rs1_data_o,
    output wire [DATA_WIDTH-1:0] rs2_data_o
);
    reg [DATA_WIDTH-1:0] registers [0:REG_COUNT-1];
    integer i;
    wire wr_en = we_i && (wr_addr_i != {ADDR_WIDTH{1'b0}});

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            for (i = 0; i < REG_COUNT; i = i + 1)
                registers[i] <= {DATA_WIDTH{1'b0}};
        end else if (wr_en) begin
            registers[wr_addr_i] <= wr_data_i;
        end
    end

    assign rs1_data_o = (rs1_addr_i == {ADDR_WIDTH{1'b0}}) ? {DATA_WIDTH{1'b0}} :
                        (wr_en && (wr_addr_i == rs1_addr_i)) ? wr_data_i :
                        registers[rs1_addr_i];
    assign rs2_data_o = (rs2_addr_i == {ADDR_WIDTH{1'b0}}) ? {DATA_WIDTH{1'b0}} :
                        (wr_en && (wr_addr_i == rs2_addr_i)) ? wr_data_i :
                        registers[rs2_addr_i];
endmodule
