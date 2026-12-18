`timescale 1ns/1ps
`include "uvm_macros.svh"

// -----------------------------------------------------------------------------
// core_dmem_agent_pkg - agente MESTRE da interface de dados do core (core_dmem_*).
//   ACTIVE : sequencer + driver + monitor (mfe_env isolado)
//   PASSIVE: so monitor (soc_top_env, observando o core real)
// -----------------------------------------------------------------------------
package core_dmem_agent_pkg;
  import uvm_pkg::*;

  // Regiao do mapa de memoria visto pelo core (auxiliar para constraints e cobertura)
  typedef enum {REG_RAM, REG_COPROC_MMIO, REG_OUT_OF_MAP} addr_region_e;

  `include "core_dmem_seq_item.svh"
  `include "core_dmem_agent_cfg.svh"
  `include "core_dmem_driver.svh"
  `include "core_dmem_monitor.svh"
  `include "core_dmem_agent.svh"
  `include "core_dmem_seq_lib.svh"
endpackage
