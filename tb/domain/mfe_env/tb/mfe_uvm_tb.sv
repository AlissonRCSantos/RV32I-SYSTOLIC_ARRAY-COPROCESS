`timescale 1ns/1ps
`include "uvm_macros.svh"

// -----------------------------------------------------------------------------
// mfe_uvm_tb - top-level nao sintetizavel do ambiente mfe_env (Spec secao 2).
//   * Define e propaga parametros (DATA_WIDTH=32, ADDR_WIDTH=32, DMEM_WORDS=16384)
//   * Gera clk_i e rst_n_i
//   * Instancia o DUT (memory_front_end) e as 6 interfaces virtuais de fronteira:
//       core_dmem_if, coproc_cfg_if, dma_cfg_if, dma_axi_if, ram_porta_if, ram_portb_if
//   * Registra todas as interfaces/parametros no uvm_config_db e invoca run_test()
// -----------------------------------------------------------------------------
module mfe_uvm_tb;
  import uvm_pkg::*;
  import mfe_test_pkg::*;

  parameter integer DATA_WIDTH     = 32;
  parameter integer ADDR_WIDTH     = 32;
  parameter integer DMEM_WORDS     = 16384;
  parameter integer RAM_ADDR_WIDTH = $clog2(DMEM_WORDS);
  parameter integer DMA_CNT_WIDTH  = 16;
  parameter real    CLK_PERIOD_NS  = 10.0;

  logic clk_i   = 1'b0;
  logic rst_n_i = 1'b0;

  always #(CLK_PERIOD_NS / 2.0) clk_i = ~clk_i;

  initial begin
    rst_n_i = 1'b0;
    repeat (5) @(posedge clk_i);
    @(negedge clk_i);
    rst_n_i = 1'b1;
  end

  // ---------------------------------------------------------------- interfaces de fronteira
  core_dmem_if   core_dmem_vif  (.clk_i(clk_i), .rst_n_i(rst_n_i));
  coproc_cfg_if  coproc_cfg_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_cfg_if     dma_cfg_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_axi_if     dma_axi_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  ram_porta_if   ram_porta_vif  (.clk_i(clk_i), .rst_n_i(rst_n_i));
  ram_portb_if   ram_portb_vif  (.clk_i(clk_i), .rst_n_i(rst_n_i));

  // ---------------------------------------------------------------- DUT: memory_front_end
  memory_front_end #(
    .ADDR_WIDTH     (ADDR_WIDTH),
    .DATA_WIDTH     (DATA_WIDTH),
    .RAM_ADDR_WIDTH (RAM_ADDR_WIDTH),
    .DMA_CNT_WIDTH  (DMA_CNT_WIDTH)
  ) u_dut (
    .clk_i              (clk_i),
    .rst_n_i            (rst_n_i),

    // Core RV32I (dados)
    .core_dmem_req_i    (core_dmem_vif.req),
    .core_dmem_we_i     (core_dmem_vif.we),
    .core_dmem_be_i     (core_dmem_vif.be),
    .core_dmem_addr_i   (core_dmem_vif.addr),
    .core_dmem_wdata_i  (core_dmem_vif.wdata),
    .core_dmem_rdata_o  (core_dmem_vif.rdata),
    .core_dmem_ready_o  (core_dmem_vif.ready),
    .addr_err_o         (core_dmem_vif.addr_err),

    // Dual-Port RAM - Porta A (Core)
    .ram_a_en_o         (ram_porta_vif.en),
    .ram_a_we_o         (ram_porta_vif.we),
    .ram_a_addr_o       (ram_porta_vif.addr),
    .ram_a_wdata_o      (ram_porta_vif.wdata),
    .ram_a_rdata_i      (ram_porta_vif.rdata),

    // Dual-Port RAM - Porta B (DMA)
    .ram_b_en_o         (ram_portb_vif.en),
    .ram_b_we_o         (ram_portb_vif.we),
    .ram_b_addr_o       (ram_portb_vif.addr),
    .ram_b_wdata_o      (ram_portb_vif.wdata),
    .ram_b_rdata_i      (ram_portb_vif.rdata),

    // MMIO do coprocessador (Core -> Coproc)
    .coproc_cfg_req_o   (coproc_cfg_vif.req),
    .coproc_cfg_we_o    (coproc_cfg_vif.we),
    .coproc_cfg_be_o    (coproc_cfg_vif.be),
    .coproc_cfg_addr_o  (coproc_cfg_vif.addr),
    .coproc_cfg_wdata_o (coproc_cfg_vif.wdata),
    .coproc_cfg_rdata_i (coproc_cfg_vif.rdata),
    .coproc_cfg_ready_i (coproc_cfg_vif.ready),

    // Configuracao do DMA (Coproc -> DMA)
    .dma_cfg_req_i      (dma_cfg_vif.req),
    .dma_cfg_we_i       (dma_cfg_vif.we),
    .dma_cfg_be_i       (dma_cfg_vif.be),
    .dma_cfg_addr_i     (dma_cfg_vif.addr),
    .dma_cfg_wdata_i    (dma_cfg_vif.wdata),
    .dma_cfg_rdata_o    (dma_cfg_vif.rdata),
    .dma_cfg_ready_o    (dma_cfg_vif.ready),

    // AXI4-Lite Master (DMA -> Coproc)
    .m_axi_awaddr       (dma_axi_vif.awaddr),
    .m_axi_awprot       (dma_axi_vif.awprot),
    .m_axi_awvalid      (dma_axi_vif.awvalid),
    .m_axi_awready      (dma_axi_vif.awready),
    .m_axi_wdata        (dma_axi_vif.wdata),
    .m_axi_wstrb        (dma_axi_vif.wstrb),
    .m_axi_wvalid       (dma_axi_vif.wvalid),
    .m_axi_wready       (dma_axi_vif.wready),
    .m_axi_bresp        (dma_axi_vif.bresp),
    .m_axi_bvalid       (dma_axi_vif.bvalid),
    .m_axi_bready       (dma_axi_vif.bready),
    .m_axi_araddr       (dma_axi_vif.araddr),
    .m_axi_arprot       (dma_axi_vif.arprot),
    .m_axi_arvalid      (dma_axi_vif.arvalid),
    .m_axi_arready      (dma_axi_vif.arready),
    .m_axi_rdata        (dma_axi_vif.rdata),
    .m_axi_rresp        (dma_axi_vif.rresp),
    .m_axi_rvalid       (dma_axi_vif.rvalid),
    .m_axi_rready       (dma_axi_vif.rready)
  );

  // ---------------------------------------------------------------- config_db + run_test
  initial begin
    uvm_config_db#(int )::set(null, "*", "DATA_WIDTH",    DATA_WIDTH);
    uvm_config_db#(int )::set(null, "*", "ADDR_WIDTH",    ADDR_WIDTH);
    uvm_config_db#(int )::set(null, "*", "DMEM_WORDS",    DMEM_WORDS);
    uvm_config_db#(real)::set(null, "*", "clk_period_ns", CLK_PERIOD_NS);

    uvm_config_db#(virtual core_dmem_if )::set(null, "uvm_test_top.env.core_dmem_agt*",  "vif",   core_dmem_vif);
    uvm_config_db#(virtual coproc_cfg_if)::set(null, "uvm_test_top.env.coproc_cfg_agt*", "vif",   coproc_cfg_vif);
    uvm_config_db#(virtual dma_cfg_if   )::set(null, "uvm_test_top.env.dma_cfg_agt*",    "vif",   dma_cfg_vif);
    uvm_config_db#(virtual dma_axi_if   )::set(null, "uvm_test_top.env.dma_axi_agt*",    "vif",   dma_axi_vif);
    uvm_config_db#(virtual ram_porta_if )::set(null, "uvm_test_top.env.ram_dp_agt*",     "vif_a", ram_porta_vif);
    uvm_config_db#(virtual ram_portb_if )::set(null, "uvm_test_top.env.ram_dp_agt*",     "vif_b", ram_portb_vif);

    run_test();
  end
endmodule
