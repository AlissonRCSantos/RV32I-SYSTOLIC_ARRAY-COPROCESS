`timescale 1ns/1ps

// Controlador DMA genérico (Dual-Port RAM <-> AXI4-Lite Master) com interface de configuração nativa.
module dma_controller #(
    parameter integer ADDR_WIDTH     = 32,
    parameter integer DATA_WIDTH     = 32,
    parameter integer CNT_WIDTH      = 16,
    parameter integer MEM_RD_LATENCY = 1
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,

    input  wire                    cfg_req_i,
    input  wire                    cfg_we_i,
    input  wire [DATA_WIDTH/8-1:0] cfg_be_i,
    input  wire [7:0]              cfg_addr_i,
    input  wire [DATA_WIDTH-1:0]   cfg_wdata_i,
    output wire [DATA_WIDTH-1:0]   cfg_rdata_o,
    output wire                    cfg_ready_o,

    output wire                    mem_req_o,
    output wire                    mem_we_o,
    output wire [DATA_WIDTH/8-1:0] mem_be_o,
    output wire [ADDR_WIDTH-1:0]   mem_addr_o,
    output wire [DATA_WIDTH-1:0]   mem_wdata_o,
    input  wire [DATA_WIDTH-1:0]   mem_rdata_i,
    input  wire                    mem_ready_i,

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
    wire                  start_w;
    wire                  soft_rst_w;
    wire                  dir_w;
    wire                  axi_inc_w;
    wire [ADDR_WIDTH-1:0] mem_base_w;
    wire [ADDR_WIDTH-1:0] axi_base_w;
    wire [CNT_WIDTH-1:0]  xfer_len_w;
    wire [CNT_WIDTH-1:0]  xfer_cnt_w;

    wire [ADDR_WIDTH-1:0] cur_mem_addr_w;
    wire [ADDR_WIDTH-1:0] cur_axi_addr_w;
    wire                  last_word_w;

    wire                  addr_load_w;
    wire                  addr_step_w;
    wire                  mem_rd_en_w;
    wire                  mem_wr_en_w;
    wire                  axi_wr_req_w;
    wire                  axi_rd_req_w;
    wire                  cap_mem_data_w;
    wire                  cap_axi_data_w;

    wire                  fsm_busy_w;
    wire                  fsm_done_pulse_w;
    wire                  fsm_err_pulse_w;

    wire [DATA_WIDTH-1:0] mem_if_rdata_w;
    wire                  mem_if_done_w;

    wire [DATA_WIDTH-1:0] axi_rdata_w;
    wire                  axi_done_w;
    wire                  axi_err_w;

    reg  [DATA_WIDTH-1:0] data_buf_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i)
            data_buf_r <= {DATA_WIDTH{1'b0}};
        else if (soft_rst_w)
            data_buf_r <= {DATA_WIDTH{1'b0}};
        else if (cap_mem_data_w)
            data_buf_r <= mem_if_rdata_w;
        else if (cap_axi_data_w)
            data_buf_r <= axi_rdata_w;
    end

    dma_regs #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH)
    ) u_dma_regs (
        .clk_i            (clk_i),
        .rst_n_i          (rst_n_i),
        .cfg_req_i        (cfg_req_i),
        .cfg_we_i         (cfg_we_i),
        .cfg_be_i         (cfg_be_i),
        .cfg_addr_i       (cfg_addr_i),
        .cfg_wdata_i      (cfg_wdata_i),
        .cfg_rdata_o      (cfg_rdata_o),
        .cfg_ready_o      (cfg_ready_o),
        .fsm_busy_i       (fsm_busy_w),
        .fsm_done_pulse_i (fsm_done_pulse_w),
        .fsm_err_pulse_i  (fsm_err_pulse_w),
        .xfer_cnt_i       (xfer_cnt_w),
        .start_o          (start_w),
        .soft_rst_o       (soft_rst_w),
        .dir_o            (dir_w),
        .axi_inc_o        (axi_inc_w),
        .mem_base_o       (mem_base_w),
        .axi_base_o       (axi_base_w),
        .xfer_len_o       (xfer_len_w)
    );

    dma_fsm u_dma_fsm (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .soft_rst_i      (soft_rst_w),
        .start_i         (start_w),
        .dir_i           (dir_w),
        .xfer_len_zero_i (xfer_len_w == {CNT_WIDTH{1'b0}}),
        .last_word_i     (last_word_w),
        .mem_done_i      (mem_if_done_w),
        .axi_done_i      (axi_done_w),
        .axi_err_i       (axi_err_w),
        .addr_load_o     (addr_load_w),
        .addr_step_o     (addr_step_w),
        .mem_rd_en_o     (mem_rd_en_w),
        .mem_wr_en_o     (mem_wr_en_w),
        .axi_wr_req_o    (axi_wr_req_w),
        .axi_rd_req_o    (axi_rd_req_w),
        .cap_mem_data_o  (cap_mem_data_w),
        .cap_axi_data_o  (cap_axi_data_w),
        .busy_o          (fsm_busy_w),
        .done_pulse_o    (fsm_done_pulse_w),
        .err_pulse_o     (fsm_err_pulse_w)
    );

    dma_addr_gen #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH)
    ) u_dma_addr_gen (
        .clk_i       (clk_i),
        .rst_n_i     (rst_n_i),
        .soft_rst_i  (soft_rst_w),
        .load_i      (addr_load_w),
        .step_i      (addr_step_w),
        .axi_inc_i   (axi_inc_w),
        .mem_base_i  (mem_base_w),
        .axi_base_i  (axi_base_w),
        .xfer_len_i  (xfer_len_w),
        .mem_addr_o  (cur_mem_addr_w),
        .axi_addr_o  (cur_axi_addr_w),
        .xfer_cnt_o  (xfer_cnt_w),
        .last_word_o (last_word_w)
    );

    dma_mem_if #(
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .MEM_RD_LATENCY (MEM_RD_LATENCY)
    ) u_dma_mem_if (
        .clk_i       (clk_i),
        .rst_n_i     (rst_n_i),
        .soft_rst_i  (soft_rst_w),
        .rd_en_i     (mem_rd_en_w),
        .wr_en_i     (mem_wr_en_w),
        .addr_i      (cur_mem_addr_w),
        .wdata_i     (data_buf_r),
        .rdata_o     (mem_if_rdata_w),
        .done_o      (mem_if_done_w),
        .mem_req_o   (mem_req_o),
        .mem_we_o    (mem_we_o),
        .mem_be_o    (mem_be_o),
        .mem_addr_o  (mem_addr_o),
        .mem_wdata_o (mem_wdata_o),
        .mem_rdata_i (mem_rdata_i),
        .mem_ready_i (mem_ready_i)
    );

    dma_axi_master #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_dma_axi_master (
        .clk_i         (clk_i),
        .rst_n_i       (rst_n_i),
        .soft_rst_i    (soft_rst_w),
        .wr_req_i      (axi_wr_req_w),
        .rd_req_i      (axi_rd_req_w),
        .addr_i        (cur_axi_addr_w),
        .wdata_i       (data_buf_r),
        .rdata_o       (axi_rdata_w),
        .done_o        (axi_done_w),
        .err_o         (axi_err_w),
        .m_axi_awaddr  (m_axi_awaddr),
        .m_axi_awprot  (m_axi_awprot),
        .m_axi_awvalid (m_axi_awvalid),
        .m_axi_awready (m_axi_awready),
        .m_axi_wdata   (m_axi_wdata),
        .m_axi_wstrb   (m_axi_wstrb),
        .m_axi_wvalid  (m_axi_wvalid),
        .m_axi_wready  (m_axi_wready),
        .m_axi_bresp   (m_axi_bresp),
        .m_axi_bvalid  (m_axi_bvalid),
        .m_axi_bready  (m_axi_bready),
        .m_axi_araddr  (m_axi_araddr),
        .m_axi_arprot  (m_axi_arprot),
        .m_axi_arvalid (m_axi_arvalid),
        .m_axi_arready (m_axi_arready),
        .m_axi_rdata   (m_axi_rdata),
        .m_axi_rresp   (m_axi_rresp),
        .m_axi_rvalid  (m_axi_rvalid),
        .m_axi_rready  (m_axi_rready)
    );
endmodule
