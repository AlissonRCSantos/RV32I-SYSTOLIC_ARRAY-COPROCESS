// -----------------------------------------------------------------------------
// core_imem_if - interface reativa ao PC para entrega de instrucoes ao core_rv32i.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface core_imem_if (
  input logic clk_i,
  input logic rst_n_i
);
  logic        imem_en;
  logic [31:0] imem_addr;
  logic [31:0] imem_rdata;
endinterface
