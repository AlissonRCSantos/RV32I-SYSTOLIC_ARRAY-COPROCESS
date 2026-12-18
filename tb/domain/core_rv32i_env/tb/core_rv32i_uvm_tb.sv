// -----------------------------------------------------------------------------
// core_rv32i_uvm_tb - top-level nao sintetizavel do ambiente core_rv32i_env.
//   * Gera clk_i e rst_n_i
//   * Instancia core_rv32i (IMEM_SYNC = 0) e interfaces virtuais de fronteira
//   * Acopla core_commit_if via bind (`ifndef SYNTHESIS) sem alterar o RTL
//   * Suporta +CORE_INJECT_ERR para demonstrar deteccao lockstep (TEST FAIL)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"

`ifndef SYNTHESIS
bind core_rv32i core_commit_if u_commit_if (
  .clk_i         (clk_i),
  .rst_n_i       (rst_n_i),
  .id_pc_i       (id_pc),
  .id_instr_i    (id_instr),
  .id_valid_i    (id_valid),
  .ex_pc_i       (ex_pc),
  .ex_valid_i    (ex_valid),
  .idex_stall_i  (idex_stall),
  .idex_flush_i  (idex_flush),
  .exmem_stall_i (exmem_stall),
  .exmem_flush_i (exmem_flush),
  .memwb_stall_i (memwb_stall),
  .load_use_i    (load_use),
  .mem_mem_we_i  (mem_mem_we),
  .mem_mem_re_i  (mem_mem_re),
  .dmem_req_i    (dmem_req_o),
  .dmem_be_i     (dmem_be_o),
  .dmem_addr_i   (dmem_addr_o),
  .dmem_wdata_i  (dmem_wdata_o),
  .dmem_rdata_i  (dmem_rdata_i),
  .wb_reg_we_i   (wb_reg_we),
  .wb_rd_i       (wb_rd),
  .wb_data_i     (wb_data),
  .csr_we_i      (csr_we),
  .ex_csr_addr_i (ex_csr_addr),
  .trap_take_i   (trap_take),
  .trap_epc_i    (trap_epc),
  .mret_fire_i   (mret_fire),
  .irq_i         (irq_i),
  .csr_mtvec_i   (csr_mtvec),
  .csr_mepc_i    (csr_mepc),
  .csr_mcause_i  (u_csr.mcause),
  .csr_mstatus_i (u_csr.mstatus_r),
  .csr_mie_i     (u_csr.mie_r)
);
`endif

module core_rv32i_uvm_tb;
  import uvm_pkg::*;
  import core_rv32i_test_pkg::*;

  parameter real CLK_PERIOD_NS = 10.0;

  logic clk_i   = 1'b0;
  logic rst_n_i = 1'b0;

  always #(CLK_PERIOD_NS / 2.0) clk_i = ~clk_i;

  initial begin
    rst_n_i = 1'b0;
    repeat (4) @(posedge clk_i);
    #1ps;
    rst_n_i = 1'b1;
  end

  core_imem_if       imem_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));
  core_dmem_slave_if dmem_vif (.clk_i(clk_i), .rst_n_i(rst_n_i));
  core_irq_if        irq_vif  (.clk_i(clk_i), .rst_n_i(rst_n_i));

  core_rv32i #(
    .IMEM_SYNC (0)
  ) u_dut (
    .clk_i        (clk_i),
    .rst_n_i      (rst_n_i),
    .imem_en_o    (imem_vif.imem_en),
    .imem_addr_o  (imem_vif.imem_addr),
    .imem_rdata_i (imem_vif.imem_rdata),
    .dmem_req_o   (dmem_vif.req),
    .dmem_we_o    (dmem_vif.we),
    .dmem_be_o    (dmem_vif.be),
    .dmem_addr_o  (dmem_vif.addr),
    .dmem_wdata_o (dmem_vif.wdata),
    .dmem_rdata_i (dmem_vif.rdata),
    .dmem_ready_i (dmem_vif.ready),
    .irq_i        (irq_vif.irq)
  );

  // Injetor controlado (+CORE_INJECT_ERR) para demonstrar erro lockstep no scoreboard
  bit inj_en = 1'b0;
  initial begin
    inj_en = $test$plusargs("CORE_INJECT_ERR");
    if (inj_en) begin
      u_dut.u_commit_if.inj_xor_mask = 32'h0000_0001;
    end
  end

  initial begin
    uvm_config_db#(real)::set(null, "*", "clk_period_ns", CLK_PERIOD_NS);

    uvm_config_db#(virtual core_imem_if      )::set(null, "uvm_test_top", "imem_vif",   imem_vif);
    uvm_config_db#(virtual core_dmem_slave_if)::set(null, "uvm_test_top", "dmem_vif",   dmem_vif);
    uvm_config_db#(virtual core_irq_if       )::set(null, "uvm_test_top", "irq_vif",    irq_vif);
    uvm_config_db#(virtual core_commit_if    )::set(null, "uvm_test_top", "commit_vif", u_dut.u_commit_if);

    run_test();
  end
endmodule
