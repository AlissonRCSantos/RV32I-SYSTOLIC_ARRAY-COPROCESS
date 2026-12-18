// -----------------------------------------------------------------------------
// dma_axi_slave_agent - escravo AXI4-Lite reativo (UVM_ACTIVE no mfe_env;
// UVM_PASSIVE no soc_top_env).
// -----------------------------------------------------------------------------
class dma_axi_slave_agent extends uvm_agent;
  `uvm_component_utils(dma_axi_slave_agent)

  dma_axi_slave_cfg                     cfg;
  dma_axi_slave_driver                  drv;
  dma_axi_monitor                       mon;
  uvm_analysis_port #(dma_axi_seq_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    if (!uvm_config_db#(dma_axi_slave_cfg)::get(this, "", "cfg", cfg))
      cfg = dma_axi_slave_cfg::type_id::create("cfg");
    if (cfg.vif == null && !uvm_config_db#(virtual dma_axi_if)::get(this, "", "vif", cfg.vif))
      `uvm_fatal("NOVIF", {"dma_axi_if nao encontrada no config_db para ", get_full_name()})
    if (uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", ia)) cfg.is_active = ia;

    mon = dma_axi_monitor::type_id::create("mon", this);
    mon.cfg = cfg;
    if (cfg.is_active == UVM_ACTIVE) begin
      drv = dma_axi_slave_driver::type_id::create("drv", this);
      drv.cfg = cfg;
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    ap = mon.ap;
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] data);
    if (drv != null) drv.write_word(addr, data);
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    return (drv != null) ? drv.read_word(addr) : 32'h0;
  endfunction

  function void push_rd_fifo(bit [31:0] data);
    if (drv != null) drv.push_rd_fifo(data);
  endfunction

  function void set_backpressure(int unsigned max_ws);
    if (drv != null) drv.set_backpressure(max_ws);
  endfunction

  function void set_resp(logic [1:0] bresp, logic [1:0] rresp);
    if (drv != null) drv.set_resp(bresp, rresp);
  endfunction
endclass
