`timescale 1ns/1ps
`include "uvm_macros.sv"

package coproc_dma_test_pkg;
  import uvm_pkg::*;
  import dma_env_pkg::*;
  import coproc_env_pkg::*;
  import coproc_dma_env_pkg::*;

  `include "coproc_dma_tests.sv"
endpackage
