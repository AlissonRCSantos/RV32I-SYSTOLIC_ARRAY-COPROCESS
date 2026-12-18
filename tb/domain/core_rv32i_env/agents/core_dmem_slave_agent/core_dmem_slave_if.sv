// -----------------------------------------------------------------------------
// core_dmem_slave_if - interface escrava reativa da memoria de dados (DMEM 64 KB).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface core_dmem_slave_if (
  input logic clk_i,
  input logic rst_n_i
);
  logic        req;
  logic        we;
  logic [3:0]  be;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;
endinterface
