// -----------------------------------------------------------------------------
// core_imem_cfg - configuracao do agente de instrucoes (IMEM reativa ao PC).
// -----------------------------------------------------------------------------
class core_imem_cfg extends uvm_object;
  `uvm_object_utils(core_imem_cfg)

  virtual core_imem_if    vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  logic [31:0]            isr_base  = 32'h0000_0400;

  function new(string name = "core_imem_cfg");
    super.new(name);
  endfunction
endclass
