`timescale 1ns/1ps
`include "uvm_macros.svh"
package dma_axi_pkg;
  import uvm_pkg::*;
  `include "dma_axi_seq_item.sv"
  `include "dma_axi_config.sv"
  `include "dma_axi_driver.sv"
  `include "dma_axi_monitor.sv"
  `include "dma_axi_seq_lib.sv"
  `include "dma_axi_agent.sv"
endpackage
