// -----------------------------------------------------------------------------
// dma_axi_slave_cfg - configuracao do escravo AXI4-Lite reativo (backpressure e erro).
// -----------------------------------------------------------------------------
class dma_axi_slave_cfg extends uvm_object;
  `uvm_object_utils(dma_axi_slave_cfg)

  virtual dma_axi_if       vif;
  uvm_active_passive_enum  is_active   = UVM_ACTIVE;
  int unsigned             max_aw_ws   = 0;
  int unsigned             max_w_ws    = 0;
  int unsigned             max_b_ws    = 0;
  int unsigned             max_ar_ws   = 0;
  int unsigned             max_r_ws    = 0;
  logic [1:0]              force_bresp = 2'b00;   // 2'b00=OKAY, 2'b10=SLVERR, 2'b11=DECERR
  logic [1:0]              force_rresp = 2'b00;

  function new(string name = "dma_axi_slave_cfg");
    super.new(name);
  endfunction
endclass
