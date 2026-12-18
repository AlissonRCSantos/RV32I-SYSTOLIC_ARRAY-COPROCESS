`timescale 1ns/1ps
`include "uvm_macros.svh"
package dma_tests_pkg;
  import uvm_pkg::*;
  import dma_cfg_pkg::*;
  import dma_mem_pkg::*;
  import dma_axi_pkg::*;
  import dma_env_pkg::*;
  `include "dma_tests.sv"
endpackage
