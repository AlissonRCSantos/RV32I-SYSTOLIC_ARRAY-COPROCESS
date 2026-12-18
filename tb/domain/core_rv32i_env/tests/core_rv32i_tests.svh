// -----------------------------------------------------------------------------
// core_rv32i_tests.svh - classe base e os 7 testes UVM da especificacao:
//   1. core_rv32i_sanity_test
//   2. core_rv32i_isa_directed_test
//   3. core_rv32i_branch_jump_test
//   4. core_rv32i_hazard_fwd_test
//   5. core_rv32i_zicsr_test
//   6. core_rv32i_irq_test
//   7. core_rv32i_random_test
// Veredito explicito no log: TEST PASS / TEST FAIL (UVM_ERROR=.. UVM_FATAL=..)
// -----------------------------------------------------------------------------
class core_rv32i_base_test extends uvm_test;
  `uvm_component_utils(core_rv32i_base_test)

  core_rv32i_env       env;
  int unsigned         stall_pct  = 0;
  int unsigned         num_instrs = 120;

  function new(string name = "core_rv32i_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    core_imem_cfg          icfg;
    core_dmem_slave_cfg    dcfg;
    core_irq_cfg           qcfg;
    core_commit_cfg        ccfg;
    virtual core_imem_if       ivif;
    virtual core_dmem_slave_if dvif;
    virtual core_irq_if        qvif;
    virtual core_commit_if     cvif;

    super.build_phase(phase);

    void'($value$plusargs("STALL_PCT=%d", stall_pct));
    void'($value$plusargs("NUM_INSTRS=%d", num_instrs));

    if (!uvm_config_db#(virtual core_imem_if)::get(this, "", "imem_vif", ivif))
      `uvm_fatal("CORE_TEST_VIF", "imem_vif nao encontrado no config_db")
    if (!uvm_config_db#(virtual core_dmem_slave_if)::get(this, "", "dmem_vif", dvif))
      `uvm_fatal("CORE_TEST_VIF", "dmem_vif nao encontrado no config_db")
    if (!uvm_config_db#(virtual core_irq_if)::get(this, "", "irq_vif", qvif))
      `uvm_fatal("CORE_TEST_VIF", "irq_vif nao encontrado no config_db")
    if (!uvm_config_db#(virtual core_commit_if)::get(this, "", "commit_vif", cvif))
      `uvm_fatal("CORE_TEST_VIF", "commit_vif nao encontrado no config_db")

    icfg = core_imem_cfg::type_id::create("icfg");
    icfg.vif = ivif;

    dcfg = core_dmem_slave_cfg::type_id::create("dcfg");
    dcfg.vif       = dvif;
    dcfg.stall_pct = stall_pct;

    qcfg = core_irq_cfg::type_id::create("qcfg");
    qcfg.vif = qvif;

    ccfg = core_commit_cfg::type_id::create("ccfg");
    ccfg.vif = cvif;

    uvm_config_db#(core_imem_cfg      )::set(this, "env.imem_agt",   "cfg", icfg);
    uvm_config_db#(core_dmem_slave_cfg)::set(this, "env.dmem_agt",   "cfg", dcfg);
    uvm_config_db#(core_irq_cfg       )::set(this, "env.irq_agt",    "cfg", qcfg);
    uvm_config_db#(core_commit_cfg    )::set(this, "env.commit_agt", "cfg", ccfg);

    uvm_top.set_timeout(20_000_000ns, 0);
    env = core_rv32i_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "cenario core_rv32i_env");
    // Aguarda liberacao inicial do reset pelo TB
    @(posedge env.commit_agt.cfg.vif.rst_n_i);
    run_scenario();
    #(env.clk_ns * 20);
    phase.drop_objection(this, "cenario concluido");
  endtask

  virtual task run_scenario();
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int ne = rs.get_severity_count(UVM_ERROR);
    int nf = rs.get_severity_count(UVM_FATAL);
    super.report_phase(phase);
    if (ne == 0 && nf == 0)
      `uvm_info("TEST_RESULT", $sformatf("TEST PASS [%s] (UVM_ERROR=0 UVM_FATAL=0)", get_type_name()), UVM_NONE)
    else
      `uvm_info("TEST_RESULT", $sformatf("TEST FAIL [%s] (UVM_ERROR=%0d UVM_FATAL=%0d)", get_type_name(), ne, nf), UVM_NONE)
  endfunction
endclass

// 1. Sanidade (lockstep basico com ISS)
class core_rv32i_sanity_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_sanity_test)
  function new(string name = "core_rv32i_sanity_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    core_imem_sanity_seq seq = core_imem_sanity_seq::type_id::create("seq");
    seq.start(env.imem_agt.sqr);
  endtask
endclass

// 2. Cobertura ISA completa dirigida + alinhamento memoria + cantos aritmeticos
class core_rv32i_isa_directed_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_isa_directed_test)
  function new(string name = "core_rv32i_isa_directed_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    core_imem_isa_directed_seq seq = core_imem_isa_directed_seq::type_id::create("seq");
    seq.start(env.imem_agt.sqr);
  endtask
endclass

// 3. Desvios condicionais e incondicionais (flushes no pipeline)
class core_rv32i_branch_jump_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_branch_jump_test)
  function new(string name = "core_rv32i_branch_jump_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    core_imem_branch_jump_seq seq = core_imem_branch_jump_seq::type_id::create("seq");
    seq.start(env.imem_agt.sqr);
  endtask
endclass

// 4. Hazards intensivos (forwarding EX->EX, MEM->EX, load-use + dmem stalls)
class core_rv32i_hazard_fwd_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_hazard_fwd_test)
  function new(string name = "core_rv32i_hazard_fwd_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  function void build_phase(uvm_phase phase);
    stall_pct = 35;
    super.build_phase(phase);
  endfunction
  task run_scenario();
    core_imem_hazard_fwd_seq seq = core_imem_hazard_fwd_seq::type_id::create("seq");
    seq.start(env.imem_agt.sqr);
  endtask
endclass

// 5. Zicsr dirigido (CSRRW/CSRRS/CSRRWI/CSRRSI, x0/uimm=0, mip RO)
class core_rv32i_zicsr_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_zicsr_test)
  function new(string name = "core_rv32i_zicsr_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    core_imem_zicsr_seq seq = core_imem_zicsr_seq::type_id::create("seq");
    seq.start(env.imem_agt.sqr);
  endtask
endclass

// 6. Interrupcao externa (janelas mascarada e habilitada, mcause, mepc, ISR, MRET)
class core_rv32i_irq_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_irq_test)
  function new(string name = "core_rv32i_irq_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  function void build_phase(uvm_phase phase);
    stall_pct = 20;
    super.build_phase(phase);
  endfunction
  task run_scenario();
    core_rv32i_irq_vseq vseq = core_rv32i_irq_vseq::type_id::create("vseq");
    vseq.start(env.vsqr);
  endtask
endclass

// 7. Teste aleatorio com restricoes (hazards + DMEM stalls + IRQs + SEED)
class core_rv32i_random_test extends core_rv32i_base_test;
  `uvm_component_utils(core_rv32i_random_test)
  function new(string name = "core_rv32i_random_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  function void build_phase(uvm_phase phase);
    stall_pct = 30;
    super.build_phase(phase);
  endfunction
  task run_scenario();
    core_rv32i_random_vseq vseq = core_rv32i_random_vseq::type_id::create("vseq");
    vseq.num_instrs = num_instrs;
    vseq.start(env.vsqr);
  endtask
endclass
