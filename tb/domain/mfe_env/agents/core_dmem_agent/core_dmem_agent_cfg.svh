// -----------------------------------------------------------------------------
// core_dmem_agent_cfg - objeto de configuracao do core_dmem_agent.
// -----------------------------------------------------------------------------
class core_dmem_agent_cfg extends uvm_object;
  `uvm_object_utils(core_dmem_agent_cfg)

  virtual core_dmem_if     vif;
  uvm_active_passive_enum  is_active      = UVM_ACTIVE;
  int unsigned             timeout_cycles = 200;   // espera maxima por ready em um acesso

  function new(string name = "core_dmem_agent_cfg");
    super.new(name);
  endfunction
endclass
