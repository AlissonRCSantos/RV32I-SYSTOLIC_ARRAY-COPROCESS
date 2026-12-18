`timescale 1ns/1ps
// Interface de configuracao nativa do dma_controller (cfg_*).
interface dma_cfg_if (input logic clk_i, input logic rst_n_i);
  logic        req;
  logic        we;
  logic [3:0]  be;
  logic [7:0]  addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;

  clocking cb @(posedge clk_i);
    default input #1step;
    input req, we, be, addr, wdata, rdata, ready;
  endclocking
endinterface
