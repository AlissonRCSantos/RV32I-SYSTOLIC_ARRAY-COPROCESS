// -----------------------------------------------------------------------------
// ram_dp_agent_cfg - configuracao do agente reativo Dual-Port RAM (64 KB).
// -----------------------------------------------------------------------------
class ram_dp_agent_cfg extends uvm_object;
  `uvm_object_utils(ram_dp_agent_cfg)

  virtual ram_porta_if     vif_a;
  virtual ram_portb_if     vif_b;
  uvm_active_passive_enum  is_active   = UVM_ACTIVE;
  int unsigned             dmem_words  = 16384;
  bit                      inject_err  = 1'b0;     // corrompe 1 leitura (para demonstrar TEST FAIL)

  function new(string name = "ram_dp_agent_cfg");
    super.new(name);
  endfunction
endclass
