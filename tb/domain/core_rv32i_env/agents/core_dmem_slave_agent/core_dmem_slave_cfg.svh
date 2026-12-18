// -----------------------------------------------------------------------------
// core_dmem_slave_cfg - configuracao do agente escravo reativo DMEM (stalls e RAM).
// -----------------------------------------------------------------------------
class core_dmem_slave_cfg extends uvm_object;
  `uvm_object_utils(core_dmem_slave_cfg)

  virtual core_dmem_slave_if vif;
  uvm_active_passive_enum    is_active     = UVM_ACTIVE;
  int unsigned               stall_pct     = 0;   // 0..80% de chance de dmem_ready=0 por acesso
  int unsigned               max_stall_cyc = 4;

  function new(string name = "core_dmem_slave_cfg");
    super.new(name);
  endfunction
endclass
