`timescale 1ns/1ps
`include "uvm_macros.svh"

package coproc_test_pkg;
  import uvm_pkg::*;
  import dma_emu_agent_pkg::*;
  import coproc_env_pkg::*;

  `include "coproc_tests.svh"
endpackage
