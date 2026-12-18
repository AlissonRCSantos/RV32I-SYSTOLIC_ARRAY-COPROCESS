// -----------------------------------------------------------------------------
// coproc_cfg_slave_cfg - configuracao do slave responder MMIO do coprocessador.
// -----------------------------------------------------------------------------
class coproc_cfg_slave_cfg extends uvm_object;
  `uvm_object_utils(coproc_cfg_slave_cfg)

  virtual coproc_cfg_if    vif;
  uvm_active_passive_enum  is_active       = UVM_ACTIVE;
  int unsigned             min_wait_states = 0;
  int unsigned             max_wait_states = 0;

  function new(string name = "coproc_cfg_slave_cfg");
    super.new(name);
  endfunction
endclass
