`timescale 1ns/1ps
// ESQUELETO DE CONTRATO (coproc_env). Substituir pela interface real do coproc_env.
interface coproc_cfg_if (input logic clk_i, input logic rst_n_i);
  logic        req, we;
  logic [3:0]  be;
  logic [7:0]  addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;
endinterface
