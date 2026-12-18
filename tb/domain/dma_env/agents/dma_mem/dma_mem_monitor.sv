class dma_mem_monitor extends uvm_monitor;
  `uvm_component_utils(dma_mem_monitor)
  uvm_analysis_port #(dma_mem_seq_item) ap;
  dma_mem_config cfg;
  virtual dma_mem_uvm_if vif;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(dma_mem_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_mem_config ausente")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    dma_mem_seq_item it, pend = null;
    int unsigned stall_cnt = 0;
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin stall_cnt = 0; pend = null; continue; end
      if (pend != null) begin
        pend.rdata = vif.cb.rdata;
        `uvm_info("DMA_MEM_MON", pend.convert2string(), UVM_HIGH)
        ap.write(pend);
        pend = null;
      end
      if (vif.cb.req === 1'b1) begin
        if (vif.cb.ready !== 1'b1) stall_cnt++;
        else begin
          it = dma_mem_seq_item::type_id::create("it");
          it.we = vif.cb.we; it.addr = vif.cb.addr; it.be = vif.cb.be; it.wdata = vif.cb.wdata;
          it.stall_cycles = stall_cnt; stall_cnt = 0;
          if (it.we === 1'b1) begin
            `uvm_info("DMA_MEM_MON", it.convert2string(), UVM_HIGH)
            ap.write(it);
          end else begin
            pend = it;
          end
        end
      end
    end
  endtask
endclass
