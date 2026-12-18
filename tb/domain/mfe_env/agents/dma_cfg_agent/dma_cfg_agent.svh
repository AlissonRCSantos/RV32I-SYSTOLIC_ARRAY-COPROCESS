// -----------------------------------------------------------------------------
// dma_cfg_agent - agente mestre (UVM_ACTIVE no mfe_env; UVM_PASSIVE no soc_top_env).
// -----------------------------------------------------------------------------
class dma_cfg_agent extends uvm_agent;
  `uvm_component_utils(dma_cfg_agent)

  dma_cfg_agent_cfg                     cfg;
  uvm_sequencer #(dma_cfg_seq_item)     sqr;
  dma_cfg_driver                        drv;
  dma_cfg_monitor                       mon;
  uvm_analysis_port #(dma_cfg_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    if (!uvm_config_db#(dma_cfg_agent_cfg)::get(this, "", "cfg", cfg))
      cfg = dma_cfg_agent_cfg::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual dma_cfg_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("NOVIF", {"dma_cfg_if nao encontrada no config_db para ", get_full_name()})
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia)) cfg.is_active = ia;

    mon = dma_cfg_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      sqr = uvm_sequencer#(dma_cfg_seq_item)::type_id::create("sqr", this);
      drv = dma_cfg_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ap = mon.ap;
    if (cfg.is_active == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
