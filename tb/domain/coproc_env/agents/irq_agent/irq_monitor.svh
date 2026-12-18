// -----------------------------------------------------------------------------
// irq_monitor - publica IRQ_ROSE / IRQ_FELL a cada mudanca de nivel de irq_o.
// Sempre passivo. Chave do config_db: "vif" em uvm_test_top.env.irq_mon.
// -----------------------------------------------------------------------------
class irq_monitor extends uvm_monitor;
  `uvm_component_utils(irq_monitor)

  virtual coproc_irq_if                    vif;
  uvm_analysis_port #(coproc_irq_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db#(virtual coproc_irq_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "coproc_irq_if nao encontrado no config_db (chave \"vif\")")
  endfunction

  task run_phase(uvm_phase phase);
    logic prev = 1'b0;
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n_i !== 1'b1) begin prev = 1'b0; continue; end
      if (vif.mon_cb.irq !== prev && (vif.mon_cb.irq === 1'b0 || vif.mon_cb.irq === 1'b1)) begin
        coproc_irq_seq_item it = coproc_irq_seq_item::type_id::create("irq_item");
        it.irq_level  = vif.mon_cb.irq;
        it.event_type = vif.mon_cb.irq ? IRQ_ROSE : IRQ_FELL;
        it.timestamp  = $time;
        it.cyc        = vif.mon_cb.cyc;
        prev          = vif.mon_cb.irq;
        `uvm_info("IRQ_MON", it.convert2string(), UVM_MEDIUM)
        ap.write(it);
      end
    end
  endtask
endclass
