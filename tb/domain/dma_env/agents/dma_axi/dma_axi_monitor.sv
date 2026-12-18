class dma_axi_monitor extends uvm_monitor;
  `uvm_component_utils(dma_axi_monitor)
  uvm_analysis_port #(dma_axi_seq_item) ap;
  dma_axi_config cfg;
  virtual dma_axi_if vif;
  bit abort_flag = 0;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(dma_axi_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_axi_config ausente")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    uvm_event ev = uvm_event_pool::get_global("dma_soft_reset");
    bit aw_done = 0, w_done = 0, ar_done = 0;
    bit [31:0] aw_a, w_d, ar_a; bit [3:0] w_s;
    int unsigned aw_w = 0, w_w = 0, b_w = 0, ar_w = 0, r_w = 0;
    dma_axi_seq_item it;
    fork
      forever begin ev.wait_trigger(); abort_flag = 1; @(posedge vif.clk_i); end
    join_none
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1 || abort_flag) begin
        aw_done = 0; w_done = 0; ar_done = 0; aw_w = 0; w_w = 0; b_w = 0; ar_w = 0; r_w = 0; abort_flag = 0;
        continue;
      end
      if (vif.cb.awvalid === 1'b1) begin
        if (vif.cb.awready === 1'b1 && !aw_done) begin aw_done = 1; aw_a = vif.cb.awaddr; end
        else if (!aw_done) aw_w++;
      end
      if (vif.cb.wvalid === 1'b1) begin
        if (vif.cb.wready === 1'b1 && !w_done) begin w_done = 1; w_d = vif.cb.wdata; w_s = vif.cb.wstrb; end
        else if (!w_done) w_w++;
      end
      if (aw_done && w_done) begin
        if (vif.cb.bvalid === 1'b1 && vif.cb.bready === 1'b1) begin
          it = dma_axi_seq_item::type_id::create("it");
          it.is_write = 1; it.addr = aw_a; it.wdata = w_d; it.wstrb = w_s; it.resp = vif.cb.bresp;
          it.aw_delay = aw_w; it.w_delay = w_w; it.b_delay = b_w;
          `uvm_info("DMA_AXI_MON", it.convert2string(), UVM_HIGH)
          ap.write(it);
          aw_done = 0; w_done = 0; aw_w = 0; w_w = 0; b_w = 0;
        end else if (vif.cb.bvalid !== 1'b1) b_w++;
      end
      if (vif.cb.arvalid === 1'b1 && !ar_done) begin
        if (vif.cb.arready === 1'b1) begin ar_done = 1; ar_a = vif.cb.araddr; r_w = 0; end
        else ar_w++;
      end else if (ar_done) begin
        if (vif.cb.rvalid === 1'b1 && vif.cb.rready === 1'b1) begin
          it = dma_axi_seq_item::type_id::create("it");
          it.is_write = 0; it.addr = ar_a; it.rdata = vif.cb.rdata; it.resp = vif.cb.rresp; it.wstrb = 4'h0;
          it.ar_delay = ar_w; it.r_delay = r_w;
          `uvm_info("DMA_AXI_MON", it.convert2string(), UVM_HIGH)
          ap.write(it);
          ar_done = 0; ar_w = 0; r_w = 0;
        end else if (vif.cb.rvalid !== 1'b1) r_w++;
      end
    end
  endtask
endclass
