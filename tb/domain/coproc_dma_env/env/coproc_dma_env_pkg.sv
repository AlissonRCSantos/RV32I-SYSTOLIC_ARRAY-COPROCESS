`timescale 1ns/1ps
`include "uvm_macros.svh"

package coproc_dma_env_pkg;
  import uvm_pkg::*;
  import dma_env_pkg::*;       // dma_mem/cfg/axi_agent e seq_items (reuso)
  import coproc_env_pkg::*;    // coproc_cfg_agent, irq_monitor e seq_items (reuso)

  `include "coproc_dma_types.svh"
  `include "coproc_dma_op_item.svh"
  `include "coproc_ref_wrapper.svh"
  `include "coproc_dma_scoreboard.svh"
  `include "coproc_dma_coverage.svh"
  `include "coproc_dma_probe.svh"
  `include "coproc_dma_vseq_lib.svh"
  `include "coproc_dma_env.svh"
endpackage
