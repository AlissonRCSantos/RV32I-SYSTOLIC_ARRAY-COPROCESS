`timescale 1ns/1ps
`include "uvm_macros.svh"
package dma_cfg_pkg;
  import uvm_pkg::*;
  `include "dma_cfg_seq_item.sv"
  `include "dma_cfg_config.sv"
  `include "dma_cfg_driver.sv"
  `include "dma_cfg_monitor.sv"
  `include "dma_cfg_seq_lib.sv"
  `include "dma_cfg_agent.sv"
endpackage
