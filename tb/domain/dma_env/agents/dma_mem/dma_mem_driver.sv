class dma_mem_driver extends uvm_driver #(dma_mem_seq_item);
  `uvm_component_utils(dma_mem_driver)
  dma_mem_config cfg;
  virtual dma_mem_uvm_if vif;
  bit          ready_q = 1'b1;
  bit [31:0]   rdata_q = 32'h0;
  int unsigned stall_left = 0;
  bit          abort_flag = 0;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_mem_config)::get(this, "", "cfg", cfg))
      `uvm_fatal("CFG", "dma_mem_config ausente")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    dma_mem_seq_item it = dma_mem_seq_item::type_id::create("stall_pick");
    uvm_event ev = uvm_event_pool::get_global("dma_soft_reset");
    vif.ready <= 1'b1; vif.rdata <= 32'h0;
    fork
      forever begin ev.wait_trigger(); abort_flag = 1; @(posedge vif.clk_i); end
    join_none
    wait (vif.rst_n_i === 1'b1);
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        ready_q = 1; stall_left = 0; vif.ready <= 1'b1; continue;
      end
      if (abort_flag) begin stall_left = 0; ready_q = 1; abort_flag = 0; end

      if (vif.cb.req === 1'b1 && ready_q) begin
        if (vif.cb.addr[31:16] != 16'h0)
          `uvm_error("RAM_OOR", $sformatf("acesso fora da RAM de 64 KB: addr=0x%08h", vif.cb.addr))
        if (vif.cb.we === 1'b1) cfg.ram.write(vif.cb.addr, vif.cb.wdata, vif.cb.be);
        else                    rdata_q = cfg.ram.read(vif.cb.addr);
      end

      if (stall_left > 0) begin
        ready_q = 1'b0; stall_left--;
      end else if (cfg.stall_en) begin
        if (!it.randomize() with { stall_cycles <= local::cfg.stall_max; }) it.stall_cycles = 0;
        if (it.stall_cycles > 0) begin ready_q = 1'b0; stall_left = it.stall_cycles - 1; end
        else                     ready_q = 1'b1;
      end else begin
        ready_q = 1'b1;
      end
      vif.rdata <= rdata_q;
      vif.ready <= ready_q;
    end
  endtask
endclass
