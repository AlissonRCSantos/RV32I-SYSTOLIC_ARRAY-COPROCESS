// -----------------------------------------------------------------------------
// soc_mem_agent - encapsula sequencer, driver e monitor do sistema soc_top.
// -----------------------------------------------------------------------------
class soc_mem_agent extends uvm_agent;
  `uvm_component_utils(soc_mem_agent)

  soc_mem_cfg                    cfg;
  uvm_sequencer #(soc_op_item)   sqr;
  soc_mem_driver                 drv;
  soc_mem_monitor                mon;
  uvm_analysis_port #(soc_op_item) ap;

  function new(string name = "soc_mem_agent", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia = UVM_ACTIVE;
    super.build_phase(phase);

    if (!uvm_config_db#(soc_mem_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("SOC_AGT_CFG", "soc_mem_cfg nao encontrado no config_db")

    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia))
      cfg.is_active = ia;

    mon = soc_mem_monitor::type_id::create("mon", this);
    uvm_config_db#(soc_mem_cfg)::set(this, "mon", "cfg", cfg);

    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = uvm_sequencer#(soc_op_item)::type_id::create("sqr", this);
      drv = soc_mem_driver::type_id::create("drv", this);
      uvm_config_db#(soc_mem_cfg)::set(this, "drv", "cfg", cfg);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
    if (cfg.is_active == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
