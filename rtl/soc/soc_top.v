`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// soc_top - topo do SoC: core_rv32i + imem + memory_front_end + dual_port_ram +
// systolic_coprocessor. Puramente estrutural: só instâncias e fios, sem lógica.
//   Instruções (Harvard): u_core <-> u_imem
//   Dados: u_core -> u_mem_fe -> u_dmem (porta A) ou MMIO do u_coproc (0x1000_00xx)
//   DMA:   u_coproc -> dma_cfg_* -> u_mem_fe -> u_dmem (porta B) e AXI4-Lite -> u_coproc
//   Interrupção: u_coproc.irq_o -> u_core.irq_i
// Pinos externos: apenas clk_i e rst_n_i.
// -----------------------------------------------------------------------------
module soc_top #(
    parameter integer ARRAY_SIZE     = 4,
    parameter integer ROUND_MODE     = 0,
    parameter integer SHIFT_BITS     = 0,
    parameter integer DATA_WIDTH     = 32,
    parameter integer ADDR_WIDTH     = 32,
    parameter integer IMEM_WORDS     = 4096,
    parameter integer DMEM_WORDS     = 16384,
    parameter         IMEM_INIT_FILE = "",
    parameter         DMEM_INIT_FILE = ""
) (
    input  wire clk_i,
    input  wire rst_n_i
);
    // Índice de palavra da dual_port_ram (14 bits para 64 KB)
    localparam integer RAM_ADDR_WIDTH = $clog2(DMEM_WORDS);
    // Largura dos contadores do DMA (XFER_LEN), igual à usada pelo coprocessador
    localparam integer DMA_CNT_WIDTH  = 16;

    // u_core <-> u_imem (imem_en_w só importa para IMEM síncrona)
    wire                      imem_en_w;
    wire [ADDR_WIDTH-1:0]     imem_addr_w;
    wire [DATA_WIDTH-1:0]     imem_rdata_w;

    // u_core <-> u_mem_fe (dados)
    wire                      core_dmem_req_w;
    wire                      core_dmem_we_w;
    wire [3:0]                core_dmem_be_w;
    wire [ADDR_WIDTH-1:0]     core_dmem_addr_w;
    wire [DATA_WIDTH-1:0]     core_dmem_wdata_w;
    wire [DATA_WIDTH-1:0]     core_dmem_rdata_w;
    wire                      core_dmem_ready_w;

    // u_mem_fe <-> u_dmem (porta A, Core)
    wire                      ram_porta_en_w;
    wire [3:0]                ram_porta_we_w;
    wire [RAM_ADDR_WIDTH-1:0] ram_porta_addr_w;
    wire [DATA_WIDTH-1:0]     ram_porta_wdata_w;
    wire [DATA_WIDTH-1:0]     ram_porta_rdata_w;

    // u_mem_fe <-> u_dmem (porta B, DMA)
    wire                      ram_portb_en_w;
    wire [3:0]                ram_portb_we_w;
    wire [RAM_ADDR_WIDTH-1:0] ram_portb_addr_w;
    wire [DATA_WIDTH-1:0]     ram_portb_wdata_w;
    wire [DATA_WIDTH-1:0]     ram_portb_rdata_w;

    // u_mem_fe -> u_coproc (MMIO do Core)
    wire                      coproc_cfg_req_w;
    wire                      coproc_cfg_we_w;
    wire [3:0]                coproc_cfg_be_w;
    wire [7:0]                coproc_cfg_addr_w;
    wire [DATA_WIDTH-1:0]     coproc_cfg_wdata_w;
    wire [DATA_WIDTH-1:0]     coproc_cfg_rdata_w;
    wire                      coproc_cfg_ready_w;

    // u_coproc -> u_mem_fe (configuração do DMA)
    wire                      dma_cfg_req_w;
    wire                      dma_cfg_we_w;
    wire [3:0]                dma_cfg_be_w;
    wire [7:0]                dma_cfg_addr_w;
    wire [DATA_WIDTH-1:0]     dma_cfg_wdata_w;
    wire [DATA_WIDTH-1:0]     dma_cfg_rdata_w;
    wire                      dma_cfg_ready_w;

    // u_mem_fe -> u_coproc (AXI4-Lite)
    wire [ADDR_WIDTH-1:0]     axi_awaddr_w;
    wire [2:0]                axi_awprot_w;
    wire                      axi_awvalid_w;
    wire                      axi_awready_w;
    wire [DATA_WIDTH-1:0]     axi_wdata_w;
    wire [3:0]                axi_wstrb_w;
    wire                      axi_wvalid_w;
    wire                      axi_wready_w;
    wire [1:0]                axi_bresp_w;
    wire                      axi_bvalid_w;
    wire                      axi_bready_w;
    wire [ADDR_WIDTH-1:0]     axi_araddr_w;
    wire [2:0]                axi_arprot_w;
    wire                      axi_arvalid_w;
    wire                      axi_arready_w;
    wire [DATA_WIDTH-1:0]     axi_rdata_w;
    wire [1:0]                axi_rresp_w;
    wire                      axi_rvalid_w;
    wire                      axi_rready_w;

    // Interrupção e diagnóstico
    wire                      irq_w;
    wire                      addr_err_w;   // acesso do Core fora do mapa (observável na waveform)

    // IMEM_SYNC = 0: a imem tem leitura combinacional (ver docs/soc_top.md)
    core_rv32i #(
        .IMEM_SYNC (0)
    ) u_core (
        .clk_i        (clk_i),
        .rst_n_i      (rst_n_i),
        .imem_en_o    (imem_en_w),
        .imem_addr_o  (imem_addr_w),
        .imem_rdata_i (imem_rdata_w),
        .dmem_req_o   (core_dmem_req_w),
        .dmem_we_o    (core_dmem_we_w),
        .dmem_be_o    (core_dmem_be_w),
        .dmem_addr_o  (core_dmem_addr_w),
        .dmem_wdata_o (core_dmem_wdata_w),
        .dmem_rdata_i (core_dmem_rdata_w),
        .dmem_ready_i (core_dmem_ready_w),
        .irq_i        (irq_w)
    );

    imem #(
        .IMEM_WORDS (IMEM_WORDS),
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH),
        .INIT_FILE  (IMEM_INIT_FILE)
    ) u_imem (
        .addr_i  (imem_addr_w),
        .rdata_o (imem_rdata_w)
    );

    memory_front_end #(
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .RAM_ADDR_WIDTH (RAM_ADDR_WIDTH),
        .DMA_CNT_WIDTH  (DMA_CNT_WIDTH)
    ) u_mem_fe (
        .clk_i              (clk_i),
        .rst_n_i            (rst_n_i),
        .core_dmem_req_i    (core_dmem_req_w),
        .core_dmem_we_i     (core_dmem_we_w),
        .core_dmem_be_i     (core_dmem_be_w),
        .core_dmem_addr_i   (core_dmem_addr_w),
        .core_dmem_wdata_i  (core_dmem_wdata_w),
        .core_dmem_rdata_o  (core_dmem_rdata_w),
        .core_dmem_ready_o  (core_dmem_ready_w),
        .addr_err_o         (addr_err_w),
        .ram_a_en_o         (ram_porta_en_w),
        .ram_a_we_o         (ram_porta_we_w),
        .ram_a_addr_o       (ram_porta_addr_w),
        .ram_a_wdata_o      (ram_porta_wdata_w),
        .ram_a_rdata_i      (ram_porta_rdata_w),
        .ram_b_en_o         (ram_portb_en_w),
        .ram_b_we_o         (ram_portb_we_w),
        .ram_b_addr_o       (ram_portb_addr_w),
        .ram_b_wdata_o      (ram_portb_wdata_w),
        .ram_b_rdata_i      (ram_portb_rdata_w),
        .coproc_cfg_req_o   (coproc_cfg_req_w),
        .coproc_cfg_we_o    (coproc_cfg_we_w),
        .coproc_cfg_be_o    (coproc_cfg_be_w),
        .coproc_cfg_addr_o  (coproc_cfg_addr_w),
        .coproc_cfg_wdata_o (coproc_cfg_wdata_w),
        .coproc_cfg_rdata_i (coproc_cfg_rdata_w),
        .coproc_cfg_ready_i (coproc_cfg_ready_w),
        .dma_cfg_req_i      (dma_cfg_req_w),
        .dma_cfg_we_i       (dma_cfg_we_w),
        .dma_cfg_be_i       (dma_cfg_be_w),
        .dma_cfg_addr_i     (dma_cfg_addr_w),
        .dma_cfg_wdata_i    (dma_cfg_wdata_w),
        .dma_cfg_rdata_o    (dma_cfg_rdata_w),
        .dma_cfg_ready_o    (dma_cfg_ready_w),
        .m_axi_awaddr       (axi_awaddr_w),
        .m_axi_awprot       (axi_awprot_w),
        .m_axi_awvalid      (axi_awvalid_w),
        .m_axi_awready      (axi_awready_w),
        .m_axi_wdata        (axi_wdata_w),
        .m_axi_wstrb        (axi_wstrb_w),
        .m_axi_wvalid       (axi_wvalid_w),
        .m_axi_wready       (axi_wready_w),
        .m_axi_bresp        (axi_bresp_w),
        .m_axi_bvalid       (axi_bvalid_w),
        .m_axi_bready       (axi_bready_w),
        .m_axi_araddr       (axi_araddr_w),
        .m_axi_arprot       (axi_arprot_w),
        .m_axi_arvalid      (axi_arvalid_w),
        .m_axi_arready      (axi_arready_w),
        .m_axi_rdata        (axi_rdata_w),
        .m_axi_rresp        (axi_rresp_w),
        .m_axi_rvalid       (axi_rvalid_w),
        .m_axi_rready       (axi_rready_w)
    );

    dual_port_ram #(
        .ADDR_WIDTH (RAM_ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .INIT_FILE  (DMEM_INIT_FILE)
    ) u_dmem (
        .clk_i     (clk_i),
        .a_en_i    (ram_porta_en_w),
        .a_we_i    (ram_porta_we_w),
        .a_addr_i  (ram_porta_addr_w),
        .a_wdata_i (ram_porta_wdata_w),
        .a_rdata_o (ram_porta_rdata_w),
        .b_en_i    (ram_portb_en_w),
        .b_we_i    (ram_portb_we_w),
        .b_addr_i  (ram_portb_addr_w),
        .b_wdata_i (ram_portb_wdata_w),
        .b_rdata_o (ram_portb_rdata_w)
    );

    systolic_coprocessor #(
        .ARRAY_SIZE (ARRAY_SIZE),
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH),
        .ROUND_MODE (ROUND_MODE),
        .SHIFT_BITS (SHIFT_BITS)
    ) u_coproc (
        .clk_i              (clk_i),
        .rst_n_i            (rst_n_i),
        .irq_o              (irq_w),
        .coproc_cfg_req_i   (coproc_cfg_req_w),
        .coproc_cfg_we_i    (coproc_cfg_we_w),
        .coproc_cfg_be_i    (coproc_cfg_be_w),
        .coproc_cfg_addr_i  (coproc_cfg_addr_w),
        .coproc_cfg_wdata_i (coproc_cfg_wdata_w),
        .coproc_cfg_rdata_o (coproc_cfg_rdata_w),
        .coproc_cfg_ready_o (coproc_cfg_ready_w),
        .dma_cfg_req_o      (dma_cfg_req_w),
        .dma_cfg_we_o       (dma_cfg_we_w),
        .dma_cfg_be_o       (dma_cfg_be_w),
        .dma_cfg_addr_o     (dma_cfg_addr_w),
        .dma_cfg_wdata_o    (dma_cfg_wdata_w),
        .dma_cfg_rdata_i    (dma_cfg_rdata_w),
        .dma_cfg_ready_i    (dma_cfg_ready_w),
        .s_axi_awaddr_i     (axi_awaddr_w),
        .s_axi_awprot_i     (axi_awprot_w),
        .s_axi_awvalid_i    (axi_awvalid_w),
        .s_axi_awready_o    (axi_awready_w),
        .s_axi_wdata_i      (axi_wdata_w),
        .s_axi_wstrb_i      (axi_wstrb_w),
        .s_axi_wvalid_i     (axi_wvalid_w),
        .s_axi_wready_o     (axi_wready_w),
        .s_axi_bresp_o      (axi_bresp_w),
        .s_axi_bvalid_o     (axi_bvalid_w),
        .s_axi_bready_i     (axi_bready_w),
        .s_axi_araddr_i     (axi_araddr_w),
        .s_axi_arprot_i     (axi_arprot_w),
        .s_axi_arvalid_i    (axi_arvalid_w),
        .s_axi_arready_o    (axi_arready_w),
        .s_axi_rdata_o      (axi_rdata_w),
        .s_axi_rresp_o      (axi_rresp_w),
        .s_axi_rvalid_o     (axi_rvalid_w),
        .s_axi_rready_i     (axi_rready_w)
    );
endmodule
