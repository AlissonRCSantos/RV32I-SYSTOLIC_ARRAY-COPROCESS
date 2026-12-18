`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// coproc_cfg_if - interface MMIO Core -> Coprocessador (alinhada ao CONTRACT.md).
//   req/we/be/addr/wdata : dirigidos pelo DUT (memory_front_end / memory_decoder)
//   rdata/ready          : dirigidos pelo slave responder (coproc_cfg_slave_driver)
// -----------------------------------------------------------------------------
interface coproc_cfg_if (input logic clk_i, input logic rst_n_i);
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

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input req, we, be, addr, wdata, rdata, ready, cyc;
  endclocking
endinterface
