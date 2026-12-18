`timescale 1ns/1ps
`include "uvm_macros.svh"
// ESQUELETO DE CONTRATO (dma_env): so o que o coproc_dma_env usa. Serve para checar compilacao;
// NAO tem comportamento. Substituir pelo dma_env_pkg real.
package dma_env_pkg;
  import uvm_pkg::*;

  class dma_cfg_seq_item extends uvm_sequence_item;
    `uvm_object_utils(dma_cfg_seq_item)
    rand logic        we;
    rand logic [7:0]  addr;
    rand logic [3:0]  be;
    rand logic [31:0] wdata;
    logic [31:0]      rdata;
    logic             ready;
    function new(string name="dma_cfg_seq_item"); super.new(name); endfunction
  endclass

  class dma_mem_seq_item extends uvm_sequence_item;
    `uvm_object_utils(dma_mem_seq_item)
    logic             we;
    logic [31:0]      addr;
    logic [3:0]       be;
    logic [31:0]      wdata;
    rand logic [31:0] rdata;               // leitura: dado devolvido ao DMA
    rand int unsigned stall_cycles;        // OBSERVADO pelo monitor: ciclos com req=1 e ready=0
    function new(string name="dma_mem_seq_item"); super.new(name); endfunction
  endclass

  class dma_axi_seq_item extends uvm_sequence_item;
    `uvm_object_utils(dma_axi_seq_item)
    logic        is_write;
    logic [31:0] addr;
    logic [31:0] wdata;
    logic [3:0]  wstrb;
    logic [31:0] rdata;
    logic [1:0]  resp;                     // bresp (escrita) ou rresp (leitura)
    function new(string name="dma_axi_seq_item"); super.new(name); endfunction
  endclass

  class dma_cfg_agent extends uvm_agent;
    `uvm_component_utils(dma_cfg_agent)
    uvm_analysis_port #(dma_cfg_seq_item) ap;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase); super.build_phase(phase); ap = new("ap", this); endfunction
  endclass

  class dma_axi_agent extends uvm_agent;
    `uvm_component_utils(dma_axi_agent)
    uvm_analysis_port #(dma_axi_seq_item) ap;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase); super.build_phase(phase); ap = new("ap", this); endfunction
  endclass

  class dma_mem_agent extends uvm_agent;
    `uvm_component_utils(dma_mem_agent)
    uvm_analysis_port #(dma_mem_seq_item) ap;
    logic [31:0] ram [16384];
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase); super.build_phase(phase); ap = new("ap", this); endfunction
    function void write_word(logic [31:0] addr, logic [31:0] data); ram[addr[15:2]] = data; endfunction
    function logic [31:0] read_word(logic [31:0] addr); return ram[addr[15:2]]; endfunction
    function void set_stall(bit en, int unsigned max_cycles); endfunction
  endclass
endpackage
