`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_axi_slave - escravo AXI4-Lite (single-beat) usado pelo dma_controller.
//   AXI_BASE + 0x0 (COPROC_IN_A)  : escrita -> pulso wr_a_en_o
//   AXI_BASE + 0x4 (COPROC_IN_B)  : escrita -> pulso wr_b_en_o
//   AXI_BASE + 0x8 (COPROC_OUT_C) : leitura -> rdata = rd_c_data_i e pulso rd_c_en_o
//   Qualquer outro endereço ou direção (ex.: ler IN_A, escrever OUT_C) -> SLVERR (2'b10).
// Escrita: aceita AW e W juntos (awready = wready só quando os dois valid estão em 1 e
// não há resposta B pendente). Leitura: um AR por vez, até o R ser consumido.
// wstrb é ignorado: cada escrita grava a palavra inteira.
// soft_rst_i descarta respostas pendentes e segura os ready em 0 enquanto estiver ativo.
// -----------------------------------------------------------------------------
module coproc_axi_slave #(
    parameter integer          ADDR_WIDTH = 32,
    parameter integer          DATA_WIDTH = 32,
    parameter [ADDR_WIDTH-1:0] AXI_BASE   = 32'h2000_0000
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,
    input  wire                    soft_rst_i,

    input  wire [ADDR_WIDTH-1:0]   s_axi_awaddr_i,
    input  wire [2:0]              s_axi_awprot_i,
    input  wire                    s_axi_awvalid_i,
    output wire                    s_axi_awready_o,

    input  wire [DATA_WIDTH-1:0]   s_axi_wdata_i,
    input  wire [DATA_WIDTH/8-1:0] s_axi_wstrb_i,
    input  wire                    s_axi_wvalid_i,
    output wire                    s_axi_wready_o,

    output wire [1:0]              s_axi_bresp_o,
    output wire                    s_axi_bvalid_o,
    input  wire                    s_axi_bready_i,

    input  wire [ADDR_WIDTH-1:0]   s_axi_araddr_i,
    input  wire [2:0]              s_axi_arprot_i,
    input  wire                    s_axi_arvalid_i,
    output wire                    s_axi_arready_o,

    output wire [DATA_WIDTH-1:0]   s_axi_rdata_o,
    output wire [1:0]              s_axi_rresp_o,
    output wire                    s_axi_rvalid_o,
    input  wire                    s_axi_rready_i,

    output wire                    wr_a_en_o,
    output wire                    wr_b_en_o,
    output wire [DATA_WIDTH-1:0]   wr_data_o,
    output wire                    rd_c_en_o,
    input  wire [DATA_WIDTH-1:0]   rd_c_data_i
);
    localparam [1:0]            RESP_OKAY   = 2'b00;
    localparam [1:0]            RESP_SLVERR = 2'b10;
    localparam [ADDR_WIDTH-1:0] ADDR_IN_A   = AXI_BASE + 32'h0;
    localparam [ADDR_WIDTH-1:0] ADDR_IN_B   = AXI_BASE + 32'h4;
    localparam [ADDR_WIDTH-1:0] ADDR_OUT_C  = AXI_BASE + 32'h8;

    reg                  bvalid_r;
    reg [1:0]            bresp_r;
    reg                  rvalid_r;
    reg [1:0]            rresp_r;
    reg [DATA_WIDTH-1:0] rdata_r;

    // ---- Canal de escrita (AW + W no mesmo ciclo)
    wire wr_hs_w  = s_axi_awvalid_i && s_axi_wvalid_i && !bvalid_r && !soft_rst_i;
    wire wr_is_a  = (s_axi_awaddr_i == ADDR_IN_A);
    wire wr_is_b  = (s_axi_awaddr_i == ADDR_IN_B);

    assign s_axi_awready_o = wr_hs_w;
    assign s_axi_wready_o  = wr_hs_w;
    assign s_axi_bvalid_o  = bvalid_r;
    assign s_axi_bresp_o   = bresp_r;

    assign wr_a_en_o = wr_hs_w && wr_is_a;
    assign wr_b_en_o = wr_hs_w && wr_is_b;
    assign wr_data_o = s_axi_wdata_i;

    // ---- Canal de leitura
    wire rd_hs_w  = s_axi_arvalid_i && !rvalid_r && !soft_rst_i;
    wire rd_is_c  = (s_axi_araddr_i == ADDR_OUT_C);

    assign s_axi_arready_o = rd_hs_w;
    assign s_axi_rvalid_o  = rvalid_r;
    assign s_axi_rresp_o   = rresp_r;
    assign s_axi_rdata_o   = rdata_r;

    assign rd_c_en_o = rd_hs_w && rd_is_c;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            bvalid_r <= 1'b0;
            bresp_r  <= RESP_OKAY;
            rvalid_r <= 1'b0;
            rresp_r  <= RESP_OKAY;
            rdata_r  <= {DATA_WIDTH{1'b0}};
        end else if (soft_rst_i) begin
            bvalid_r <= 1'b0;
            rvalid_r <= 1'b0;
        end else begin
            if (wr_hs_w) begin
                bvalid_r <= 1'b1;
                bresp_r  <= (wr_is_a || wr_is_b) ? RESP_OKAY : RESP_SLVERR;
            end else if (bvalid_r && s_axi_bready_i) begin
                bvalid_r <= 1'b0;
            end

            if (rd_hs_w) begin
                rvalid_r <= 1'b1;
                rresp_r  <= rd_is_c ? RESP_OKAY : RESP_SLVERR;
                rdata_r  <= rd_is_c ? rd_c_data_i : {DATA_WIDTH{1'b0}};
            end else if (rvalid_r && s_axi_rready_i) begin
                rvalid_r <= 1'b0;
            end
        end
    end
endmodule
