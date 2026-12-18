// -----------------------------------------------------------------------------
// coproc_cfg_monitor - monitor passivo da interface MMIO do coprocessador.
// Publica 1 item por acesso aceito (req && ready) com cycle_id e stall_cycles.
// -----------------------------------------------------------------------------
class coproc_cfg_monitor extends uvm_monitor;
  `uvm_component_utils(coproc_cfg_monitor)

  coproc_cfg_slave_cfg                      cfg;
  virtual coproc_cfg_if                     vif;
  uvm_analysis_port #(coproc_cfg_seq_item)  ap;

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
    int unsigned        stall = 0;
    coproc_cfg_seq_item t;
    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n_i || vif.mon_cb.req !== 1'b1) begin
        stall = 0;
        continue;
      end
      if (vif.mon_cb.ready === 1'b1) begin
        t = coproc_cfg_seq_item::type_id::create("coproc_mmio_obs");
        t.we           = vif.mon_cb.we;
        t.addr         = vif.mon_cb.addr;
        t.be           = vif.mon_cb.be;
        t.wdata        = vif.mon_cb.wdata;
        t.rdata        = vif.mon_cb.rdata;
        t.ready        = vif.mon_cb.ready;
        t.stall_cycles = stall;
        t.cycle_id     = vif.mon_cb.cyc;
        `uvm_info("COPROC_MMIO_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
        stall = 0;
      end else begin
        stall++;
      end
    end
  endtask
endclass
