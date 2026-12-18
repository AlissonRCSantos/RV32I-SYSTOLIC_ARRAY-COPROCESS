`timescale 1ns/1ps
// ESQUELETO DE CONTRATO (dma_env).
// ATENCAO: o RTL ja tem um *modulo* chamado dma_mem_if (rtl/dma/dma_mem_if.sv). A interface UVM
// nao pode ter o mesmo nome na mesma compilacao; aqui adota-se dma_mem_uvm_if.
// req/we/be/addr/wdata sao dirigidos pelo DMA; rdata/ready sao dirigidos pelo driver do dma_mem_agent.
interface dma_mem_uvm_if (input logic clk_i, input logic rst_n_i);
  logic        req, we;
  logic [3:0]  be;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic [31:0] rdata;
  logic        ready;
endinterface
