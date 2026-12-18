`timescale 1ns/1ps
`include "uvm_macros.sv"

package coproc_dma_env_pkg;
  import uvm_pkg::*;
  import dma_env_pkg::*;       // dma_mem/cfg/axi_agent e seq_items (reuso)
  import coproc_env_pkg::*;    // coproc_cfg_agent, irq_monitor e seq_items (reuso)

  `include "coproc_dma_types.sv"
  `include "coproc_dma_op_item.sv"
  `include "coproc_ref_wrapper.sv"
  `include "coproc_dma_scoreboard.sv"
  `include "coproc_dma_coverage.sv"
  `include "coproc_dma_probe.sv"
  `include "coproc_dma_vseq_lib.sv"
  `include "coproc_dma_env.sv"
endpackage
