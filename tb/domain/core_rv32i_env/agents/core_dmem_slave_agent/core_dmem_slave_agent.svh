// -----------------------------------------------------------------------------
// core_dmem_slave_agent - agente escravo reativo da memoria de dados (DMEM).
// -----------------------------------------------------------------------------
class core_dmem_slave_agent extends uvm_agent;
  `uvm_component_utils(core_dmem_slave_agent)

  core_dmem_slave_cfg                       cfg;
  core_dmem_slave_driver                    drv;
  core_dmem_slave_monitor                   mon;
  uvm_analysis_port #(core_dmem_slave_item) ap;

  function new(string name = "core_dmem_slave_agent", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia = UVM_ACTIVE;
    super.build_phase(phase);
    if (!uvm_config_db#(core_dmem_slave_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("DMEM_AGT_CFG", "core_dmem_slave_cfg nao encontrado no config_db")
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia))
      cfg.is_active = ia;

    mon = core_dmem_slave_monitor::type_id::create("mon", this);
    uvm_config_db#(core_dmem_slave_cfg)::set(this, "mon", "cfg", cfg);

    if (cfg.is_active == UVM_ACTIVE) begin
      drv = core_dmem_slave_driver::type_id::create("drv", this);
      uvm_config_db#(core_dmem_slave_cfg)::set(this, "drv", "cfg", cfg);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
  endfunction
endclass
