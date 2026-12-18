// -----------------------------------------------------------------------------
// soc_bus_agent - agente passivo de monitoramento do barramento interno.
// -----------------------------------------------------------------------------
class soc_bus_agent extends uvm_agent;
  `uvm_component_utils(soc_bus_agent)

  soc_bus_cfg                      cfg;
  soc_bus_monitor                  mon;
  uvm_analysis_port #(soc_bus_event) ap;

  function new(string name = "soc_bus_agent", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(soc_bus_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("SOC_BAGT_CFG", "soc_bus_cfg nao encontrado no config_db")
    cfg.is_active = UVM_PASSIVE;
    mon = soc_bus_monitor::type_id::create("mon", this);
    uvm_config_db#(soc_bus_cfg)::set(this, "mon", "cfg", cfg);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
  endfunction
endclass
