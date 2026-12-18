// -----------------------------------------------------------------------------
// coproc_cfg_slave_agent - agente escravo reativo MMIO do coprocessador.
// -----------------------------------------------------------------------------
class coproc_cfg_slave_agent extends uvm_agent;
  `uvm_component_utils(coproc_cfg_slave_agent)

  coproc_cfg_slave_cfg                      cfg;
  coproc_cfg_slave_driver                   drv;
  coproc_cfg_monitor                        mon;
  uvm_analysis_port #(coproc_cfg_seq_item)  ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    if (!uvm_config_db#(coproc_cfg_slave_cfg)::get(this, "", "cfg", cfg))
      cfg = coproc_cfg_slave_cfg::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual coproc_cfg_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("NOVIF", {"coproc_cfg_if nao encontrada no config_db para ", get_full_name()})
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia)) cfg.is_active = ia;

    mon = coproc_cfg_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      drv = coproc_cfg_slave_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ap = mon.ap;
  endfunction

  function void set_wait_states(int unsigned min_ws, int unsigned max_ws);
    if (drv != null) drv.set_wait_states(min_ws, max_ws);
  endfunction
endclass
