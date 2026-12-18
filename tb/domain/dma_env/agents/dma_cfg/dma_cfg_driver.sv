class dma_cfg_driver extends uvm_driver #(dma_cfg_seq_item);
  `uvm_component_utils(dma_cfg_driver)
  dma_cfg_config cfg;
  virtual dma_cfg_if vif;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_cfg_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_cfg_config ausente")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    idle();
    wait (vif.rst_n_i === 1'b1);
    forever begin
      seq_item_port.get_next_item(req);
      drive(req);
      seq_item_port.item_done();
    end
  endtask

  task idle();
    vif.req <= 1'b0; vif.we <= 1'b0; vif.be <= 4'h0; vif.addr <= 8'h00; vif.wdata <= 32'h0;
  endtask

  task drive(dma_cfg_seq_item t);
    int unsigned guard = 0;
    @(posedge vif.clk_i);
    vif.req <= 1'b1; vif.we <= t.we; vif.be <= t.be; vif.addr <= t.addr; vif.wdata <= t.we ? t.wdata : 32'h0;
    do begin
      @(posedge vif.clk_i);
      if (++guard > 1000) begin `uvm_error("DRV", "cfg_ready_o nunca subiu (timeout)") break; end
    end while (vif.cb.ready !== 1'b1);
    t.ready = vif.cb.ready;
    if (!t.we) t.rdata = vif.cb.rdata;
    idle();
  endtask
endclass
