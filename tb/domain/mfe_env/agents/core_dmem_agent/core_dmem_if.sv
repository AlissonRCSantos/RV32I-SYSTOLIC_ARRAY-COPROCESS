`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// core_dmem_if - interface de dados do core_rv32i (estagio MEM) -> memory_front_end.
//   req/we/be/addr/wdata : dirigidos pelo driver do core_dmem_agent (mestre)
//   rdata/ready/addr_err : dirigidos pelo DUT
// Protocolo: o mestre mantem req e os campos estaveis ate amostrar ready=1 na borda.
// cyc: contador de ciclos desde o fim do reset (identico em todas as interfaces do
// mfe_env); os monitores carimbam cada transacao com ele (cycle_id).
// -----------------------------------------------------------------------------
interface core_dmem_if (input logic clk_i, input logic rst_n_i);
  logic        req;
  logic        we;
  logic [3:0]  be;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;
  logic        addr_err;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking drv_cb @(posedge clk_i);
    default input #1step output #1;
    output req, we, be, addr, wdata;
    input  rdata, ready, addr_err, cyc;
  endclocking

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input req, we, be, addr, wdata, rdata, ready, addr_err, cyc;
  endclocking
endinterface
