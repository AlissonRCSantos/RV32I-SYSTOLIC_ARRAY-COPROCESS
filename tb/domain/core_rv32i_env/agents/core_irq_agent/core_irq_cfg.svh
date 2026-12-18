// -----------------------------------------------------------------------------
// core_irq_cfg - configuracao do agente de interrupcao externa.
// -----------------------------------------------------------------------------
class core_irq_cfg extends uvm_object;
  `uvm_object_utils(core_irq_cfg)

  virtual core_irq_if     vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;

  function new(string name = "core_irq_cfg");
    super.new(name);
  endfunction
endclass
