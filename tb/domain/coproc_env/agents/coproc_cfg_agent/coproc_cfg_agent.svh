// -----------------------------------------------------------------------------
// coproc_cfg_agent - agente MMIO (Core -> Coprocessador).
//   UVM_ACTIVE : sequencer + driver + monitor (uso isolado no coproc_env)
//   UVM_PASSIVE: so monitor (reuso no coproc_dma_env e no soc_top_env)
//   Interface publica do CONTRACT.md: sqr e ap.
// -----------------------------------------------------------------------------
class coproc_cfg_agent extends uvm_agent;
  `uvm_component_utils(coproc_cfg_agent)

  uvm_sequencer #(coproc_cfg_seq_item)     sqr;
  coproc_cfg_driver                        drv;
  coproc_cfg_monitor                       mon;
  uvm_analysis_port #(coproc_cfg_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap  = new("ap", this);
    mon = coproc_cfg_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = uvm_sequencer#(coproc_cfg_seq_item)::type_id::create("sqr", this);
      drv = coproc_cfg_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    mon.ap.connect(ap);
    if (get_is_active() == UVM_ACTIVE)
      drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
