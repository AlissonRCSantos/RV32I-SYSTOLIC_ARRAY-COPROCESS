`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// coproc_irq_if - observa a saida irq_o do systolic_coprocessor (alinhada ao CONTRACT.md).
//   irq : dirigido pelo DUT. Somente monitor.
//   cyc : contador de ciclos desde o reset, comum a todas as interfaces do ambiente,
//         usado pelo scoreboard para medir distancias em ciclos entre eventos.
// -----------------------------------------------------------------------------
interface coproc_irq_if (input logic clk_i, input logic rst_n_i);
  logic irq;

  longint unsigned cyc;
  always @(posedge clk_i or negedge rst_n_i)
    if (!rst_n_i) cyc <= 0;
    else          cyc <= cyc + 1;

  clocking mon_cb @(posedge clk_i);
    default input #1step;
    input irq, cyc;
  endclocking
endinterface
