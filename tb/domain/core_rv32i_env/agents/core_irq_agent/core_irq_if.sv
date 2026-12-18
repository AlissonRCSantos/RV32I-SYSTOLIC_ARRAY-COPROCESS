// -----------------------------------------------------------------------------
// core_irq_if - interface de estimulo/monitoramento de interrupcao externa irq_i.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface core_irq_if (
  input logic clk_i,
  input logic rst_n_i
);
  logic irq;
endinterface
