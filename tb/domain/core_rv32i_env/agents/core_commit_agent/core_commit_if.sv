// -----------------------------------------------------------------------------
// core_commit_if - interface passiva acoplada via bind ao core_rv32i (estagio WB).
// Mantem pipeline sombra sincronizada com en/clr reais do DUT para capturar PC,
// instrucao, dado bruto DMEM, escritas CSR, traps, load-use e stalls de memoria
// sem modificar nenhum arquivo RTL.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface core_commit_if (
  input logic        clk_i,
  input logic        rst_n_i,
  input logic [31:0] id_pc_i,
  input logic [31:0] id_instr_i,
  input logic        id_valid_i,
  input logic [31:0] ex_pc_i,
  input logic        ex_valid_i,
  input logic        idex_stall_i,
  input logic        idex_flush_i,
  input logic        exmem_stall_i,
  input logic        exmem_flush_i,
  input logic        memwb_stall_i,
  input logic        load_use_i,
  input logic        mem_mem_we_i,
  input logic        mem_mem_re_i,
  input logic        dmem_req_i,
  input logic [3:0]  dmem_be_i,
  input logic [31:0] dmem_addr_i,
  input logic [31:0] dmem_wdata_i,
  input logic [31:0] dmem_rdata_i,
  input logic        wb_reg_we_i,
  input logic [4:0]  wb_rd_i,
  input logic [31:0] wb_data_i,
  input logic        csr_we_i,
  input logic [11:0] ex_csr_addr_i,
  input logic        trap_take_i,
  input logic [31:0] trap_epc_i,
  input logic        mret_fire_i,
  input logic        irq_i,
  input logic [31:0] csr_mtvec_i,
  input logic [31:0] csr_mepc_i,
  input logic [31:0] csr_mcause_i,
  input logic [31:0] csr_mstatus_i,
  input logic [31:0] csr_mie_i
);
  // Sinais observados de pipeline sombra (EX -> MEM -> WB)
  logic [31:0] ex_sh_instr;

  logic        mem_sh_valid;
  logic [31:0] mem_sh_pc;
  logic [31:0] mem_sh_instr;
  logic        mem_sh_csr_we;
  logic [11:0] mem_sh_csr_addr;
  logic        mem_sh_mret;
  logic        mem_sh_irq;
  logic        mem_sh_ld_use;
  int unsigned mem_stall_cnt;

  logic        wb_sh_valid;
  logic [31:0] wb_sh_pc;
  logic [31:0] wb_sh_instr;
  logic        wb_sh_is_mem;
  logic        wb_sh_mem_we;
  logic [31:0] wb_sh_mem_addr;
  logic [3:0]  wb_sh_mem_be;
  logic [31:0] wb_sh_mem_wdata;
  logic [31:0] wb_sh_mem_rdata;
  logic        wb_sh_csr_we;
  logic [11:0] wb_sh_csr_addr;
  logic [31:0] wb_sh_csr_wdata;
  logic        wb_sh_mret;
  logic        wb_sh_irq;
  logic        wb_sh_ld_use;
  int unsigned wb_sh_mem_stalls;

  // Injecao controlada de erro para demonstracao (+CORE_INJECT_ERR)
  logic [31:0] inj_xor_mask = 32'h0;

  always @(posedge clk_i or negedge rst_n_i) begin
    if (!rst_n_i) begin
      ex_sh_instr <= 32'h0000_0013;
    end else if (idex_flush_i) begin
      ex_sh_instr <= 32'h0000_0013;
    end else if (!idex_stall_i) begin
      ex_sh_instr <= id_instr_i;
    end
  end

  always @(posedge clk_i or negedge rst_n_i) begin
    if (!rst_n_i) begin
      mem_sh_valid    <= 1'b0;
      mem_sh_pc       <= 32'h0;
      mem_sh_instr    <= 32'h0000_0013;
      mem_sh_csr_we   <= 1'b0;
      mem_sh_csr_addr <= 12'h0;
      mem_sh_mret     <= 1'b0;
      mem_sh_irq      <= 1'b0;
      mem_sh_ld_use   <= 1'b0;
      mem_stall_cnt   <= 0;
    end else if (exmem_flush_i) begin
      mem_sh_valid    <= 1'b0;
      mem_sh_csr_we   <= 1'b0;
      mem_sh_mret     <= 1'b0;
      mem_stall_cnt   <= 0;
    end else if (!exmem_stall_i) begin
      mem_sh_valid    <= ex_valid_i;
      mem_sh_pc       <= ex_pc_i;
      mem_sh_instr    <= ex_sh_instr;
      mem_sh_csr_we   <= csr_we_i;
      mem_sh_csr_addr <= ex_csr_addr_i;
      mem_sh_mret     <= mret_fire_i;
      mem_sh_irq      <= irq_i;
      mem_sh_ld_use   <= load_use_i;
      mem_stall_cnt   <= 0;
    end else if (dmem_req_i) begin
      mem_stall_cnt   <= mem_stall_cnt + 1;
    end
  end

  always @(posedge clk_i or negedge rst_n_i) begin
    if (!rst_n_i) begin
      wb_sh_valid      <= 1'b0;
      wb_sh_pc         <= 32'h0;
      wb_sh_instr      <= 32'h0000_0013;
      wb_sh_is_mem     <= 1'b0;
      wb_sh_mem_we     <= 1'b0;
      wb_sh_mem_addr   <= 32'h0;
      wb_sh_mem_be     <= 4'h0;
      wb_sh_mem_wdata  <= 32'h0;
      wb_sh_mem_rdata  <= 32'h0;
      wb_sh_csr_we     <= 1'b0;
      wb_sh_csr_addr   <= 12'h0;
      wb_sh_csr_wdata  <= 32'h0;
      wb_sh_mret       <= 1'b0;
      wb_sh_irq        <= 1'b0;
      wb_sh_ld_use     <= 1'b0;
      wb_sh_mem_stalls <= 0;
    end else if (!memwb_stall_i) begin
      wb_sh_valid      <= mem_sh_valid;
      wb_sh_pc         <= mem_sh_pc;
      wb_sh_instr      <= mem_sh_instr;
      wb_sh_is_mem     <= mem_mem_we_i | mem_mem_re_i;
      wb_sh_mem_we     <= mem_mem_we_i;
      wb_sh_mem_addr   <= dmem_addr_i;
      wb_sh_mem_be     <= dmem_be_i;
      wb_sh_mem_wdata  <= dmem_wdata_i;
      wb_sh_mem_rdata  <= dmem_rdata_i;
      wb_sh_csr_we     <= mem_sh_csr_we;
      wb_sh_csr_addr   <= mem_sh_csr_addr;
      wb_sh_csr_wdata  <= (mem_sh_csr_addr == 12'h300) ? csr_mstatus_i :
                          (mem_sh_csr_addr == 12'h304) ? csr_mie_i     :
                          (mem_sh_csr_addr == 12'h305) ? csr_mtvec_i   :
                          (mem_sh_csr_addr == 12'h341) ? csr_mepc_i    :
                          (mem_sh_csr_addr == 12'h342) ? csr_mcause_i  : 32'h0;
      wb_sh_mret       <= mem_sh_mret;
      wb_sh_irq        <= mem_sh_irq;
      wb_sh_ld_use     <= mem_sh_ld_use;
      wb_sh_mem_stalls <= mem_stall_cnt;
    end
  end
endinterface
