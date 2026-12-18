// -----------------------------------------------------------------------------
// core_dmem_agent - encapsula sequencer, driver e monitor da interface core_dmem_*.
// Configuracao: core_dmem_agent_cfg via config_db ("cfg"); se ausente, cria uma e busca
// o virtual interface em "vif". "is_active" no config_db sobrescreve cfg.is_active.
// -----------------------------------------------------------------------------
class core_dmem_agent extends uvm_agent;
  `uvm_component_utils(core_dmem_agent)

  core_dmem_agent_cfg                     cfg;
  uvm_sequencer #(core_dmem_seq_item)     sqr;
  core_dmem_driver                        drv;
  core_dmem_monitor                       mon;
  uvm_analysis_port #(core_dmem_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    if (!uvm_config_db#(core_dmem_agent_cfg)::get(this, "", "cfg", cfg))
      cfg = core_dmem_agent_cfg::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual core_dmem_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("NOVIF", {"core_dmem_if nao encontrada no config_db para ", get_full_name()})
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia)) cfg.is_active = ia;

    mon = core_dmem_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = uvm_sequencer#(core_dmem_seq_item)::type_id::create("sqr", this);
      drv = core_dmem_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ap = mon.ap;
    if (cfg.is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
