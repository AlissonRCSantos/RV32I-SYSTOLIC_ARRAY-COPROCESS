`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// dma_cfg_if - interface de configuracao do DMA (alinhada ao CONTRACT.md).
//   req/we/be/addr/wdata : dirigidos pelo dma_cfg_driver (mestre no mfe_env)
//   rdata/ready          : dirigidos pelo DUT (dma_controller dentro do MFE)
// -----------------------------------------------------------------------------
interface dma_cfg_if (input logic clk_i, input logic rst_n_i);
  logic        req;
  logic        we;
  logic [3:0]  be;
  logic [7:0]  addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking drv_cb @(posedge clk_i);
    default input #1step output #1;
    output req, we, be, addr, wdata;
    input  rdata, ready, cyc;
  endclocking

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input req, we, be, addr, wdata, rdata, ready, cyc;
  endclocking
endinterface
