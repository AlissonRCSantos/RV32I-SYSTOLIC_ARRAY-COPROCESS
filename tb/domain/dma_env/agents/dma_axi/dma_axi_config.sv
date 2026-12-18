class dma_axi_config extends uvm_object;
  virtual dma_axi_if      vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  int unsigned            delay_max = 0;
  int unsigned            err_mode  = 0;
  int unsigned            err_nth   = 1;
  int unsigned            txn_count = 0;
  `uvm_object_utils(dma_axi_config)
  function new(string name = "dma_axi_config"); super.new(name); endfunction
  function void reset_counter(); txn_count = 0; endfunction
endclass
