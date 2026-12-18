// -----------------------------------------------------------------------------
// core_rv32i_test_pkg - pacote de testes do core_rv32i_env.
// -----------------------------------------------------------------------------
package core_rv32i_test_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  import core_imem_agent_pkg::*;
  import core_dmem_slave_agent_pkg::*;
  import core_irq_agent_pkg::*;
  import core_commit_agent_pkg::*;
  import core_rv32i_env_pkg::*;

  `include "core_rv32i_tests.svh"
endpackage
