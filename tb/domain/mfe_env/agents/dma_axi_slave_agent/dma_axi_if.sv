`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// dma_axi_if - interface AMBA AXI4-Lite Master do DMA (alinhada ao CONTRACT.md).
//   m_axi_* sem prefixo. No mfe_env o dma_axi_slave_agent responde como escravo.
// -----------------------------------------------------------------------------
interface dma_axi_if (input logic clk_i, input logic rst_n_i);
  logic [31:0] awaddr;
  logic [2:0]  awprot;
  logic        awvalid;
  logic        awready;

  logic [31:0] wdata;
  logic [3:0]  wstrb;
  logic        wvalid;
  logic        wready;

  logic [1:0]  bresp;
  logic        bvalid;
  logic        bready;

  logic [31:0] araddr;
  logic [2:0]  arprot;
  logic        arvalid;
  logic        arready;

  logic [31:0] rdata;
  logic [1:0]  rresp;
  logic        rvalid;
  logic        rready;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input awaddr, awprot, awvalid, awready,
          wdata, wstrb, wvalid, wready,
          bresp, bvalid, bready,
          araddr, arprot, arvalid, arready,
          rdata, rresp, rvalid, rready, cyc;
  endclocking
endinterface
