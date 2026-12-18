// -----------------------------------------------------------------------------
// core_irq_driver - dirige irq_i conforme os itens do sequencer.
// -----------------------------------------------------------------------------
class core_irq_driver extends uvm_driver #(core_irq_seq_item);
  `uvm_component_utils(core_irq_driver)

  core_irq_cfg        cfg;
  virtual core_irq_if vif;

  function new(string name = "core_irq_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_irq_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("IRQ_DRV_CFG", "core_irq_cfg nao encontrado no config_db")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    core_irq_seq_item req;
    vif.irq = 1'b0;

    forever begin
      seq_item_port.get_next_item(req);
      repeat (req.delay_before) @(posedge vif.clk_i);
      @(negedge vif.clk_i);
      vif.irq = req.irq_assert;
      if (req.irq_assert) begin
        repeat (req.hold_cycles) @(posedge vif.clk_i);
        @(negedge vif.clk_i);
        vif.irq = 1'b0;
      end
      seq_item_port.item_done();
    end
  endtask
endclass
