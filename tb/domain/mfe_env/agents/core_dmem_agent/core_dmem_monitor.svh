// -----------------------------------------------------------------------------
// core_dmem_monitor - reconstroi cada acesso do core a partir dos pinos e publica 1 item
// por acesso aceito (req && ready) em ap, carimbado com start/accept_cycle e stall_cycles.
// Checa tambem a estabilidade do mestre enquanto ready=0 (PROTO).
// Nao consulta driver nem sequence.
// -----------------------------------------------------------------------------
class core_dmem_monitor extends uvm_monitor;
  `uvm_component_utils(core_dmem_monitor)

  core_dmem_agent_cfg                       cfg;
  virtual core_dmem_if                      vif;
  uvm_analysis_port #(core_dmem_seq_item)   ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    bit                 pending = 0;
    longint unsigned    start   = 0;
    int unsigned        stall   = 0;
    bit                 p_we;
    bit [3:0]           p_be;
    bit [31:0]          p_addr, p_wdata;
    core_dmem_seq_item  t;

    forever begin
      @(vif.mon_cb);
      if (!vif.rst_n_i) begin pending = 0; continue; end
      if (vif.mon_cb.req !== 1'b1) begin
        if (pending) `uvm_error("CORE_PROTO", "req caiu antes de ready=1 (acesso abandonado)")
        pending = 0;
        continue;
      end

      if (!pending) begin
        pending = 1; start = vif.mon_cb.cyc; stall = 0;
        p_we = vif.mon_cb.we; p_be = vif.mon_cb.be; p_addr = vif.mon_cb.addr; p_wdata = vif.mon_cb.wdata;
      end else if (p_we != vif.mon_cb.we || p_be != vif.mon_cb.be || p_addr != vif.mon_cb.addr ||
                   (p_we && p_wdata != vif.mon_cb.wdata)) begin
        `uvm_error("CORE_PROTO", $sformatf("campos mudaram com ready=0 (addr 0x%08h -> 0x%08h)", p_addr, vif.mon_cb.addr))
      end

      if (vif.mon_cb.ready === 1'b1) begin
        t = core_dmem_seq_item::type_id::create("core_obs");
        t.we           = vif.mon_cb.we;
        t.be           = vif.mon_cb.be;
        t.addr         = vif.mon_cb.addr;
        t.wdata        = vif.mon_cb.wdata;
        t.rdata        = vif.mon_cb.rdata;
        t.addr_err     = vif.mon_cb.addr_err;
        t.stall_cycles = stall;
        t.start_cycle  = start;
        t.accept_cycle = vif.mon_cb.cyc;
        t.region       = classify(t.addr);
        `uvm_info("CORE_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
        pending = 0;
      end else begin
        stall++;
      end
    end
  endtask

  // classificacao apenas informativa (o scoreboard decodifica com o modelo de referencia)
  static function addr_region_e classify(bit [31:0] a);
    if (a[31:16] == 16'h0000)  return REG_RAM;
    if (a[31:8]  == 24'h100000) return REG_COPROC_MMIO;
    return REG_OUT_OF_MAP;
  endfunction
endclass
