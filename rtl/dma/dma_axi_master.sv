`timescale 1ns/1ps

// Mestre AMBA AXI4-Lite de 32 bits (single-beat) com canais AW/W independentes e checagem de BRESP/RRESP.
module dma_axi_master #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,
    input  wire                    soft_rst_i,

    input  wire                    wr_req_i,
    input  wire                    rd_req_i,
    input  wire [ADDR_WIDTH-1:0]   addr_i,
    input  wire [DATA_WIDTH-1:0]   wdata_i,
    output wire [DATA_WIDTH-1:0]   rdata_o,
    output wire                    done_o,
    output wire                    err_o,

    output wire [ADDR_WIDTH-1:0]   m_axi_awaddr,
    output wire [2:0]              m_axi_awprot,
    output wire                    m_axi_awvalid,
    input  wire                    m_axi_awready,

    output wire [DATA_WIDTH-1:0]   m_axi_wdata,
    output wire [DATA_WIDTH/8-1:0] m_axi_wstrb,
    output wire                    m_axi_wvalid,
    input  wire                    m_axi_wready,

    input  wire [1:0]              m_axi_bresp,
    input  wire                    m_axi_bvalid,
    output wire                    m_axi_bready,

    output wire [ADDR_WIDTH-1:0]   m_axi_araddr,
    output wire [2:0]              m_axi_arprot,
    output wire                    m_axi_arvalid,
    input  wire                    m_axi_arready,

    input  wire [DATA_WIDTH-1:0]   m_axi_rdata,
    input  wire [1:0]              m_axi_rresp,
    input  wire                    m_axi_rvalid,
    output wire                    m_axi_rready
);
    localparam [1:0] AXI_RESP_OKAY = 2'b00;

    reg                  wr_active_r;
    reg                  rd_active_r;
    reg                  aw_valid_r;
    reg                  w_valid_r;
    reg                  b_ready_r;
    reg                  ar_valid_r;
    reg                  r_ready_r;
    reg [ADDR_WIDTH-1:0] addr_r;
    reg [DATA_WIDTH-1:0] wdata_r;
    reg [DATA_WIDTH-1:0] rdata_r;
    reg                  done_r;
    reg                  err_r;

    wire aw_hs        = aw_valid_r && m_axi_awready;
    wire w_hs         = w_valid_r  && m_axi_wready;
    wire b_hs         = b_ready_r  && m_axi_bvalid;
    wire ar_hs        = ar_valid_r && m_axi_arready;
    wire r_hs         = r_ready_r  && m_axi_rvalid;
    wire aw_done_next = !aw_valid_r || aw_hs;
    wire w_done_next  = !w_valid_r  || w_hs;

    assign m_axi_awaddr  = addr_r;
    assign m_axi_awprot  = 3'b000;
    assign m_axi_awvalid = aw_valid_r;
    assign m_axi_wdata   = wdata_r;
    assign m_axi_wstrb   = {(DATA_WIDTH/8){1'b1}};
    assign m_axi_wvalid  = w_valid_r;
    assign m_axi_bready  = b_ready_r;
    assign m_axi_araddr  = addr_r;
    assign m_axi_arprot  = 3'b000;
    assign m_axi_arvalid = ar_valid_r;
    assign m_axi_rready  = r_ready_r;

    assign rdata_o = rdata_r;
    assign done_o  = done_r;
    assign err_o   = err_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            wr_active_r <= 1'b0;
            rd_active_r <= 1'b0;
            aw_valid_r  <= 1'b0;
            w_valid_r   <= 1'b0;
            b_ready_r   <= 1'b0;
            ar_valid_r  <= 1'b0;
            r_ready_r   <= 1'b0;
            addr_r      <= {ADDR_WIDTH{1'b0}};
            wdata_r     <= {DATA_WIDTH{1'b0}};
            rdata_r     <= {DATA_WIDTH{1'b0}};
            done_r      <= 1'b0;
            err_r       <= 1'b0;
        end else if (soft_rst_i) begin
            wr_active_r <= 1'b0;
            rd_active_r <= 1'b0;
            aw_valid_r  <= 1'b0;
            w_valid_r   <= 1'b0;
            b_ready_r   <= 1'b0;
            ar_valid_r  <= 1'b0;
            r_ready_r   <= 1'b0;
            done_r      <= 1'b0;
            err_r       <= 1'b0;
        end else begin
            done_r <= 1'b0;
            err_r  <= 1'b0;

            if (wr_active_r) begin
                if (aw_hs) aw_valid_r <= 1'b0;
                if (w_hs)  w_valid_r  <= 1'b0;

                if (!b_ready_r && aw_done_next && w_done_next)
                    b_ready_r <= 1'b1;

                if (b_hs) begin
                    b_ready_r   <= 1'b0;
                    wr_active_r <= 1'b0;
                    done_r      <= 1'b1;
                    err_r       <= (m_axi_bresp != AXI_RESP_OKAY);
                end
            end else if (rd_active_r) begin
                if (ar_hs) begin
                    ar_valid_r <= 1'b0;
                    r_ready_r  <= 1'b1;
                end

                if (r_hs) begin
                    r_ready_r   <= 1'b0;
                    rd_active_r <= 1'b0;
                    rdata_r     <= m_axi_rdata;
                    done_r      <= 1'b1;
                    err_r       <= (m_axi_rresp != AXI_RESP_OKAY);
                end
            end else if (!done_r) begin
                if (wr_req_i) begin
                    wr_active_r <= 1'b1;
                    aw_valid_r  <= 1'b1;
                    w_valid_r   <= 1'b1;
                    b_ready_r   <= 1'b0;
                    addr_r      <= addr_i;
                    wdata_r     <= wdata_i;
                end else if (rd_req_i) begin
                    rd_active_r <= 1'b1;
                    ar_valid_r  <= 1'b1;
                    r_ready_r   <= 1'b0;
                    addr_r      <= addr_i;
                end
            end
        end
    end
endmodule
