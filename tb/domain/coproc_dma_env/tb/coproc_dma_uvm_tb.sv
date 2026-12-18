`timescale 1ns/1ps
`include "uvm_macros.sv"

// -----------------------------------------------------------------------------
// coproc_dma_uvm_tb - topo nao sintetizavel do ambiente coproc_dma_env.
//   systolic_coprocessor (u_coproc) <-> dma_controller (u_dma) ligados DIRETAMENTE:
//     dma_cfg_*  coproc -> dma     (interface dma_cfg_if, monitorada)
//     AXI4-Lite  dma -> coproc     (interface dma_axi_if, monitorada)
//   Fronteiras externas:  coproc_cfg_if (MMIO), dma_mem_uvm_if (RAM), coproc_irq_if (irq_o)
// Parametros do DUT (sobrescrevivel: xrun -defparam coproc_dma_uvm_tb.ARRAY_SIZE=8 ...).
// -----------------------------------------------------------------------------
`ifndef DMA_MEM_UVM_IF
  `define DMA_MEM_UVM_IF dma_mem_uvm_if   // o RTL ja tem um MODULO dma_mem_if
`endif

module coproc_dma_uvm_tb;
  import uvm_pkg::*;
  import coproc_dma_test_pkg::*;

  parameter integer ARRAY_SIZE    = 4;
  parameter integer ROUND_MODE    = 0;
  parameter integer SHIFT_BITS    = 0;
  parameter real    CLK_PERIOD_NS = 10.0;

  logic clk_i   = 1'b0;
  logic rst_n_i = 1'b0;

  always #(CLK_PERIOD_NS / 2.0) clk_i = ~clk_i;

  initial begin
    rst_n_i = 1'b0;
    repeat (5) @(posedge clk_i);
    @(negedge clk_i);
    rst_n_i = 1'b1;
  end

  // ---------------------------------------------------------------- interfaces
  coproc_cfg_if     coproc_cfg_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_cfg_if        dma_cfg_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_axi_if        dma_axi_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  `DMA_MEM_UVM_IF   dma_mem_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  coproc_irq_if     coproc_irq_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));

  // ---------------------------------------------------------------- DUTs
  systolic_coprocessor #(
    .ARRAY_SIZE (ARRAY_SIZE),
    .DATA_WIDTH (32),
    .ADDR_WIDTH (32),
    .ROUND_MODE (ROUND_MODE),
    .SHIFT_BITS (SHIFT_BITS)
  ) u_coproc (
    .clk_i              (clk_i),
    .rst_n_i            (rst_n_i),
    .irq_o              (coproc_irq_vif.irq),
    // MMIO (fronteira externa)
    .coproc_cfg_req_i   (coproc_cfg_vif.req),
    .coproc_cfg_we_i    (coproc_cfg_vif.we),
    .coproc_cfg_be_i    (coproc_cfg_vif.be),
    .coproc_cfg_addr_i  (coproc_cfg_vif.addr),
    .coproc_cfg_wdata_i (coproc_cfg_vif.wdata),
    .coproc_cfg_rdata_o (coproc_cfg_vif.rdata),
    .coproc_cfg_ready_o (coproc_cfg_vif.ready),
    // mestre de configuracao do DMA (interno)
    .dma_cfg_req_o      (dma_cfg_vif.req),
    .dma_cfg_we_o       (dma_cfg_vif.we),
    .dma_cfg_be_o       (dma_cfg_vif.be),
    .dma_cfg_addr_o     (dma_cfg_vif.addr),
    .dma_cfg_wdata_o    (dma_cfg_vif.wdata),
    .dma_cfg_rdata_i    (dma_cfg_vif.rdata),
    .dma_cfg_ready_i    (dma_cfg_vif.ready),
    // escravo AXI4-Lite (interno)
    .s_axi_awaddr_i     (dma_axi_vif.awaddr),
    .s_axi_awprot_i     (dma_axi_vif.awprot),
    .s_axi_awvalid_i    (dma_axi_vif.awvalid),
    .s_axi_awready_o    (dma_axi_vif.awready),
    .s_axi_wdata_i      (dma_axi_vif.wdata),
    .s_axi_wstrb_i      (dma_axi_vif.wstrb),
    .s_axi_wvalid_i     (dma_axi_vif.wvalid),
    .s_axi_wready_o     (dma_axi_vif.wready),
    .s_axi_bresp_o      (dma_axi_vif.bresp),
    .s_axi_bvalid_o     (dma_axi_vif.bvalid),
    .s_axi_bready_i     (dma_axi_vif.bready),
    .s_axi_araddr_i     (dma_axi_vif.araddr),
    .s_axi_arprot_i     (dma_axi_vif.arprot),
    .s_axi_arvalid_i    (dma_axi_vif.arvalid),
    .s_axi_arready_o    (dma_axi_vif.arready),
    .s_axi_rdata_o      (dma_axi_vif.rdata),
    .s_axi_rresp_o      (dma_axi_vif.rresp),
    .s_axi_rvalid_o     (dma_axi_vif.rvalid),
    .s_axi_rready_i     (dma_axi_vif.rready)
  );

  dma_controller #(
    .ADDR_WIDTH     (32),
    .DATA_WIDTH     (32),
    .CNT_WIDTH      (16),
    .MEM_RD_LATENCY (1)
  ) u_dma (
    .clk_i         (clk_i),
    .rst_n_i       (rst_n_i),
    .cfg_req_i     (dma_cfg_vif.req),
    .cfg_we_i      (dma_cfg_vif.we),
    .cfg_be_i      (dma_cfg_vif.be),
    .cfg_addr_i    (dma_cfg_vif.addr),
    .cfg_wdata_i   (dma_cfg_vif.wdata),
    .cfg_rdata_o   (dma_cfg_vif.rdata),
    .cfg_ready_o   (dma_cfg_vif.ready),
    // RAM (fronteira externa: dma_mem_agent)
    .mem_req_o     (dma_mem_vif.req),
    .mem_we_o      (dma_mem_vif.we),
    .mem_be_o      (dma_mem_vif.be),
    .mem_addr_o    (dma_mem_vif.addr),
    .mem_wdata_o   (dma_mem_vif.wdata),
    .mem_rdata_i   (dma_mem_vif.rdata),
    .mem_ready_i   (dma_mem_vif.ready),
    // AXI4-Lite master (interno)
    .m_axi_awaddr  (dma_axi_vif.awaddr),
    .m_axi_awprot  (dma_axi_vif.awprot),
    .m_axi_awvalid (dma_axi_vif.awvalid),
    .m_axi_awready (dma_axi_vif.awready),
    .m_axi_wdata   (dma_axi_vif.wdata),
    .m_axi_wstrb   (dma_axi_vif.wstrb),
    .m_axi_wvalid  (dma_axi_vif.wvalid),
    .m_axi_wready  (dma_axi_vif.wready),
    .m_axi_bresp   (dma_axi_vif.bresp),
    .m_axi_bvalid  (dma_axi_vif.bvalid),
    .m_axi_bready  (dma_axi_vif.bready),
    .m_axi_araddr  (dma_axi_vif.araddr),
    .m_axi_arprot  (dma_axi_vif.arprot),
    .m_axi_arvalid (dma_axi_vif.arvalid),
    .m_axi_arready (dma_axi_vif.arready),
    .m_axi_rdata   (dma_axi_vif.rdata),
    .m_axi_rresp   (dma_axi_vif.rresp),
    .m_axi_rvalid  (dma_axi_vif.rvalid),
    .m_axi_rready  (dma_axi_vif.rready)
  );

  // ---------------------------------------------------------------- config_db + run_test
  initial begin
    uvm_config_db#(int )::set(null, "*", "ARRAY_SIZE",    ARRAY_SIZE);
    uvm_config_db#(int )::set(null, "*", "ROUND_MODE",    ROUND_MODE);
    uvm_config_db#(int )::set(null, "*", "SHIFT_BITS",    SHIFT_BITS);
    uvm_config_db#(int )::set(null, "*", "DATA_WIDTH",    32);
    uvm_config_db#(int )::set(null, "*", "ADDR_WIDTH",    32);
    uvm_config_db#(real)::set(null, "*", "clk_period_ns", CLK_PERIOD_NS);

    uvm_config_db#(virtual coproc_cfg_if   )::set(null, "uvm_test_top.env.coproc_cfg_agt*", "vif", coproc_cfg_vif);
    uvm_config_db#(virtual dma_cfg_if      )::set(null, "uvm_test_top.env.dma_cfg_agt*",    "vif", dma_cfg_vif);
    uvm_config_db#(virtual dma_axi_if      )::set(null, "uvm_test_top.env.dma_axi_agt*",    "vif", dma_axi_vif);
    uvm_config_db#(virtual `DMA_MEM_UVM_IF )::set(null, "uvm_test_top.env.dma_mem_agt*",    "vif", dma_mem_vif);
    uvm_config_db#(virtual coproc_irq_if   )::set(null, "uvm_test_top.env.irq_mon*",        "vif", coproc_irq_vif);

    run_test();
  end
endmodule
