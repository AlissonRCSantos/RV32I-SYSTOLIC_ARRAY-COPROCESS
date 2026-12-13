`timescale 1ns/1ps

// Adaptador nativo de memória do DMA (palavras de 32 bits).
// MEM_RD_LATENCY = 1 acomoda a leitura síncrona (1 ciclo) da dual_port_ram inferida.
module dma_mem_if #(
    parameter integer ADDR_WIDTH     = 32,
    parameter integer DATA_WIDTH     = 32,
    parameter integer MEM_RD_LATENCY = 1
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,
    input  wire                    soft_rst_i,

    input  wire                    rd_en_i,
    input  wire                    wr_en_i,
    input  wire [ADDR_WIDTH-1:0]   addr_i,
    input  wire [DATA_WIDTH-1:0]   wdata_i,
    output wire [DATA_WIDTH-1:0]   rdata_o,
    output wire                    done_o,

    output wire                    mem_req_o,
    output wire                    mem_we_o,
    output wire [DATA_WIDTH/8-1:0] mem_be_o,
    output wire [ADDR_WIDTH-1:0]   mem_addr_o,
    output wire [DATA_WIDTH-1:0]   mem_wdata_o,
    input  wire [DATA_WIDTH-1:0]   mem_rdata_i,
    input  wire                    mem_ready_i
);
    generate
        if (MEM_RD_LATENCY > 0) begin : gen_sync_rd
            reg rd_wait_r;

            always @(posedge clk_i or negedge rst_n_i) begin
                if (!rst_n_i)
                    rd_wait_r <= 1'b0;
                else if (soft_rst_i || !rd_en_i)
                    rd_wait_r <= 1'b0;
                else if (!rd_wait_r && mem_ready_i)
                    rd_wait_r <= 1'b1;
                else if (rd_wait_r)
                    rd_wait_r <= 1'b0;
            end

            assign mem_req_o = (rd_en_i && !rd_wait_r) || wr_en_i;
            assign done_o    = (rd_en_i && rd_wait_r) || (wr_en_i && mem_ready_i);
        end else begin : gen_comb_rd
            assign mem_req_o = rd_en_i || wr_en_i;
            assign done_o    = (rd_en_i || wr_en_i) && mem_ready_i;
        end
    endgenerate

    assign mem_we_o    = wr_en_i;
    assign mem_be_o    = {(DATA_WIDTH/8){1'b1}};
    assign mem_addr_o  = addr_i;
    assign mem_wdata_o = wdata_i;
    assign rdata_o     = mem_rdata_i;
endmodule
