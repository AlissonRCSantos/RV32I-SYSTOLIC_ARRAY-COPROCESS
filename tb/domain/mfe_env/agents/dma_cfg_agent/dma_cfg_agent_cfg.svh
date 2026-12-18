// -----------------------------------------------------------------------------
// dma_cfg_agent_cfg - configuracao do agente mestre dma_cfg_agent.
// -----------------------------------------------------------------------------
class dma_cfg_agent_cfg extends uvm_object;
  `uvm_object_utils(dma_cfg_agent_cfg)

  virtual dma_cfg_if       vif;
  uvm_active_passive_enum  is_active      = UVM_ACTIVE;
  int unsigned             timeout_cycles = 100;

  function new(string name = "dma_cfg_agent_cfg");
    super.new(name);
  endfunction
endclass
