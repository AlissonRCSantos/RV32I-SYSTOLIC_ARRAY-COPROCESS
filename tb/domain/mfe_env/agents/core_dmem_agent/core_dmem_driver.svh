// -----------------------------------------------------------------------------
// core_dmem_driver - mestre do barramento de dados do core.
//   get/try_next_item -> idle_cycles com req=0 -> req=1 + campos -> espera ready=1 -> item_done
//   Acessos consecutivos sem idle saem back-to-back (try_next_item no mesmo ciclo do aceite).
//   Toda espera tem timeout (cfg.timeout_cycles): acesso nao aceito gera `uvm_error.
// -----------------------------------------------------------------------------
class core_dmem_driver extends uvm_driver #(core_dmem_seq_item);
  `uvm_component_utils(core_dmem_driver)

  core_dmem_agent_cfg   cfg;
  virtual core_dmem_if  vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    core_dmem_seq_item it;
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
      if (it.idle_cycles > 0) begin
        drive_idle();
        repeat (it.idle_cycles) @(vif.drv_cb);
      end
      drive_access(it);
      seq_item_port.item_done();
    end
  endtask

  task drive_idle();
    vif.drv_cb.req   <= 1'b0;
    vif.drv_cb.we    <= 1'b0;
    vif.drv_cb.be    <= 4'h0;
    vif.drv_cb.addr  <= 32'h0;
    vif.drv_cb.wdata <= 32'h0;
  endtask

  task drive_access(core_dmem_seq_item it);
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
    if (vif.drv_cb.ready !== 1'b1) begin
      `uvm_error("CORE_TIMEOUT", $sformatf("acesso nao aceito em %0d ciclos: %s", n, it.convert2string()))
      drive_idle();
    end
    it.rdata        = vif.drv_cb.rdata;
    it.stall_cycles = n - 1;
    it.addr_err     = vif.drv_cb.addr_err;
    it.accept_cycle = vif.drv_cb.cyc;
    it.start_cycle  = vif.drv_cb.cyc - longint unsigned'(n - 1);
    `uvm_info("CORE_DRV", it.convert2string(), UVM_HIGH)
  endtask
endclass
