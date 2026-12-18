// -----------------------------------------------------------------------------
// core_commit_monitor - monitor passivo que publica instrucoes aposentadas em WB
// e eventos de trap (mcause/mepc reais de u_csr) para scoreboard e cobertura.
// -----------------------------------------------------------------------------
class core_commit_monitor extends uvm_monitor;
  `uvm_component_utils(core_commit_monitor)

  core_commit_cfg                         cfg;
  virtual core_commit_if                  vif;
  uvm_analysis_port #(core_commit_seq_item) ap;

  function new(string name = "core_commit_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_commit_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("COMMIT_MON_CFG", "core_commit_cfg nao encontrado no config_db")
    vif = cfg.vif;
    if (vif == null)
      `uvm_fatal("COMMIT_MON_VIF", "virtual core_commit_if nulo")
  endfunction

  task run_phase(uvm_phase phase);
    bit                  trap_pending_q = 1'b0;
    core_commit_seq_item it;

    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        trap_pending_q = 1'b0;
        continue;
      end

      // 1. Instrucao aposentada em WB (retira antes do trap de EX entrar no ISS)
      if (vif.wb_sh_valid && !vif.memwb_stall_i) begin
        it = core_commit_seq_item::type_id::create("wb_commit");
        it.valid          = 1'b1;
        it.pc             = vif.wb_sh_pc;
        it.instr          = vif.wb_sh_instr;
        it.rd_we          = vif.wb_reg_we_i;
        it.rd_addr        = vif.wb_rd_i;
        it.rd_wdata       = vif.wb_data_i ^ vif.inj_xor_mask;
        it.is_mem         = vif.wb_sh_is_mem;
        it.mem_we         = vif.wb_sh_mem_we;
        it.mem_addr       = vif.wb_sh_mem_addr;
        it.mem_be         = vif.wb_sh_mem_be;
        it.mem_wdata      = vif.wb_sh_mem_wdata;
        it.mem_rdata      = vif.wb_sh_mem_rdata;
        it.mem_stalls     = vif.wb_sh_mem_stalls;
        it.had_load_use   = vif.wb_sh_ld_use;
        it.csr_we         = vif.wb_sh_csr_we;
        it.csr_addr       = vif.wb_sh_csr_addr;
        it.csr_wdata      = vif.wb_sh_csr_wdata;
        it.mret_taken     = vif.wb_sh_mret;
        it.irq_sampled    = vif.wb_sh_irq;
        it.csr_mstatus_ex = vif.csr_mstatus_i;
        it.csr_mie_ex     = vif.csr_mie_i;
        it.trap_taken     = 1'b0;
        ap.write(it);
      end

      // 2. Se houve trap no ciclo anterior, u_csr ja atualizou mcause e mepc
      if (trap_pending_q) begin
        it = core_commit_seq_item::type_id::create("trap_ev");
        it.valid      = 1'b0;
        it.trap_taken = 1'b1;
        it.trap_cause = vif.csr_mcause_i;
        it.trap_epc   = vif.csr_mepc_i;
        ap.write(it);
        trap_pending_q = 1'b0;
      end

      if (vif.trap_take_i) begin
        trap_pending_q = 1'b1;
      end
    end
  endtask
endclass
