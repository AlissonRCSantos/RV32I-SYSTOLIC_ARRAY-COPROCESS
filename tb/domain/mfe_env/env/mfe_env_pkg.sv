`timescale 1ns/1ps
`include "uvm_macros.svh"

package mfe_env_pkg;
  import uvm_pkg::*;
  import core_dmem_agent_pkg::*;
  import ram_dp_agent_pkg::*;
  import coproc_cfg_slave_pkg::*;
  import dma_cfg_agent_pkg::*;
  import dma_axi_slave_pkg::*;

  `include "mfe_types.svh"
  `include "mfe_cov_item.svh"
  `include "mfe_ref_wrapper.svh"
  `include "mfe_probe.svh"
  `include "mfe_scoreboard.svh"
  `include "mfe_coverage.svh"
  `include "mfe_vseq_lib.svh"
  `include "mfe_env.svh"
endpackage
