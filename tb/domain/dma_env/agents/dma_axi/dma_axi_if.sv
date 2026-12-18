`timescale 1ns/1ps
interface dma_axi_if (input logic clk_i, input logic rst_n_i);
  logic [31:0] awaddr;  logic [2:0] awprot;  logic awvalid;  logic awready;
  logic [31:0] wdata;   logic [3:0] wstrb;   logic wvalid;   logic wready;
  logic [1:0]  bresp;   logic bvalid;        logic bready;
  logic [31:0] araddr;  logic [2:0] arprot;  logic arvalid;  logic arready;
  logic [31:0] rdata;   logic [1:0] rresp;   logic rvalid;   logic rready;

  clocking cb @(posedge clk_i);
    default input #1step;
    input awaddr, awprot, awvalid, awready, wdata, wstrb, wvalid, wready, bresp, bvalid, bready,
          araddr, arprot, arvalid, arready, rdata, rresp, rvalid, rready;
  endclocking
endinterface
