// -----------------------------------------------------------------------------
// ram_dp_agent - Agente Reativo Dual-Port (64 KB) conforme Opcao A da spec mfe_env.
//   UVM_ACTIVE  : monitor + driver reativo (array comportamental 16384 x 32b)
//   UVM_PASSIVE : somente monitor (para reuso no soc_top_env com dual_port_ram real)
// -----------------------------------------------------------------------------
class ram_dp_agent extends uvm_agent;
  `uvm_component_utils(ram_dp_agent)

  ram_dp_agent_cfg                    cfg;
  ram_dp_driver                       drv;
  ram_dp_monitor                      mon;
  uvm_analysis_port #(ram_dp_seq_item) ap_ram_a;
  uvm_analysis_port #(ram_dp_seq_item) ap_ram_b;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    if (!uvm_config_db#(ram_dp_agent_cfg)::get(this, "", "cfg", cfg))
      cfg = ram_dp_agent_cfg::type_id::create("cfg");
    if (cfg.vif_a == null && !uvm_config_db#(virtual ram_porta_if)::get(this, "", "vif_a", cfg.vif_a))
      `uvm_fatal("NOVIF", {"ram_porta_if nao encontrada no config_db para ", get_full_name()})
    if (cfg.vif_b == null && !uvm_config_db#(virtual ram_portb_if)::get(this, "", "vif_b", cfg.vif_b))
      `uvm_fatal("NOVIF", {"ram_portb_if nao encontrada no config_db para ", get_full_name()})
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia)) cfg.is_active = ia;

    mon = ram_dp_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      drv = ram_dp_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ap_ram_a = mon.ap_ram_a;
    ap_ram_b = mon.ap_ram_b;
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] data);
    if (drv != null) drv.write_word(addr, data);
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    return (drv != null) ? drv.read_word(addr) : 32'h0;
  endfunction
endclass
