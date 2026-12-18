// -----------------------------------------------------------------------------
// core_rv32i_env_pkg - pacote do ambiente UVM do core_rv32i.
// -----------------------------------------------------------------------------
package core_rv32i_env_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import core_imem_agent_pkg::*;
  import core_dmem_slave_agent_pkg::*;
  import core_irq_agent_pkg::*;
  import core_commit_agent_pkg::*;

  `include "core_rv32i_ref_wrapper.svh"
  `include "core_rv32i_scoreboard.svh"
  `include "core_rv32i_coverage.svh"
  `include "core_rv32i_vseq_lib.svh"
  `include "core_rv32i_env.svh"
endpackage
