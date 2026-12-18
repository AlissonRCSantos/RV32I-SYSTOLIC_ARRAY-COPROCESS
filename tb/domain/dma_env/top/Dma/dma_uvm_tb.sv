`timescale 1ns/1ps
module dma_uvm_tb;
  import uvm_pkg::*;
  import dma_tests_pkg::*;

  logic clk_i   = 1'b0;
  logic rst_n_i = 1'b0;

  always #5ns clk_i = ~clk_i;

  initial begin
    repeat (5) @(posedge clk_i);
    rst_n_i = 1'b1;
  end

  dma_cfg_if     cfg_if (clk_i, rst_n_i);
  dma_mem_uvm_if mem_if (clk_i, rst_n_i);
  dma_axi_if     axi_if (clk_i, rst_n_i);

  dma_controller dut (
    .clk_i         (clk_i),
    .rst_n_i       (rst_n_i),
    // cfg_*
    .cfg_req_i     (cfg_if.req),
    .cfg_we_i      (cfg_if.we),
    .cfg_be_i      (cfg_if.be),
    .cfg_addr_i    (cfg_if.addr),
    .cfg_wdata_i   (cfg_if.wdata),
    .cfg_rdata_o   (cfg_if.rdata),
    .cfg_ready_o   (cfg_if.ready),
    // mem_*
    .mem_req_o     (mem_if.req),
    .mem_we_o      (mem_if.we),
    .mem_be_o      (mem_if.be),
    .mem_addr_o    (mem_if.addr),
    .mem_wdata_o   (mem_if.wdata),
    .mem_rdata_i   (mem_if.rdata),
    .mem_ready_i   (mem_if.ready),
    // m_axi_*
    .m_axi_awaddr  (axi_if.awaddr),
    .m_axi_awprot  (axi_if.awprot),
    .m_axi_awvalid (axi_if.awvalid),
    .m_axi_awready (axi_if.awready),
    .m_axi_wdata   (axi_if.wdata),
    .m_axi_wstrb   (axi_if.wstrb),
    .m_axi_wvalid  (axi_if.wvalid),
    .m_axi_wready  (axi_if.wready),
    .m_axi_bresp   (axi_if.bresp),
    .m_axi_bvalid  (axi_if.bvalid),
    .m_axi_bready  (axi_if.bready),
    .m_axi_araddr  (axi_if.araddr),
    .m_axi_arprot  (axi_if.arprot),
    .m_axi_arvalid (axi_if.arvalid),
    .m_axi_arready (axi_if.arready),
    .m_axi_rdata   (axi_if.rdata),
    .m_axi_rresp   (axi_if.rresp),
    .m_axi_rvalid  (axi_if.rvalid),
    .m_axi_rready  (axi_if.rready)
  );

  initial begin
    uvm_config_db#(virtual dma_cfg_if)::set(null, "uvm_test_top.env.cfg_agt", "vif", cfg_if);
    uvm_config_db#(virtual dma_mem_uvm_if)::set(null, "uvm_test_top.env.mem_agt", "vif", mem_if);
    uvm_config_db#(virtual dma_axi_if)::set(null, "uvm_test_top.env.axi_agt", "vif", axi_if);
    run_test();
  end

`ifdef DUMP_SHM
  initial begin
    $shm_open("waves.shm");
    $shm_probe("ACTF");
  end
`endif
endmodule
