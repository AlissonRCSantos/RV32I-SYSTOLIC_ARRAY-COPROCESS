// -----------------------------------------------------------------------------
// core_rv32i_scoreboard - verificacao lockstep do estagio WB contra o ISS
// Python/DPI-C (+ cruzamento de Stores com core_dmem_slave_agent e CSRs/IRQ).
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_commit)
`uvm_analysis_imp_decl(_dmem)
`uvm_analysis_imp_decl(_irq)

class core_rv32i_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(core_rv32i_scoreboard)

  uvm_analysis_imp_commit #(core_commit_seq_item,   core_rv32i_scoreboard) commit_imp;
  uvm_analysis_imp_dmem   #(core_dmem_slave_item,   core_rv32i_scoreboard) dmem_imp;
  uvm_analysis_imp_irq    #(core_irq_seq_item,      core_rv32i_scoreboard) irq_imp;

  uvm_analysis_port #(core_commit_seq_item) ap_cov;

  core_rv32i_ref_wrapper ref_model;
  core_dmem_slave_item   dmem_st_q[$];

  int unsigned cnt_commits = 0;
  int unsigned cnt_traps   = 0;
  int unsigned cnt_stores  = 0;
  int unsigned cnt_errors  = 0;

  function new(string name = "core_rv32i_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    commit_imp = new("commit_imp", this);
    dmem_imp   = new("dmem_imp",   this);
    irq_imp    = new("irq_imp",    this);
    ap_cov     = new("ap_cov",     this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ref_model = new();
    ref_model.reset();
  endfunction

  function void sb_err(string id, string msg);
    cnt_errors++;
    `uvm_error(id, msg)
  endfunction

  function void write_dmem(core_dmem_slave_item it);
    if (it.we) dmem_st_q.push_back(it);
  endfunction

  function void write_irq(core_irq_seq_item it);
    // Evento de IRQ observado; validacao de entrada/retorno ocorre via trap_taken e CSRs
  endfunction

  function void write_commit(core_commit_seq_item it);
    int unsigned exp_pc, next_pc, exp_rd_we, exp_rd, exp_rd_wdata;
    int unsigned exp_mem_we, exp_mem_addr, exp_mem_be, exp_mem_wdata;
    int unsigned exp_csr_we, exp_csr_addr, exp_csr_wdata;
    int unsigned exp_mcause, exp_mepc;

    if (it.trap_taken) begin
      cnt_traps++;
      ref_model.take_irq(it.trap_epc, next_pc, exp_mcause, exp_mepc);
      if (it.trap_cause !== exp_mcause) begin
        sb_err("CORE_SB_TRAP", $sformatf(
          "mcause divergente no trap: esperado=0x%08h obtido=0x%08h",
          exp_mcause, it.trap_cause));
      end
      if (it.trap_epc !== exp_mepc) begin
        sb_err("CORE_SB_TRAP", $sformatf(
          "mepc divergente no trap: esperado=0x%08h obtido=0x%08h",
          exp_mepc, it.trap_epc));
      end
      ap_cov.write(it);
      return;
    end

    if (!it.valid) return;

    cnt_commits++;
    ref_model.step(
      it.instr, it.mem_rdata, {31'b0, it.irq_sampled},
      exp_pc, next_pc, exp_rd_we, exp_rd, exp_rd_wdata,
      exp_mem_we, exp_mem_addr, exp_mem_be, exp_mem_wdata,
      exp_csr_we, exp_csr_addr, exp_csr_wdata
    );

    if (it.pc !== exp_pc) begin
      sb_err("CORE_SB_PC", $sformatf(
        "commit#%0d PC divergente (instr=0x%08h): esperado=0x%08h obtido=0x%08h",
        cnt_commits, it.instr, exp_pc, it.pc));
    end

    // Regfile writeback (x0 deve permanecer 0)
    if (it.rd_we && it.rd_addr != 5'd0) begin
      if (!exp_rd_we || it.rd_addr !== exp_rd[4:0]) begin
        sb_err("CORE_SB_RD", $sformatf(
          "commit#%0d rd inesperado pc=0x%08h instr=0x%08h: obs_rd=x%0d exp_we=%0b exp_rd=x%0d",
          cnt_commits, it.pc, it.instr, it.rd_addr, exp_rd_we, exp_rd));
      end else if (it.rd_wdata !== exp_rd_wdata) begin
        sb_err("CORE_SB_DATA", $sformatf(
          "commit#%0d divergencia em x%0d (pc=0x%08h instr=0x%08h): esperado=0x%08h obtido=0x%08h",
          cnt_commits, it.rd_addr, it.pc, it.instr, exp_rd_wdata, it.rd_wdata));
      end
    end else if (exp_rd_we && exp_rd != 0 && !it.rd_we) begin
      sb_err("CORE_SB_RD", $sformatf(
        "commit#%0d faltou reg_we para x%0d (pc=0x%08h instr=0x%08h)",
        cnt_commits, exp_rd, it.pc, it.instr));
    end

    // Conferencia de Stores contra transacoes reais do dmem_slave_monitor
    if (exp_mem_we) begin
      cnt_stores++;
      if (!it.mem_we) begin
        sb_err("CORE_SB_ST", $sformatf("commit#%0d Store nao acionou mem_we em pc=0x%08h", cnt_commits, it.pc));
      end else if (dmem_st_q.size() == 0) begin
        sb_err("CORE_SB_ST", $sformatf("commit#%0d Store sem transacao correspondente em ap_dmem", cnt_commits));
      end else begin
        core_dmem_slave_item st = dmem_st_q.pop_front();
        if (st.addr !== exp_mem_addr || st.be !== exp_mem_be[3:0] || st.wdata !== exp_mem_wdata) begin
          sb_err("CORE_SB_ST", $sformatf(
            "commit#%0d Store divergente pc=0x%08h: exp(addr=0x%08h be=%04b wd=0x%08h) obs(addr=0x%08h be=%04b wd=0x%08h)",
            cnt_commits, it.pc, exp_mem_addr, exp_mem_be[3:0], exp_mem_wdata, st.addr, st.be, st.wdata));
        end
      end
    end

    // Conferencia de escritas em CSRs
    if (it.csr_we !== exp_csr_we[0]) begin
      sb_err("CORE_SB_CSR", $sformatf(
        "commit#%0d csr_we divergente pc=0x%08h instr=0x%08h: exp=%0b obs=%0b",
        cnt_commits, it.pc, it.instr, exp_csr_we[0], it.csr_we));
    end else if (exp_csr_we && (it.csr_addr !== exp_csr_addr[11:0] || it.csr_wdata !== exp_csr_wdata)) begin
      sb_err("CORE_SB_CSR", $sformatf(
        "commit#%0d CSR 0x%03h divergente pc=0x%08h: exp=0x%08h obs=0x%08h",
        cnt_commits, exp_csr_addr[11:0], it.pc, exp_csr_wdata, it.csr_wdata));
    end

    ap_cov.write(it);
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (cnt_commits == 0)
      sb_err("CORE_SB_EMPTY", "Nenhuma instrucao aposentada em WB foi observada");
    if (dmem_st_q.size() != 0)
      sb_err("CORE_SB_PEND", $sformatf("Restaram %0d escritas Store em ap_dmem sem commit correspondente", dmem_st_q.size()));
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("CORE_SB_SUMMARY", $sformatf(
      "Resumo CORE Scoreboard: commits=%0d stores=%0d traps=%0d erros=%0d",
      cnt_commits, cnt_stores, cnt_traps, cnt_errors), UVM_LOW)
  endfunction
endclass
