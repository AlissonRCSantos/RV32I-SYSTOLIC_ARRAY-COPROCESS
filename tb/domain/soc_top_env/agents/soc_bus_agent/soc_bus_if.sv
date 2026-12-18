// -----------------------------------------------------------------------------
// soc_bus_if - interface passiva de monitoramento do barramento interno (Item 4.2).
// Conectada apenas para leitura passiva no soc_top_uvm_tb.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface soc_bus_if (
  input logic clk_i,
  input logic rst_n_i
);
  logic        core_dmem_req;
  logic        core_dmem_we;
  logic [3:0]  core_dmem_be;
  logic [31:0] core_dmem_addr;
  logic [31:0] core_dmem_wdata;
  logic        core_dmem_ready;
  logic        addr_err;

  logic        ram_a_en;
  logic [3:0]  ram_a_we;
  logic [13:0] ram_a_addr;

  logic        ram_b_en;
  logic [3:0]  ram_b_we;
  logic [13:0] ram_b_addr;

  logic        irq;
  logic        coproc_start;
endinterface
