// -----------------------------------------------------------------------------
// coproc_cfg_monitor - publica um item por acesso MMIO aceito (req && ready na borda).
// -----------------------------------------------------------------------------
class coproc_cfg_monitor extends uvm_monitor;
  `uvm_component_utils(coproc_cfg_monitor)

  virtual coproc_cfg_if                    vif;
  uvm_analysis_port #(coproc_cfg_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(virtual coproc_cfg_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "coproc_cfg_if nao encontrado no config_db (chave \"vif\")")
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n_i !== 1'b1) continue;
      if (vif.mon_cb.req === 1'b1 && vif.mon_cb.ready === 1'b1) begin
        coproc_cfg_seq_item it = coproc_cfg_seq_item::type_id::create("coproc_cfg_mon_item");
        it.we    = vif.mon_cb.we;
        it.addr  = vif.mon_cb.addr;
        it.be    = vif.mon_cb.be;
        it.wdata = vif.mon_cb.wdata;
        it.rdata = vif.mon_cb.rdata;
        it.ready = 1'b1;
        it.cyc   = vif.mon_cb.cyc;
        `uvm_info("COPROC_CFG_MON", it.convert2string(), UVM_HIGH)
        ap.write(it);
      end
    end
  endtask
endclass
