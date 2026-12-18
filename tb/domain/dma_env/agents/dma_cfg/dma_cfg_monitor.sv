class dma_cfg_monitor extends uvm_monitor;
  `uvm_component_utils(dma_cfg_monitor)
  uvm_analysis_port #(dma_cfg_seq_item) ap;
  dma_cfg_config cfg;
  virtual dma_cfg_if vif;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(dma_cfg_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_cfg_config ausente")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    dma_cfg_seq_item it;
    uvm_event ev = uvm_event_pool::get_global("dma_soft_reset");
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) continue;
      if (vif.cb.req === 1'b1 && vif.cb.ready === 1'b1) begin
        it = dma_cfg_seq_item::type_id::create("it");
        it.we = vif.cb.we; it.addr = vif.cb.addr; it.be = vif.cb.be; it.wdata = vif.cb.wdata;
        it.rdata = vif.cb.rdata; it.ready = vif.cb.ready;
        `uvm_info("DMA_CFG_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
        if (it.we && it.addr == 8'h00 && it.be[0] && it.wdata[3]) begin
          ev.trigger();
          @(posedge vif.clk_i);
          ev.reset();
        end
      end
    end
  endtask
endclass
