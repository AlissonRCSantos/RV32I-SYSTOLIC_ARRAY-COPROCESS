`timescale 1ns/1ps
`include "uvm_macros.svh"

package coproc_cfg_slave_pkg;
  import uvm_pkg::*;

  `include "coproc_cfg_seq_item.svh"
  `include "coproc_cfg_slave_cfg.svh"
  `include "coproc_cfg_slave_driver.svh"
  `include "coproc_cfg_monitor.svh"
  `include "coproc_cfg_slave_agent.svh"
endpackage
