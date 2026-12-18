`timescale 1ns/1ps
`include "uvm_macros.svh"
package dma_env_pkg;
  import uvm_pkg::*;
  import dma_cfg_pkg::*;
  import dma_mem_pkg::*;
  import dma_axi_pkg::*;
  `include "dma_scoreboard.sv"
  `include "dma_coverage.sv"
  `include "dma_env.sv"
endpackage
