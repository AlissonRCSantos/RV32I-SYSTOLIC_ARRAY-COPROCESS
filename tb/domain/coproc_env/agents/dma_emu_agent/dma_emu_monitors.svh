// -----------------------------------------------------------------------------
// dma_cfg_mon - um item por acesso aceito em dma_cfg_* (req && ready na borda),
//               com o numero de ciclos de espera observados antes do aceite.
// dma_axi_mon - um item por transacao AXI4-Lite concluida (B ou R aceito), com o
//               intervalo ocioso desde a transacao anterior (gap).
// Sempre instanciados (UVM_ACTIVE ou UVM_PASSIVE).
// -----------------------------------------------------------------------------
class dma_cfg_mon extends uvm_monitor;
  `uvm_component_utils(dma_cfg_mon)

  virtual dma_emu_cfg_if                vif;
  uvm_analysis_port #(dma_cfg_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned stall = 0;
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n_i !== 1'b1) begin stall = 0; continue; end
      if (vif.mon_cb.req === 1'b1 && vif.mon_cb.ready !== 1'b1) stall++;
      if (vif.mon_cb.req === 1'b1 && vif.mon_cb.ready === 1'b1) begin
        dma_cfg_seq_item it = dma_cfg_seq_item::type_id::create("dma_cfg_mon_item");
        it.we = vif.mon_cb.we; it.addr = vif.mon_cb.addr; it.be = vif.mon_cb.be;
        it.wdata = vif.mon_cb.wdata; it.rdata = vif.mon_cb.rdata; it.ready = 1'b1;
        it.stall_cycles = stall; it.cyc = vif.mon_cb.cyc;
        stall = 0;
        `uvm_info("DMA_CFG_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
      end
    end
  endtask
endclass

class dma_axi_mon extends uvm_monitor;
  `uvm_component_utils(dma_axi_mon)

  virtual dma_axi_if                    vif;
  uvm_analysis_port #(dma_axi_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  task run_phase(uvm_phase phase);
    bit              aw_got, w_got, ar_got, wr_open, rd_open;
    bit [31:0]       aw_addr, w_data, ar_addr;
    bit [3:0]        w_strb;
    longint unsigned wr_start, rd_start, last_end;
    bit              prev_awv, prev_wv, prev_arv;
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n_i !== 1'b1) begin
        aw_got = 0; w_got = 0; ar_got = 0; wr_open = 0; rd_open = 0; last_end = 0;
        prev_awv = 0; prev_wv = 0; prev_arv = 0;
        continue;
      end
      // Inicio de transacao: primeiro VALID de endereco/dado em 1
      if (!wr_open && ((vif.mon_cb.awvalid === 1'b1 && !prev_awv) || (vif.mon_cb.wvalid === 1'b1 && !prev_wv))) begin
        wr_open = 1; wr_start = vif.mon_cb.cyc;
      end
      if (!rd_open && vif.mon_cb.arvalid === 1'b1 && !prev_arv) begin
        rd_open = 1; rd_start = vif.mon_cb.cyc;
      end
      // Transacao abandonada (SOFT_RST): VALID cai sem handshake
      if (wr_open && !aw_got && !w_got && vif.mon_cb.awvalid !== 1'b1 && vif.mon_cb.wvalid !== 1'b1 && (prev_awv || prev_wv))
        wr_open = 0;
      if (vif.mon_cb.awvalid === 1'b1 && vif.mon_cb.awready === 1'b1) begin aw_got = 1; aw_addr = vif.mon_cb.awaddr; end
      if (vif.mon_cb.wvalid  === 1'b1 && vif.mon_cb.wready  === 1'b1) begin w_got = 1; w_data = vif.mon_cb.wdata; w_strb = vif.mon_cb.wstrb; end
      if (vif.mon_cb.bvalid  === 1'b1 && vif.mon_cb.bready  === 1'b1 && aw_got && w_got) begin
        dma_axi_seq_item it = dma_axi_seq_item::type_id::create("axi_wr");
        it.is_write = 1; it.addr = aw_addr; it.wdata = w_data; it.wstrb = w_strb;
        it.resp = vif.mon_cb.bresp; it.start_cyc = wr_start; it.end_cyc = vif.mon_cb.cyc;
        it.gap = (last_end == 0 || wr_start <= last_end) ? 0 : int'(wr_start - last_end - 1);
        last_end = vif.mon_cb.cyc;
        aw_got = 0; w_got = 0; wr_open = 0;
        `uvm_info("DMA_AXI_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
      end
      if (vif.mon_cb.arvalid === 1'b1 && vif.mon_cb.arready === 1'b1) begin ar_got = 1; ar_addr = vif.mon_cb.araddr; end
      if (vif.mon_cb.rvalid  === 1'b1 && vif.mon_cb.rready  === 1'b1 && ar_got) begin
        dma_axi_seq_item it = dma_axi_seq_item::type_id::create("axi_rd");
        it.is_write = 0; it.addr = ar_addr; it.rdata = vif.mon_cb.rdata; it.resp = vif.mon_cb.rresp;
        it.start_cyc = rd_start; it.end_cyc = vif.mon_cb.cyc;
        it.gap = (last_end == 0 || rd_start <= last_end) ? 0 : int'(rd_start - last_end - 1);
        last_end = vif.mon_cb.cyc;
        rd_open = 0; ar_got = 0;
        `uvm_info("DMA_AXI_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
      end
      if (rd_open && !ar_got && vif.mon_cb.arvalid !== 1'b1 && prev_arv) rd_open = 0;
      prev_awv = (vif.mon_cb.awvalid === 1'b1);
      prev_wv  = (vif.mon_cb.wvalid  === 1'b1);
      prev_arv = (vif.mon_cb.arvalid === 1'b1);
    end
  endtask
endclass
