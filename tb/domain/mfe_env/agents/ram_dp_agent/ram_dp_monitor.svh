// -----------------------------------------------------------------------------
// ram_dp_monitor - monitor passivo das duas portas da Dual-Port RAM.
//   Publica em ap_ram_a (Porta A / Core) e ap_ram_b (Porta B / DMA).
//   Como a RAM e sincrona (READ-FIRST), o dado rdata referente a um acesso no ciclo C
//   aparece nos pinos na borda C+1; por isso o monitor captura o pedido no ciclo C e
//   publica o item (com rdata real dos pinos e cycle_id = C) na borda C+1.
//   Nao consulta o array do driver.
// -----------------------------------------------------------------------------
class ram_dp_monitor extends uvm_monitor;
  `uvm_component_utils(ram_dp_monitor)

  ram_dp_agent_cfg                    cfg;
  virtual ram_porta_if                vif_a;
  virtual ram_portb_if                vif_b;
  uvm_analysis_port #(ram_dp_seq_item) ap_ram_a;
  uvm_analysis_port #(ram_dp_seq_item) ap_ram_b;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap_ram_a = new("ap_ram_a", this);
    ap_ram_b = new("ap_ram_b", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif_a = cfg.vif_a;
    vif_b = cfg.vif_b;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      monitor_port_a();
      monitor_port_b();
    join
  endtask

  task monitor_port_a();
    bit              pend = 0;
    ram_dp_seq_item  it;
    forever begin
      @(vif_a.mon_cb);
      if (!vif_a.rst_n_i) begin pend = 0; continue; end

      // Publica acesso do ciclo anterior agora que rdata sincrono esta estavel nos pinos
      if (pend) begin
        it.rdata = vif_a.mon_cb.rdata;
        `uvm_info("RAM_MON_A", it.convert2string(), UVM_HIGH)
        ap_ram_a.write(it);
        pend = 0;
      end

      if (vif_a.mon_cb.en === 1'b1) begin
        it = ram_dp_seq_item::type_id::create("ram_a_obs");
        it.port_id  = PORT_A_CORE;
        it.we       = (|vif_a.mon_cb.we);
        it.addr     = {vif_a.mon_cb.addr, 2'b00};
        it.be       = vif_a.mon_cb.we;
        it.wdata    = vif_a.mon_cb.wdata;
        it.cycle_id = vif_a.mon_cb.cyc;
        pend        = 1;
      end
    end
  endtask

  task monitor_port_b();
    bit              pend = 0;
    ram_dp_seq_item  it;
    forever begin
      @(vif_b.mon_cb);
      if (!vif_b.rst_n_i) begin pend = 0; continue; end

      if (pend) begin
        it.rdata = vif_b.mon_cb.rdata;
        `uvm_info("RAM_MON_B", it.convert2string(), UVM_HIGH)
        ap_ram_b.write(it);
        pend = 0;
      end

      if (vif_b.mon_cb.en === 1'b1) begin
        it = ram_dp_seq_item::type_id::create("ram_b_obs");
        it.port_id  = PORT_B_DMA;
        it.we       = (|vif_b.mon_cb.we);
        it.addr     = {vif_b.mon_cb.addr, 2'b00};
        it.be       = vif_b.mon_cb.we;
        it.wdata    = vif_b.mon_cb.wdata;
        it.cycle_id = vif_b.mon_cb.cyc;
        pend        = 1;
      end
    end
  endtask
endclass
