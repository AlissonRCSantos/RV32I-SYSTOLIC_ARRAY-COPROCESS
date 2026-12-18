`timescale 1ns/1ps
`include "uvm_macros.svh"

package ram_dp_agent_pkg;
  import uvm_pkg::*;

  typedef enum {PORT_A_CORE, PORT_B_DMA} ram_port_e;

  `include "ram_dp_seq_item.svh"
  `include "ram_dp_agent_cfg.svh"
  `include "ram_dp_driver.svh"
  `include "ram_dp_monitor.svh"
  `include "ram_dp_agent.svh"
endpackage
