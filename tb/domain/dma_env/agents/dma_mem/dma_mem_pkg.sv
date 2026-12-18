`timescale 1ns/1ps
`include "uvm_macros.svh"
package dma_mem_pkg;
  import uvm_pkg::*;
  `include "dma_mem_seq_item.sv"
  `include "dma_ram_model.sv"
  `include "dma_mem_config.sv"
  `include "dma_mem_driver.sv"
  `include "dma_mem_monitor.sv"
  `include "dma_mem_agent.sv"
endpackage
