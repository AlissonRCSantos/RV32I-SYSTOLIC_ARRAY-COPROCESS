`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ram_dp_if.sv - interfaces das duas portas da Dual-Port RAM (64 KB, 16384 x 32b).
//   ram_porta_if : Porta A (Core RV32I via bus_arbiter)
//   ram_portb_if : Porta B (DMA via bus_arbiter)
//   en/we/addr/wdata : dirigidos pelo DUT (memory_front_end)
//   rdata            : dirigido pelo driver do ram_dp_agent (UVM_ACTIVE) ou pela
//                      dual_port_ram real (UVM_PASSIVE no soc_top_env)
// -----------------------------------------------------------------------------
interface ram_porta_if (input logic clk_i, input logic rst_n_i);
  logic        en;
  logic [3:0]  we;
  logic [13:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input en, we, addr, wdata, rdata, cyc;
  endclocking
endinterface

interface ram_portb_if (input logic clk_i, input logic rst_n_i);
  logic        en;
  logic [3:0]  we;
  logic [13:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input en, we, addr, wdata, rdata, cyc;
  endclocking
endinterface
