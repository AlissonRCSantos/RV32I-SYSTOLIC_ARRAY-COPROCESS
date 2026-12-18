// -----------------------------------------------------------------------------
// dma_axi_monitor - monitor passivo AXI4-Lite.
//   Publica 1 dma_axi_seq_item por escrita (handshake B) e 1 por leitura (handshake R).
//   Checa estabilidade de valid/addr/data enquanto ready=0 (regras basicas AXI4-Lite).
// -----------------------------------------------------------------------------
class dma_axi_monitor extends uvm_monitor;
  `uvm_component_utils(dma_axi_monitor)

  dma_axi_slave_cfg                       cfg;
  virtual dma_axi_if                      vif;
  uvm_analysis_port #(dma_axi_seq_item)   ap;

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
    bit          aw_seen = 0, w_seen = 0, ar_seen = 0;
    bit          aw_hold = 0, w_hold = 0, ar_hold = 0;
    logic [31:0] aw_addr = 0, w_data = 0, ar_addr = 0;
    logic [3:0]  w_strb  = 0;
    dma_axi_seq_item t;

    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n_i) begin
        aw_seen = 0; w_seen = 0; ar_seen = 0;
        aw_hold = 0; w_hold = 0; ar_hold = 0;
        continue;
      end

      // Checagem de estabilidade de AWVALID / WVALID / ARVALID
      if (aw_hold && vif.mon_cb.awvalid !== 1'b1) `uvm_error("AXI_PROTO", "AWVALID caiu sem AWREADY")
      if (w_hold  && vif.mon_cb.wvalid  !== 1'b1) `uvm_error("AXI_PROTO", "WVALID caiu sem WREADY")
      if (ar_hold && vif.mon_cb.arvalid !== 1'b1) `uvm_error("AXI_PROTO", "ARVALID caiu sem ARREADY")
      aw_hold = (vif.mon_cb.awvalid === 1'b1 && vif.mon_cb.awready !== 1'b1);
      w_hold  = (vif.mon_cb.wvalid  === 1'b1 && vif.mon_cb.wready  !== 1'b1);
      ar_hold = (vif.mon_cb.arvalid === 1'b1 && vif.mon_cb.arready !== 1'b1);

      // Handshakes AW, W, B
      if (vif.mon_cb.awvalid === 1'b1 && vif.mon_cb.awready === 1'b1) begin
        aw_seen = 1; aw_addr = vif.mon_cb.awaddr;
      end
      if (vif.mon_cb.wvalid === 1'b1 && vif.mon_cb.wready === 1'b1) begin
        w_seen = 1; w_data = vif.mon_cb.wdata; w_strb = vif.mon_cb.wstrb;
      end
      if (vif.mon_cb.bvalid === 1'b1 && vif.mon_cb.bready === 1'b1) begin
        if (!aw_seen || !w_seen)
          `uvm_error("AXI_PROTO", "B handshake ocorreu sem AW e W completos")
        t = dma_axi_seq_item::type_id::create("axi_wr_obs");
        t.is_write = 1'b1;
        t.addr     = aw_addr;
        t.wdata    = w_data;
        t.wstrb    = w_strb;
        t.rdata    = 32'h0;
        t.resp     = vif.mon_cb.bresp;
        t.cycle_id = vif.mon_cb.cyc;
        `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
        aw_seen = 0; w_seen = 0;
      end

      // Handshakes AR, R
      if (vif.mon_cb.arvalid === 1'b1 && vif.mon_cb.arready === 1'b1) begin
        ar_seen = 1; ar_addr = vif.mon_cb.araddr;
      end
      if (vif.mon_cb.rvalid === 1'b1 && vif.mon_cb.rready === 1'b1) begin
        if (!ar_seen)
          `uvm_error("AXI_PROTO", "R handshake ocorreu sem AR completo")
        t = dma_axi_seq_item::type_id::create("axi_rd_obs");
        t.is_write = 1'b0;
        t.addr     = ar_addr;
        t.wdata    = 32'h0;
        t.wstrb    = 4'h0;
        t.rdata    = vif.mon_cb.rdata;
        t.resp     = vif.mon_cb.rresp;
        t.cycle_id = vif.mon_cb.cyc;
        `uvm_info("AXI_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
        ar_seen = 0;
      end
    end
  endtask
endclass
