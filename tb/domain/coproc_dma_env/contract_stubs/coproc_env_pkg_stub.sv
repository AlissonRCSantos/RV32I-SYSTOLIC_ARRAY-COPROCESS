`timescale 1ns/1ps
`include "uvm_macros.svh"
// ESQUELETO DE CONTRATO (coproc_env): so o que o coproc_dma_env usa. Sem comportamento.
package coproc_env_pkg;
  import uvm_pkg::*;

  typedef enum {IRQ_ROSE, IRQ_FELL} irq_ev_e;

  class coproc_cfg_seq_item extends uvm_sequence_item;
    `uvm_object_utils(coproc_cfg_seq_item)
    rand logic        we;
    rand logic [7:0]  addr;
    rand logic [3:0]  be;
    rand logic [31:0] wdata;
    logic [31:0]      rdata;     // o DRIVER preenche na leitura (mesmo handle do item)
    logic             ready;
    constraint c_addr_valid { addr inside {8'h00,8'h04,8'h08,8'h0C,8'h10,8'h14,8'h18,8'h1C}; }
    constraint c_word_align { addr[1:0] == 2'b00; }
    function new(string name="coproc_cfg_seq_item"); super.new(name); endfunction
  endclass

  class coproc_irq_seq_item extends uvm_sequence_item;
    `uvm_object_utils(coproc_irq_seq_item)
    logic    irq_level;
    irq_ev_e event_type;
    time     timestamp;
    function new(string name="coproc_irq_seq_item"); super.new(name); endfunction
  endclass

  class coproc_cfg_agent extends uvm_agent;
    `uvm_component_utils(coproc_cfg_agent)
    uvm_sequencer #(coproc_cfg_seq_item)      sqr;
    uvm_analysis_port #(coproc_cfg_seq_item)  ap;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      ap  = new("ap", this);
      sqr = uvm_sequencer#(coproc_cfg_seq_item)::type_id::create("sqr", this);
    endfunction
  endclass

  class irq_monitor extends uvm_monitor;
    `uvm_component_utils(irq_monitor)
    uvm_analysis_port #(coproc_irq_seq_item) ap;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase); super.build_phase(phase); ap = new("ap", this); endfunction
  endclass
endpackage
