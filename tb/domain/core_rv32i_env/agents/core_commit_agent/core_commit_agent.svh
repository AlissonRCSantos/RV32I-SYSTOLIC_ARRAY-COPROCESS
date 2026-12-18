// -----------------------------------------------------------------------------
// core_commit_agent - agente sempre passivo para observacao do estagio WB.
// -----------------------------------------------------------------------------
class core_commit_agent extends uvm_agent;
  `uvm_component_utils(core_commit_agent)

  core_commit_cfg                         cfg;
  core_commit_monitor                     mon;
  uvm_analysis_port #(core_commit_seq_item) ap;

  function new(string name = "core_commit_agent", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_commit_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("COMMIT_AGT_CFG", "core_commit_cfg nao encontrado no config_db")
    mon = core_commit_monitor::type_id::create("mon", this);
    uvm_config_db#(core_commit_cfg)::set(this, "mon", "cfg", cfg);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
  endfunction
endclass
