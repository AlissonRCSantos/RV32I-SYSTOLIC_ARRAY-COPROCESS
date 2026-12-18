// -----------------------------------------------------------------------------
// core_rv32i_env - ambiente UVM completo para verificacao isolada do core_rv32i.
// -----------------------------------------------------------------------------
class core_rv32i_env extends uvm_env;
  `uvm_component_utils(core_rv32i_env)

  core_imem_agent        imem_agt;
  core_dmem_slave_agent  dmem_agt;
  core_irq_agent         irq_agt;
  core_commit_agent      commit_agt;

  core_rv32i_scoreboard  sb;
  core_rv32i_coverage    cov;
  core_rv32i_vsqr        vsqr;

  real                   clk_ns = 10.0;

  function new(string name = "core_rv32i_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));

    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "imem_agt", "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "imem_agt", "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "dmem_agt", "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "dmem_agt", "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "irq_agt",  "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "irq_agt",  "is_active", UVM_ACTIVE);

    imem_agt   = core_imem_agent      ::type_id::create("imem_agt",   this);
    dmem_agt   = core_dmem_slave_agent::type_id::create("dmem_agt",   this);
    irq_agt    = core_irq_agent       ::type_id::create("irq_agt",    this);
    commit_agt = core_commit_agent    ::type_id::create("commit_agt", this);

    sb   = core_rv32i_scoreboard::type_id::create("sb",   this);
    cov  = core_rv32i_coverage  ::type_id::create("cov",  this);
    vsqr = core_rv32i_vsqr      ::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    commit_agt.ap.connect(sb.commit_imp);
    dmem_agt.ap.connect(sb.dmem_imp);
    irq_agt.ap.connect(sb.irq_imp);
    sb.ap_cov.connect(cov.analysis_export);

    vsqr.imem_sqr = imem_agt.sqr;
    vsqr.irq_sqr  = irq_agt.sqr;
    vsqr.dmem_cfg = dmem_agt.cfg;
  endfunction
endclass
