typedef uvm_sequencer #(dma_mem_seq_item) dma_mem_sequencer;

class dma_mem_agent extends uvm_agent;
  `uvm_component_utils(dma_mem_agent)
  dma_mem_config    cfg;
  dma_mem_sequencer sqr;
  dma_mem_driver    drv;
  dma_mem_monitor   mon;
  uvm_analysis_port #(dma_mem_seq_item) ap;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_mem_config)::get(this, "", "cfg", cfg)) cfg = dma_mem_config::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual dma_mem_uvm_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("CFG", {"virtual interface dma_mem_uvm_if ausente em ", get_full_name()})
    if (cfg.ram == null) cfg.ram = dma_ram_model::type_id::create("ram");
    cfg.is_active = get_is_active();
    uvm_config_db#(dma_mem_config)::set(this, "*", "cfg", cfg);
    ap  = new("ap", this);
    mon = dma_mem_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = dma_mem_sequencer::type_id::create("sqr", this);
      drv = dma_mem_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
    if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
