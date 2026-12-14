`timescale 1ns/1ps

// Gerador de endereços (RAM autoincrementado, AXI fixo ou autoincrementado) e contador XFER_CNT.
module dma_addr_gen #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer CNT_WIDTH  = 16
) (
    input  wire                  clk_i,
    input  wire                  rst_n_i,
    input  wire                  soft_rst_i,

    input  wire                  load_i,
    input  wire                  step_i,
    input  wire                  axi_inc_i,

    input  wire [ADDR_WIDTH-1:0] mem_base_i,
    input  wire [ADDR_WIDTH-1:0] axi_base_i,
    input  wire [CNT_WIDTH-1:0]  xfer_len_i,

    output reg  [ADDR_WIDTH-1:0] mem_addr_o,
    output reg  [ADDR_WIDTH-1:0] axi_addr_o,
    output reg  [CNT_WIDTH-1:0]  xfer_cnt_o,
    output wire                  last_word_o
);
    localparam [ADDR_WIDTH-1:0] WORD_STRIDE = DATA_WIDTH / 8;

    wire [CNT_WIDTH:0] next_cnt = {1'b0, xfer_cnt_o} + {{CNT_WIDTH{1'b0}}, 1'b1};
    assign last_word_o = (next_cnt >= {1'b0, xfer_len_i});

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            mem_addr_o <= {ADDR_WIDTH{1'b0}};
            axi_addr_o <= {ADDR_WIDTH{1'b0}};
            xfer_cnt_o <= {CNT_WIDTH{1'b0}};
        end else if (soft_rst_i) begin
            mem_addr_o <= {ADDR_WIDTH{1'b0}};
            axi_addr_o <= {ADDR_WIDTH{1'b0}};
            xfer_cnt_o <= {CNT_WIDTH{1'b0}};
        end else if (load_i) begin
            mem_addr_o <= mem_base_i;
            axi_addr_o <= axi_base_i;
            xfer_cnt_o <= {CNT_WIDTH{1'b0}};
        end else if (step_i) begin
            xfer_cnt_o <= next_cnt[CNT_WIDTH-1:0];
            mem_addr_o <= mem_addr_o + WORD_STRIDE;
            if (axi_inc_i)
                axi_addr_o <= axi_addr_o + WORD_STRIDE;
        end
    end
endmodule
