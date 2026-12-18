// -----------------------------------------------------------------------------
// soc_bus_cfg - configuracao do agente passivo de monitoramento de barramento.
// -----------------------------------------------------------------------------
class soc_bus_cfg extends uvm_object;
  `uvm_object_utils(soc_bus_cfg)

  virtual soc_bus_if      vif;
  uvm_active_passive_enum is_active  = UVM_PASSIVE;
  int unsigned            array_size = 4;

  function new(string name = "soc_bus_cfg");
    super.new(name);
  endfunction
endclass
