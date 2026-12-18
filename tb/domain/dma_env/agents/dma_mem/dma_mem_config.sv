class dma_mem_config extends uvm_object;
  virtual dma_mem_uvm_if  vif;
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  dma_ram_model           ram;
  bit                     stall_en  = 0;
  int unsigned            stall_max = 5;
  `uvm_object_utils(dma_mem_config)
  function new(string name = "dma_mem_config"); super.new(name); endfunction
endclass
