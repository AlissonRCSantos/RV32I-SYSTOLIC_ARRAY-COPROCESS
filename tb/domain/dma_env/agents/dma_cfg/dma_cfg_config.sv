class dma_cfg_config extends uvm_object;
  virtual dma_cfg_if      vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  `uvm_object_utils(dma_cfg_config)
  function new(string name = "dma_cfg_config"); super.new(name); endfunction
endclass
