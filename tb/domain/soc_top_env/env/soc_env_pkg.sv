// -----------------------------------------------------------------------------
// soc_env_pkg - pacote do ambiente soc_top_env.
// -----------------------------------------------------------------------------
package soc_env_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import soc_mem_agent_pkg::*;
  import soc_bus_agent_pkg::*;

  `include "soc_ref_model.svh"
  `include "soc_scoreboard.svh"
  `include "soc_coverage.svh"
  `include "soc_env.svh"
endpackage
