// -----------------------------------------------------------------------------
// coproc_dma_env - ambiente de integracao Coprocessador + DMA (sem core_rv32i nem bus_arbiter).
//   ATIVOS  : coproc_cfg_agt (MMIO do coprocessador), dma_mem_agt (RAM de 64 KB + stalls)
//   PASSIVOS: dma_cfg_agt, dma_axi_agt (interfaces internas entre os dois RTLs), irq_mon
// Toda dependencia dos ambientes reutilizados (dma_env, coproc_env) que NAO seja porta TLM ou
// vif esta concentrada nos tres metodos "adaptadores" ao final (mem_write_word, mem_read_word,
// set_mem_stall): se a API do dma_mem_agent for diferente, so eles mudam.
// -----------------------------------------------------------------------------
class coproc_dma_env extends uvm_env;
  `uvm_component_utils(coproc_dma_env)

  // reutilizados
  coproc_cfg_agent        coproc_cfg_agt;
  dma_mem_agent           dma_mem_agt;
  dma_cfg_agent           dma_cfg_agt;
  dma_axi_agent           dma_axi_agt;
  irq_monitor             irq_mon;

  // proprios
  coproc_dma_scoreboard   sb;
  coproc_dma_coverage     cov;
  coproc_dma_probe        probe;
  coproc_dma_vsqr         vsqr;

  int unsigned n;
  real         clk_ns = 10.0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int v;
    super.build_phase(phase);

    uvm_config_db#(uvm_active_passive_enum)::set(this, "coproc_cfg_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_mem_agt",    "is_active", UVM_ACTIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_cfg_agt",    "is_active", UVM_PASSIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_axi_agt",    "is_active", UVM_PASSIVE);

    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", v)) `uvm_fatal("CFG", "ARRAY_SIZE nao definido no config_db")
    n = v;
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));

    coproc_cfg_agt = coproc_cfg_agent::type_id::create("coproc_cfg_agt", this);
    dma_mem_agt    = dma_mem_agent   ::type_id::create("dma_mem_agt",    this);
    dma_cfg_agt    = dma_cfg_agent   ::type_id::create("dma_cfg_agt",    this);
    dma_axi_agt    = dma_axi_agent   ::type_id::create("dma_axi_agt",    this);
    irq_mon        = irq_monitor     ::type_id::create("irq_mon",        this);

    sb    = coproc_dma_scoreboard::type_id::create("sb",    this);
    cov   = coproc_dma_coverage  ::type_id::create("cov",   this);
    probe = coproc_dma_probe     ::type_id::create("probe", this);
    vsqr  = coproc_dma_vsqr      ::type_id::create("vsqr",  this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // ap_coproc_cfg, ap_mem, ap_dma_cfg, ap_axi, ap_irq -> scoreboard
    coproc_cfg_agt.ap.connect(sb.ccfg_imp);
    dma_mem_agt.ap.connect(sb.mem_imp);
    dma_cfg_agt.ap.connect(sb.dcfg_imp);
    dma_axi_agt.ap.connect(sb.axi_imp);
    irq_mon.ap.connect(sb.irq_imp);
    // scoreboard -> cobertura (operacoes reconstruidas a partir dos monitores)
    sb.ap_op.connect(cov.analysis_export);
    // sondas de sincronismo das sequences
    irq_mon.ap.connect(probe.irq_imp);
    dma_mem_agt.ap.connect(probe.mem_imp);

    vsqr.coproc_cfg_sqr = coproc_cfg_agt.sqr;
    vsqr.env            = this;
    vsqr.n              = n;
    vsqr.clk_ns         = clk_ns;
  endfunction

  // ------------------------------------------------------------------ adaptadores do dma_mem_agent
  // (unico ponto de acoplamento com a API do agente de memoria do dma_env)
  function void mem_write_word(bit [31:0] addr, bit [31:0] data);
    dma_mem_agt.write_word(addr, data);
  endfunction

  function bit [31:0] mem_read_word(bit [31:0] addr);
    return dma_mem_agt.read_word(addr);
  endfunction

  // en=1: injeta ciclos de mem_ready_i=0 (ate max_cycles por acesso) nas leituras e escritas do DMA
  function void set_mem_stall(bit en, int unsigned max_cycles);
    dma_mem_agt.set_stall(en, max_cycles);
  endfunction
endclass
