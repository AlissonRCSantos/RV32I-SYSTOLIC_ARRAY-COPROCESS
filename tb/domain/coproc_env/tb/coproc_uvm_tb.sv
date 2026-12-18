`timescale 1ns/1ps
`include "uvm_macros.svh"

// -----------------------------------------------------------------------------
// coproc_uvm_tb - top-level nao sintetizavel do coproc_env (spec secao 2).
//   * Parametros de elaboracao ARRAY_SIZE, ROUND_MODE e SHIFT_BITS, propagados ao DUT
//     e ao uvm_config_db (o scoreboard os repassa ao Golden Model).
//     Sobrescreva com xrun -defparam coproc_uvm_tb.ARRAY_SIZE=8 (ou -G no Verilator).
//   * clk_i e rst_n_i
//   * Interfaces: coproc_cfg_if, dma_emu_cfg_if (dma_cfg_*), dma_axi_if, coproc_irq_if
//   * config_db (chave "vif" nos caminhos do CONTRACT.md) e run_test()
// -----------------------------------------------------------------------------
module coproc_uvm_tb;
  import uvm_pkg::*;
  import coproc_test_pkg::*;

  parameter integer ARRAY_SIZE    = 4;
  parameter integer ROUND_MODE    = 0;
  parameter integer SHIFT_BITS    = 0;
  parameter integer DATA_WIDTH    = 32;
  parameter integer ADDR_WIDTH    = 32;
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
  coproc_cfg_if  coproc_cfg_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_emu_cfg_if dma_cfg_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  dma_axi_if     dma_axi_vif    (.clk_i(clk_i), .rst_n_i(rst_n_i));
  coproc_irq_if  irq_vif        (.clk_i(clk_i), .rst_n_i(rst_n_i));

  // ---------------------------------------------------------------- DUT
  systolic_coprocessor #(
    .ARRAY_SIZE (ARRAY_SIZE),
    .DATA_WIDTH (DATA_WIDTH),
    .ADDR_WIDTH (ADDR_WIDTH),
    .ROUND_MODE (ROUND_MODE),
    .SHIFT_BITS (SHIFT_BITS)
  ) u_dut (
    .clk_i              (clk_i),
    .rst_n_i            (rst_n_i),
    .irq_o              (irq_vif.irq),

    .coproc_cfg_req_i   (coproc_cfg_vif.req),
    .coproc_cfg_we_i    (coproc_cfg_vif.we),
    .coproc_cfg_be_i    (coproc_cfg_vif.be),
    .coproc_cfg_addr_i  (coproc_cfg_vif.addr),
    .coproc_cfg_wdata_i (coproc_cfg_vif.wdata),
    .coproc_cfg_rdata_o (coproc_cfg_vif.rdata),
    .coproc_cfg_ready_o (coproc_cfg_vif.ready),

    .dma_cfg_req_o      (dma_cfg_vif.req),
    .dma_cfg_we_o       (dma_cfg_vif.we),
    .dma_cfg_be_o       (dma_cfg_vif.be),
    .dma_cfg_addr_o     (dma_cfg_vif.addr),
    .dma_cfg_wdata_o    (dma_cfg_vif.wdata),
    .dma_cfg_rdata_i    (dma_cfg_vif.rdata),
    .dma_cfg_ready_i    (dma_cfg_vif.ready),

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

  // ---------------------------------------------------------------- config_db + run_test
  initial begin
    uvm_config_db#(int )::set(null, "*", "ARRAY_SIZE",    ARRAY_SIZE);
    uvm_config_db#(int )::set(null, "*", "ROUND_MODE",    ROUND_MODE);
    uvm_config_db#(int )::set(null, "*", "SHIFT_BITS",    SHIFT_BITS);
    uvm_config_db#(int )::set(null, "*", "DATA_WIDTH",    DATA_WIDTH);
    uvm_config_db#(int )::set(null, "*", "ADDR_WIDTH",    ADDR_WIDTH);
    uvm_config_db#(real)::set(null, "*", "clk_period_ns", CLK_PERIOD_NS);

    uvm_config_db#(virtual coproc_cfg_if )::set(null, "uvm_test_top.env.coproc_cfg_agt*", "vif",     coproc_cfg_vif);
    uvm_config_db#(virtual dma_emu_cfg_if)::set(null, "uvm_test_top.env.dma_emu_agt*",    "cfg_vif", dma_cfg_vif);
    uvm_config_db#(virtual dma_axi_if    )::set(null, "uvm_test_top.env.dma_emu_agt*",    "axi_vif", dma_axi_vif);
    uvm_config_db#(virtual coproc_irq_if )::set(null, "uvm_test_top.env.irq_mon",         "vif",     irq_vif);
    uvm_config_db#(virtual coproc_irq_if )::set(null, "uvm_test_top.env.sb",              "irq_vif", irq_vif);

    run_test();
  end
endmodule
