// -----------------------------------------------------------------------------
// dma_cfg_driver - mestre da interface de configuracao do DMA (dma_cfg_*).
// -----------------------------------------------------------------------------
class dma_cfg_driver extends uvm_driver #(dma_cfg_seq_item);
  `uvm_component_utils(dma_cfg_driver)

  dma_cfg_agent_cfg   cfg;
  virtual dma_cfg_if  vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    dma_cfg_seq_item it;
    drive_idle();
    @(posedge vif.rst_n_i);
    @(vif.drv_cb);
    forever begin
      seq_item_port.try_next_item(it);
      if (it == null) begin
        drive_idle();
        @(vif.drv_cb);
        continue;
      end
      drive_access(it);
      seq_item_port.item_done();
    end
  endtask

  task drive_idle();
    vif.drv_cb.req   <= 1'b0;
    vif.drv_cb.we    <= 1'b0;
    vif.drv_cb.be    <= 4'h0;
    vif.drv_cb.addr  <= 8'h0;
    vif.drv_cb.wdata <= 32'h0;
  endtask

  task drive_access(dma_cfg_seq_item it);
    int unsigned n = 0;
    vif.drv_cb.req   <= 1'b1;
    vif.drv_cb.we    <= it.we;
    vif.drv_cb.be    <= it.be;
    vif.drv_cb.addr  <= it.addr;
    vif.drv_cb.wdata <= it.wdata;
    do begin
      @(vif.drv_cb);
      n++;
    end while (vif.drv_cb.ready !== 1'b1 && n < cfg.timeout_cycles);
    if (vif.drv_cb.ready !== 1'b1)
      `uvm_error("DMA_CFG_TIMEOUT", $sformatf("dma_cfg nao aceito em %0d ciclos: %s", n, it.convert2string()))
    it.rdata    = vif.drv_cb.rdata;
    it.ready    = vif.drv_cb.ready;
    it.cycle_id = vif.drv_cb.cyc;
    `uvm_info("DMA_CFG_DRV", it.convert2string(), UVM_HIGH)
  endtask
endclass
