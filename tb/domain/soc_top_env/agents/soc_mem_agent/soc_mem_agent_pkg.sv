// -----------------------------------------------------------------------------
// soc_mem_agent_pkg - pacote do agente principal do soc_top_env.
// -----------------------------------------------------------------------------
package soc_mem_agent_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam bit [31:0] SOC_RAM_SAFE_MIN     = 32'h0000_0200;
  localparam bit [31:0] SOC_RAM_SAFE_MAX     = 32'h0000_FF00;
  localparam bit [31:0] SOC_ADDR_PARAM_MAGIC = 32'h0000_0080;
  localparam bit [31:0] SOC_ADDR_PARAM_A     = 32'h0000_0084;
  localparam bit [31:0] SOC_ADDR_PARAM_B     = 32'h0000_0088;
  localparam bit [31:0] SOC_ADDR_PARAM_C     = 32'h0000_008C;
  localparam bit [31:0] SOC_ADDR_PARAM_IRQ   = 32'h0000_0090;
  localparam bit [31:0] SOC_ADDR_FLAG_MODE   = 32'h0000_0100;
  localparam bit [31:0] SOC_ADDR_OBS_STATUS  = 32'h0000_0104;
  localparam bit [31:0] SOC_ADDR_FLAG_END    = 32'h0000_0108;
  localparam bit [31:0] SOC_ADDR_OBS_DIM     = 32'h0000_010C;
  localparam bit [31:0] SOC_PARAM_MAGIC_VAL  = 32'hCAFE_2026;
  localparam bit [31:0] SOC_SENTINEL_VAL     = 32'hDEAD_BEEF;

  `include "soc_op_item.svh"
  `include "soc_mem_cfg.svh"
  `include "soc_mem_seq_lib.svh"
  `include "soc_mem_driver.svh"
  `include "soc_mem_monitor.svh"
  `include "soc_mem_agent.svh"
endpackage
