// -----------------------------------------------------------------------------
// dma_cfg_monitor - monitor passivo da interface dma_cfg_*.
// -----------------------------------------------------------------------------
class dma_cfg_monitor extends uvm_monitor;
  `uvm_component_utils(dma_cfg_monitor)

  dma_cfg_agent_cfg                       cfg;
  virtual dma_cfg_if                      vif;
  uvm_analysis_port #(dma_cfg_seq_item)   ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    dma_cfg_seq_item t;
    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n_i) continue;
      if (vif.mon_cb.req === 1'b1 && vif.mon_cb.ready === 1'b1) begin
        t = dma_cfg_seq_item::type_id::create("dma_cfg_obs");
        t.we       = vif.mon_cb.we;
        t.addr     = vif.mon_cb.addr;
        t.be       = vif.mon_cb.be;
        t.wdata    = vif.mon_cb.wdata;
        t.rdata    = vif.mon_cb.rdata;
        t.ready    = vif.mon_cb.ready;
        t.cycle_id = vif.mon_cb.cyc;
        `uvm_info("DMA_CFG_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
      end
    end
  endtask
endclass
