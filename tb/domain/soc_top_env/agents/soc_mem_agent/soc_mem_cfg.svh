// -----------------------------------------------------------------------------
// soc_mem_cfg - objeto de configuracao do agente de memoria/sistema do soc_top.
// -----------------------------------------------------------------------------
class soc_mem_cfg extends uvm_object;
  `uvm_object_utils(soc_mem_cfg)

  virtual soc_mem_if      vif;
  uvm_active_passive_enum is_active       = UVM_ACTIVE;
  int unsigned            array_size      = 4;
  int unsigned            round_mode      = 0;
  int unsigned            shift_bits      = 0;
  int unsigned            watchdog_cycles = 200000;
  string                  fw_hex_path     = "";

  function new(string name = "soc_mem_cfg");
    super.new(name);
  endfunction
endclass
