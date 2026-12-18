// -----------------------------------------------------------------------------
// soc_top_uvm_tb - top-level nao sintetizavel do ambiente UVM soc_top_env.
//   * Parametrizavel por ARRAY_SIZE (2, 4, 8), ROUND_MODE e SHIFT_BITS.
//   * Instancia o DUT completo (soc_top) sem alterar ou forcar registradores.
//   * Conecta soc_mem_if (backdoor de memorias/reset) e soc_bus_if (monitor passivo).
//   * Suporta +SOC_INJECT_ERR para demonstrar deteccao de falha pelo scoreboard.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`include "uvm_macros.svh"

module soc_top_uvm_tb;
  import uvm_pkg::*;
  import soc_test_pkg::*;

  parameter integer ARRAY_SIZE    = 4;
  parameter integer ROUND_MODE    = 0;
  parameter integer SHIFT_BITS    = 0;
  parameter integer DATA_WIDTH    = 32;
  parameter integer ADDR_WIDTH    = 32;
  parameter integer IMEM_WORDS    = 4096;
  parameter integer DMEM_WORDS    = 16384;
  parameter real    CLK_PERIOD_NS = 10.0;

  logic clk_i = 1'b0;
  always #(CLK_PERIOD_NS / 2.0) clk_i = ~clk_i;

  soc_mem_if mem_vif (.clk_i(clk_i));
  soc_bus_if bus_vif (.clk_i(clk_i), .rst_n_i(mem_vif.rst_n_i));

  // DUT: SoC completo (core_rv32i + imem + memory_front_end + dual_port_ram + systolic_coprocessor)
  soc_top #(
    .ARRAY_SIZE (ARRAY_SIZE),
    .ROUND_MODE (ROUND_MODE),
    .SHIFT_BITS (SHIFT_BITS),
    .DATA_WIDTH (DATA_WIDTH),
    .ADDR_WIDTH (ADDR_WIDTH),
    .IMEM_WORDS (IMEM_WORDS),
    .DMEM_WORDS (DMEM_WORDS)
  ) u_dut (
    .clk_i   (clk_i),
    .rst_n_i (mem_vif.rst_n_i)
  );

  // Sinais observados passivamente pelas interfaces
  assign mem_vif.irq_obs          = u_dut.irq_w;
  assign mem_vif.coproc_start_obs = u_dut.u_coproc.start_pulse_w;
  assign mem_vif.addr_err_obs     = u_dut.addr_err_w;

  assign bus_vif.core_dmem_req    = u_dut.core_dmem_req_w;
  assign bus_vif.core_dmem_we     = u_dut.core_dmem_we_w;
  assign bus_vif.core_dmem_be     = u_dut.core_dmem_be_w;
  assign bus_vif.core_dmem_addr   = u_dut.core_dmem_addr_w;
  assign bus_vif.core_dmem_wdata  = u_dut.core_dmem_wdata_w;
  assign bus_vif.core_dmem_ready  = u_dut.core_dmem_ready_w;
  assign bus_vif.addr_err         = u_dut.addr_err_w;
  assign bus_vif.ram_a_en         = u_dut.ram_porta_en_w;
  assign bus_vif.ram_a_we         = u_dut.ram_porta_we_w;
  assign bus_vif.ram_a_addr       = u_dut.ram_porta_addr_w;
  assign bus_vif.ram_b_en         = u_dut.ram_portb_en_w;
  assign bus_vif.ram_b_we         = u_dut.ram_portb_we_w;
  assign bus_vif.ram_b_addr       = u_dut.ram_portb_addr_w;
  assign bus_vif.irq              = u_dut.irq_w;
  assign bus_vif.coproc_start     = u_dut.u_coproc.start_pulse_w;

  // Injetor de falha controlado por plusarg (+SOC_INJECT_ERR) para demonstracao
  bit        inject_err_en = 1'b0;
  bit        err_injected  = 1'b0;
  bit [31:0] inj_addr_c;
  initial inject_err_en = $test$plusargs("SOC_INJECT_ERR");

  always @(posedge clk_i) begin
    if (!mem_vif.rst_n_i) begin
      err_injected <= 1'b0;
    end else if (inject_err_en && !err_injected &&
                 u_dut.core_dmem_req_w && u_dut.core_dmem_we_w && u_dut.core_dmem_ready_w &&
                 u_dut.core_dmem_addr_w == 32'h0000_0108 &&
                 u_dut.core_dmem_wdata_w == 32'h0000_600D) begin
      // Corrompe C[0][0] na DMEM exatamente ao termino da operacao
      inj_addr_c = u_dut.u_dmem.mem[32'h008C >> 2];
      u_dut.u_dmem.mem[inj_addr_c[15:2]] ^= 32'h0000_0001;
      err_injected <= 1'b1;
    end
  end

  initial begin
    uvm_config_db#(int )::set(null, "*", "ARRAY_SIZE",    ARRAY_SIZE);
    uvm_config_db#(int )::set(null, "*", "ROUND_MODE",    ROUND_MODE);
    uvm_config_db#(int )::set(null, "*", "SHIFT_BITS",    SHIFT_BITS);
    uvm_config_db#(real)::set(null, "*", "clk_period_ns", CLK_PERIOD_NS);

    uvm_config_db#(virtual soc_mem_if)::set(null, "uvm_test_top", "mem_vif", mem_vif);
    uvm_config_db#(virtual soc_bus_if)::set(null, "uvm_test_top", "bus_vif", bus_vif);

    run_test();
  end
endmodule
