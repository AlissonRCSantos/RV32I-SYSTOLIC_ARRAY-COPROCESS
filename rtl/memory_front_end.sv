`timescale 1ns/1ps

// Front-end de memória: agrega memory_decoder, bus_arbiter e dma_controller entre Core, Dual-Port RAM e Coprocessador.
// Core -> decoder -> árbitro (porta A) ou MMIO do Coprocessador; DMA -> árbitro (porta B) e AXI4-Lite.
module memory_front_end #(
    parameter integer ADDR_WIDTH     = 32,
    parameter integer DATA_WIDTH     = 32,
    parameter integer RAM_ADDR_WIDTH = 14,
    parameter integer DMA_CNT_WIDTH  = 16
) (
    input  wire                      clk_i,
    input  wire                      rst_n_i,

    // Core RV32I (dados)
    input  wire                      core_dmem_req_i,
    input  wire                      core_dmem_we_i,
    input  wire [3:0]                core_dmem_be_i,
    input  wire [ADDR_WIDTH-1:0]     core_dmem_addr_i,
    input  wire [DATA_WIDTH-1:0]     core_dmem_wdata_i,
    output wire [DATA_WIDTH-1:0]     core_dmem_rdata_o,
    output wire                      core_dmem_ready_o,
    output wire                      addr_err_o,

    // Dual-port RAM, porta A
    output wire                      ram_a_en_o,
    output wire [3:0]                ram_a_we_o,
    output wire [RAM_ADDR_WIDTH-1:0] ram_a_addr_o,
    output wire [DATA_WIDTH-1:0]     ram_a_wdata_o,
    input  wire [DATA_WIDTH-1:0]     ram_a_rdata_i,

    // Dual-port RAM, porta B
    output wire                      ram_b_en_o,
    output wire [3:0]                ram_b_we_o,
    output wire [RAM_ADDR_WIDTH-1:0] ram_b_addr_o,
    output wire [DATA_WIDTH-1:0]     ram_b_wdata_o,
    input  wire [DATA_WIDTH-1:0]     ram_b_rdata_i,

    // MMIO do coprocessador (Core -> Coproc)
    output wire                      coproc_cfg_req_o,
    output wire                      coproc_cfg_we_o,
    output wire [3:0]                coproc_cfg_be_o,
    output wire [7:0]                coproc_cfg_addr_o,
    output wire [DATA_WIDTH-1:0]     coproc_cfg_wdata_o,
    input  wire [DATA_WIDTH-1:0]     coproc_cfg_rdata_i,
    input  wire                      coproc_cfg_ready_i,

    // Configuracao do DMA (Coproc -> DMA)
    input  wire                      dma_cfg_req_i,
    input  wire                      dma_cfg_we_i,
    input  wire [3:0]                dma_cfg_be_i,
    input  wire [7:0]                dma_cfg_addr_i,
    input  wire [DATA_WIDTH-1:0]     dma_cfg_wdata_i,
    output wire [DATA_WIDTH-1:0]     dma_cfg_rdata_o,
    output wire                      dma_cfg_ready_o,

    // AXI4-Lite master (DMA -> Coproc)
    output wire [ADDR_WIDTH-1:0]     m_axi_awaddr,
    output wire [2:0]                m_axi_awprot,
    output wire                      m_axi_awvalid,
    input  wire                      m_axi_awready,
    output wire [DATA_WIDTH-1:0]     m_axi_wdata,
    output wire [3:0]                m_axi_wstrb,
    output wire                      m_axi_wvalid,
    input  wire                      m_axi_wready,
    input  wire [1:0]                m_axi_bresp,
    input  wire                      m_axi_bvalid,
    output wire                      m_axi_bready,
    output wire [ADDR_WIDTH-1:0]     m_axi_araddr,
    output wire [2:0]                m_axi_arprot,
    output wire                      m_axi_arvalid,
    input  wire                      m_axi_arready,
    input  wire [DATA_WIDTH-1:0]     m_axi_rdata,
    input  wire [1:0]                m_axi_rresp,
    input  wire                      m_axi_rvalid,
    output wire                      m_axi_rready
);
    // Decodificador -> árbitro
    wire                  dec_ram_req_w;
    wire                  dec_ram_we_w;
    wire [3:0]            dec_ram_be_w;
    wire [15:0]           dec_ram_addr_w;
    wire [DATA_WIDTH-1:0] dec_ram_wdata_w;
    wire [DATA_WIDTH-1:0] dec_ram_rdata_w;
    wire                  dec_ram_ready_w;
    wire                  arb_core_ready_w;

    // DMA -> árbitro
    wire                  dma_mem_req_w;
    wire                  dma_mem_we_w;
    wire [3:0]            dma_mem_be_w;
    wire [ADDR_WIDTH-1:0] dma_mem_addr_w;
    wire [DATA_WIDTH-1:0] dma_mem_wdata_w;
    wire [DATA_WIDTH-1:0] dma_mem_rdata_w;
    wire                  dma_mem_ready_w;

    memory_decoder u_decoder (
        .dmem_req_i     (core_dmem_req_i),
        .dmem_we_i      (core_dmem_we_i),
        .dmem_be_i      (core_dmem_be_i),
        .dmem_addr_i    (core_dmem_addr_i),
        .dmem_wdata_i   (core_dmem_wdata_i),
        .dmem_rdata_o   (core_dmem_rdata_o),
        .dmem_ready_o   (core_dmem_ready_o),
        .ram_req_o      (dec_ram_req_w),
        .ram_we_o       (dec_ram_we_w),
        .ram_be_o       (dec_ram_be_w),
        .ram_addr_o     (dec_ram_addr_w),
        .ram_wdata_o    (dec_ram_wdata_w),
        .ram_rdata_i    (dec_ram_rdata_w),
        .ram_ready_i    (dec_ram_ready_w),
        .coproc_req_o   (coproc_cfg_req_o),
        .coproc_we_o    (coproc_cfg_we_o),
        .coproc_be_o    (coproc_cfg_be_o),
        .coproc_addr_o  (coproc_cfg_addr_o),
        .coproc_wdata_o (coproc_cfg_wdata_o),
        .coproc_rdata_i (coproc_cfg_rdata_i),
        .coproc_ready_i (coproc_cfg_ready_i),
        .addr_err_o     (addr_err_o)
    );

    // RAM de leitura síncrona: segura o Core por 1 ciclo em loads, até rdata ser válido
    ram_read_latency_adapter u_rd_latency (
        .clk_i       (clk_i),
        .rst_n_i     (rst_n_i),
        .req_i       (dec_ram_req_w),
        .we_i        (dec_ram_we_w),
        .arb_ready_i (arb_core_ready_w),
        .ready_o     (dec_ram_ready_w)
    );

    bus_arbiter #(
        .RAM_ADDR_WIDTH (RAM_ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH)
    ) u_arbiter (
        .core_req_i    (dec_ram_req_w),
        .core_we_i     (dec_ram_we_w),
        .core_be_i     (dec_ram_be_w),
        .core_addr_i   (dec_ram_addr_w),
        .core_wdata_i  (dec_ram_wdata_w),
        .core_rdata_o  (dec_ram_rdata_w),
        .core_ready_o  (arb_core_ready_w),
        .dma_req_i     (dma_mem_req_w),
        .dma_we_i      (dma_mem_we_w),
        .dma_be_i      (dma_mem_be_w),
        .dma_addr_i    (dma_mem_addr_w),
        .dma_wdata_i   (dma_mem_wdata_w),
        .dma_rdata_o   (dma_mem_rdata_w),
        .dma_ready_o   (dma_mem_ready_w),
        .ram_a_en_o    (ram_a_en_o),
        .ram_a_we_o    (ram_a_we_o),
        .ram_a_addr_o  (ram_a_addr_o),
        .ram_a_wdata_o (ram_a_wdata_o),
        .ram_a_rdata_i (ram_a_rdata_i),
        .ram_b_en_o    (ram_b_en_o),
        .ram_b_we_o    (ram_b_we_o),
        .ram_b_addr_o  (ram_b_addr_o),
        .ram_b_wdata_o (ram_b_wdata_o),
        .ram_b_rdata_i (ram_b_rdata_i)
    );

    dma_controller #(
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .CNT_WIDTH      (DMA_CNT_WIDTH),
        .MEM_RD_LATENCY (1)
    ) u_dma (
        .clk_i         (clk_i),
        .rst_n_i       (rst_n_i),
        .cfg_req_i     (dma_cfg_req_i),
        .cfg_we_i      (dma_cfg_we_i),
        .cfg_be_i      (dma_cfg_be_i),
        .cfg_addr_i    (dma_cfg_addr_i),
        .cfg_wdata_i   (dma_cfg_wdata_i),
        .cfg_rdata_o   (dma_cfg_rdata_o),
        .cfg_ready_o   (dma_cfg_ready_o),
        .mem_req_o     (dma_mem_req_w),
        .mem_we_o      (dma_mem_we_w),
        .mem_be_o      (dma_mem_be_w),
        .mem_addr_o    (dma_mem_addr_w),
        .mem_wdata_o   (dma_mem_wdata_w),
        .mem_rdata_i   (dma_mem_rdata_w),
        .mem_ready_i   (dma_mem_ready_w),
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
