`timescale 1ns/1ps
`include "uvm_macros.svh"

package dma_axi_slave_pkg;
  import uvm_pkg::*;

  `include "dma_axi_seq_item.svh"
  `include "dma_axi_slave_cfg.svh"
  `include "dma_axi_slave_driver.svh"
  `include "dma_axi_monitor.svh"
  `include "dma_axi_slave_agent.svh"
endpackage
