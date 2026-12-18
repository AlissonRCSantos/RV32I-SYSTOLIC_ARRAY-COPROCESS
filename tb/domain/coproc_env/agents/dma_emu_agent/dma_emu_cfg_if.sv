`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// dma_emu_cfg_if - barramento dma_cfg_* visto pelo dma_emu_agent.
//   Mesmos sinais do dma_cfg_if do CONTRACT.md, com direcoes invertidas em relacao
//   ao mfe_env:
//     req/we/be/addr/wdata : dirigidos pelo DUT (coproc_dma_ctrl, mestre)
//     rdata/ready          : dirigidos pelo dma_cfg_responder (escravo emulado)
//   Nome proprio para nao colidir com o dma_cfg_if do mfe_env, cujo clocking block
//   dirige req/we/be/addr/wdata (aqui esses fios sao saidas do DUT).
// -----------------------------------------------------------------------------
interface dma_emu_cfg_if (input logic clk_i, input logic rst_n_i);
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
