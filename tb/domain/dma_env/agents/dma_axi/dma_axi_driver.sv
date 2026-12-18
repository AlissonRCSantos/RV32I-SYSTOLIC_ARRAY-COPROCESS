class dma_axi_driver extends uvm_driver #(dma_axi_seq_item);
  `uvm_component_utils(dma_axi_driver)
  dma_axi_config cfg;
  virtual dma_axi_if vif;
  bit abort_flag = 0;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_axi_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_axi_config ausente")
    vif = cfg.vif;
  endfunction

  task init_signals();
    vif.awready <= 0; vif.wready <= 0; vif.bvalid <= 0; vif.bresp <= 2'b00;
    vif.arready <= 0; vif.rvalid <= 0; vif.rdata <= 32'h0; vif.rresp <= 2'b00;
  endtask

  function bit check_abort();
    if (!abort_flag) return 0;
    abort_flag = 0;
    vif.awready <= 0; vif.wready <= 0; vif.bvalid <= 0; vif.arready <= 0; vif.rvalid <= 0;
    return 1;
  endfunction

  task run_phase(uvm_phase phase);
    uvm_event ev = uvm_event_pool::get_global("dma_soft_reset");
    init_signals();
    fork
      forever begin ev.wait_trigger(); abort_flag = 1; @(posedge vif.clk_i); end
    join_none
    wait (vif.rst_n_i === 1'b1);
    forever begin
      seq_item_port.get_next_item(req);
      serve(req);
      seq_item_port.item_done();
    end
  endtask

  task serve(dma_axi_seq_item p);
    forever begin
      @(posedge vif.clk_i);
      if (check_abort()) return;
      if (vif.cb.awvalid === 1'b1 || vif.cb.wvalid === 1'b1 || vif.cb.arvalid === 1'b1) break;
    end
    if (vif.cb.awvalid === 1'b1 || vif.cb.wvalid === 1'b1) serve_write(p);
    else                                                    serve_read(p);
  endtask

  task serve_write(dma_axi_seq_item p);
    int unsigned aw_c = 0, w_c = 0, i;
    bit aw_got = 0, w_got = 0, awready_q = 0, wready_q = 0, first = 1;
    while (!(aw_got && w_got)) begin
      if (!first) begin @(posedge vif.clk_i); if (check_abort()) return; end
      first = 0;
      if (awready_q && vif.cb.awvalid === 1'b1) aw_got = 1;
      if (wready_q  && vif.cb.wvalid  === 1'b1) w_got  = 1;
      awready_q = 0; wready_q = 0;
      if (!aw_got && vif.cb.awvalid === 1'b1) begin if (aw_c >= p.aw_delay) awready_q = 1; else aw_c++; end
      if (!w_got  && vif.cb.wvalid  === 1'b1) begin if (w_c  >= p.w_delay)  wready_q  = 1; else w_c++;  end
      vif.awready <= awready_q; vif.wready <= wready_q;
    end
    for (i = 0; i < p.b_delay; i++) begin @(posedge vif.clk_i); if (check_abort()) return; end
    vif.bresp <= p.resp; vif.bvalid <= 1'b1;
    do begin @(posedge vif.clk_i); if (check_abort()) return; end while (vif.cb.bready !== 1'b1);
    vif.bvalid <= 1'b0;
  endtask

  task serve_read(dma_axi_seq_item p);
    int unsigned ar_c = 0, i;
    bit ar_got = 0, arready_q = 0, first = 1;
    while (!ar_got) begin
      if (!first) begin @(posedge vif.clk_i); if (check_abort()) return; end
      first = 0; if (arready_q && vif.cb.arvalid === 1'b1) ar_got = 1;
      arready_q = 0;
      if (!ar_got && vif.cb.arvalid === 1'b1) begin if (ar_c >= p.ar_delay) arready_q = 1; else ar_c++; end
      vif.arready <= arready_q;
    end
    for (i = 0; i < p.r_delay; i++) begin @(posedge vif.clk_i); if (check_abort()) return; end
    vif.rdata <= p.rdata; vif.rresp <= p.resp; vif.rvalid <= 1'b1;
    do begin @(posedge vif.clk_i); if (check_abort()) return; end while (vif.cb.rready !== 1'b1);
    vif.rvalid <= 1'b0;
  endtask
endclass
