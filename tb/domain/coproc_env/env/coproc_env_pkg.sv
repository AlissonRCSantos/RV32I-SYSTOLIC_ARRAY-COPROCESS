`timescale 1ns/1ps
`include "uvm_macros.svh"

// -----------------------------------------------------------------------------
// coproc_env_pkg - ambiente coproc_env. Expoe o que o CONTRACT.md do coproc_dma_env
// usa: coproc_cfg_agent, coproc_cfg_seq_item, irq_monitor, coproc_irq_seq_item, irq_ev_e.
// -----------------------------------------------------------------------------
package coproc_env_pkg;
  import uvm_pkg::*;
  import dma_emu_agent_pkg::*;

  // Agentes do lado do coprocessador
  `include "coproc_cfg_seq_item.svh"
  `include "coproc_cfg_driver.svh"
  `include "coproc_cfg_monitor.svh"
  `include "coproc_cfg_agent.svh"
  `include "coproc_cfg_seq_lib.svh"
  `include "coproc_irq_seq_item.svh"
  `include "irq_monitor.svh"

  // Ambiente
  `include "coproc_types.svh"
  `include "coproc_env_ref_model.svh"
  `include "coproc_scoreboard.svh"
  `include "coproc_cov_collect.svh"
  `include "coproc_vseq_lib.svh"
  `include "coproc_env.svh"
endpackage
