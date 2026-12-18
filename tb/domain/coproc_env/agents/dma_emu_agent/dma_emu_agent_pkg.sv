`timescale 1ns/1ps
`include "uvm_macros.svh"

// -----------------------------------------------------------------------------
// dma_emu_agent_pkg - agente reativo de emulacao do DMA usado pelo coproc_env.
// Pacote separado: as classes dma_cfg_seq_item / dma_axi_seq_item ficam fora do
// escopo de quem importa coproc_env_pkg, sem colidir com o dma_env_pkg.
// -----------------------------------------------------------------------------
package dma_emu_agent_pkg;
  import uvm_pkg::*;

  `include "dma_emu_items.svh"
  `include "dma_emu_cfg.svh"
  `include "dma_emu_state.svh"
  `include "dma_cfg_responder.svh"
  `include "dma_axi_master_drv.svh"
  `include "dma_emu_monitors.svh"
  `include "dma_emu_agent.svh"
endpackage
