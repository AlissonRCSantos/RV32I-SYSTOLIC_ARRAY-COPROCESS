// -----------------------------------------------------------------------------
// core_irq_monitor - monitor passivo das transicoes de irq_i.
// -----------------------------------------------------------------------------
class core_irq_monitor extends uvm_monitor;
  `uvm_component_utils(core_irq_monitor)

  core_irq_cfg                         cfg;
  virtual core_irq_if                  vif;
  uvm_analysis_port #(core_irq_seq_item) ap;

  function new(string name = "core_irq_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_irq_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("IRQ_MON_CFG", "core_irq_cfg nao encontrado no config_db")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    bit irq_q = 1'b0;
    core_irq_seq_item it;

    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        irq_q = 1'b0;
        continue;
      end
      if (vif.irq !== irq_q) begin
        it = core_irq_seq_item::type_id::create("irq_obs");
        it.irq_assert = vif.irq;
        it.timestamp  = $time;
        ap.write(it);
        irq_q = vif.irq;
      end
    end
  endtask
endclass
