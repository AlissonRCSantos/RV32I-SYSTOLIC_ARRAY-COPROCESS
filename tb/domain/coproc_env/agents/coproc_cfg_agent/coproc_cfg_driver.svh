// -----------------------------------------------------------------------------
// coproc_cfg_driver - mestre MMIO (papel do Core). Dirige na borda de descida e
// amostra o aceite (req && ready) na borda de subida. Na leitura, copia rdata para o
// proprio item, como pede o CONTRACT.md.
// -----------------------------------------------------------------------------
class coproc_cfg_driver extends uvm_driver #(coproc_cfg_seq_item);
  `uvm_component_utils(coproc_cfg_driver)

  virtual coproc_cfg_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual coproc_cfg_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "coproc_cfg_if nao encontrado no config_db (chave \"vif\")")
  endfunction

  task run_phase(uvm_phase phase);
    coproc_cfg_seq_item it;
    idle_bus();
    @(posedge vif.rst_n_i);
    forever begin
      seq_item_port.get_next_item(it);
      repeat (it.idle_cycles) @(negedge vif.clk_i);
      @(negedge vif.clk_i);
      vif.req   <= 1'b1;
      vif.we    <= it.we;
      vif.be    <= it.be;
      vif.addr  <= it.addr;
      vif.wdata <= it.wdata;
      do @(posedge vif.clk_i); while (vif.ready !== 1'b1);
      it.rdata = vif.rdata;
      it.ready = vif.ready;
      it.cyc   = vif.cyc;
      @(negedge vif.clk_i);
      idle_bus();
      seq_item_port.item_done();
      `uvm_info("COPROC_CFG_DRV", it.convert2string(), UVM_HIGH)
    end
  endtask

  function void idle_bus();
    vif.req   <= 1'b0;
    vif.we    <= 1'b0;
    vif.be    <= 4'h0;
    vif.addr  <= 8'h00;
    vif.wdata <= 32'h0;
  endfunction
endclass
