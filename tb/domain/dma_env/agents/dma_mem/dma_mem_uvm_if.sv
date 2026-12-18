`timescale 1ns/1ps
interface dma_mem_uvm_if (input logic clk_i, input logic rst_n_i);
  logic        req;
  logic        we;
  logic [3:0]  be;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;

  clocking cb @(posedge clk_i);
    default input #1step;
    input req, we, be, addr, wdata, rdata, ready;
  endclocking
endinterface
