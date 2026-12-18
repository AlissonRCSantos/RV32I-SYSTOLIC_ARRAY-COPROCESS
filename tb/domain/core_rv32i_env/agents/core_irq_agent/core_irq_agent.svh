// -----------------------------------------------------------------------------
// core_irq_agent - agente de interrupcao externa irq_i.
// -----------------------------------------------------------------------------
class core_irq_agent extends uvm_agent;
  `uvm_component_utils(core_irq_agent)

  core_irq_cfg                         cfg;
  uvm_sequencer #(core_irq_seq_item)   sqr;
  core_irq_driver                      drv;
  core_irq_monitor                     mon;
  uvm_analysis_port #(core_irq_seq_item) ap;

  function new(string name = "core_irq_agent", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia = UVM_ACTIVE;
    super.build_phase(phase);
    if (!uvm_config_db#(core_irq_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("IRQ_AGT_CFG", "core_irq_cfg nao encontrado no config_db")
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia))
      cfg.is_active = ia;

    mon = core_irq_monitor::type_id::create("mon", this);
    uvm_config_db#(core_irq_cfg)::set(this, "mon", "cfg", cfg);

    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = uvm_sequencer#(core_irq_seq_item)::type_id::create("sqr", this);
      drv = core_irq_driver::type_id::create("drv", this);
      uvm_config_db#(core_irq_cfg)::set(this, "drv", "cfg", cfg);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
    if (cfg.is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
