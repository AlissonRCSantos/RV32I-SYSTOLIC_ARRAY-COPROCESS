`timescale 1ns/1ps
`include "uvm_macros.svh"

package mfe_test_pkg;
  import uvm_pkg::*;
  import core_dmem_agent_pkg::*;
  import ram_dp_agent_pkg::*;
  import coproc_cfg_slave_pkg::*;
  import dma_cfg_agent_pkg::*;
  import dma_axi_slave_pkg::*;
  import mfe_env_pkg::*;

  `include "mfe_tests.svh"
endpackage
