typedef uvm_sequencer #(dma_cfg_seq_item) dma_cfg_sequencer;

class dma_cfg_agent extends uvm_agent;
  `uvm_component_utils(dma_cfg_agent)
  dma_cfg_config    cfg;
  dma_cfg_sequencer sqr;
  dma_cfg_driver    drv;
  dma_cfg_monitor   mon;
  uvm_analysis_port #(dma_cfg_seq_item) ap;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_cfg_config)::get(this, "", "cfg", cfg)) cfg = dma_cfg_config::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual dma_cfg_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("CFG", {"virtual interface dma_cfg_if ausente em ", get_full_name()})
    cfg.is_active = get_is_active();
    uvm_config_db#(dma_cfg_config)::set(this, "*", "cfg", cfg);
    ap  = new("ap", this);
    mon = dma_cfg_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = dma_cfg_sequencer::type_id::create("sqr", this);
      drv = dma_cfg_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
    if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
