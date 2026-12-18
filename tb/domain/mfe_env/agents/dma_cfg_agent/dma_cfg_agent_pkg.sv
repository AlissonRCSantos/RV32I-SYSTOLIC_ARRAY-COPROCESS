`timescale 1ns/1ps
`include "uvm_macros.svh"

package dma_cfg_agent_pkg;
  import uvm_pkg::*;

  `include "dma_cfg_seq_item.svh"
  `include "dma_cfg_agent_cfg.svh"
  `include "dma_cfg_driver.svh"
  `include "dma_cfg_monitor.svh"
  `include "dma_cfg_agent.svh"
  `include "dma_cfg_seq_lib.svh"
endpackage
