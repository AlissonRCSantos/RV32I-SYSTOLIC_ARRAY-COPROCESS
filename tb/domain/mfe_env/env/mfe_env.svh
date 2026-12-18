// -----------------------------------------------------------------------------
// mfe_env - ambiente UVM do subsistema memory_front_end (Spec secao 3).
//   Agentes (todos UVM_ACTIVE no mfe_env isolado; configuraveis para UVM_PASSIVE
//   via config_db quando reutilizados no soc_top_env):
//     * core_dmem_agt  (Mestre)
//     * coproc_cfg_agt (Escravo Reativo MMIO)
//     * dma_cfg_agt    (Mestre)
//     * dma_axi_agt    (Escravo Reativo AXI4-Lite)
//     * ram_dp_agt     (Escravo Reativo Dual-Port RAM 64 KB)
//   Componentes de analise e coordenacao:
//     * sb    (mfe_scoreboard + Golden Model DPI-C/Python)
//     * cov   (mfe_coverage, uvm_subscriber ligado a sb.ap_cov)
//     * probe (mfe_probe, sincronismo TLM das virtual sequences)
//     * vsqr  (mfe_vsqr, virtual sequencer)
// -----------------------------------------------------------------------------
class mfe_env extends uvm_env;
  `uvm_component_utils(mfe_env)

  core_dmem_agent         core_dmem_agt;
  coproc_cfg_slave_agent  coproc_cfg_agt;
  dma_cfg_agent           dma_cfg_agt;
  dma_axi_slave_agent     dma_axi_agt;
  ram_dp_agent            ram_dp_agt;

  mfe_scoreboard          sb;
  mfe_coverage            cov;
  mfe_probe               probe;
  mfe_vsqr                vsqr;

  real                    clk_ns = 10.0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    uvm_active_passive_enum ia;
    super.build_phase(phase);
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));

    // Define UVM_ACTIVE por padrao (sem sobrescrever caso o topo tenha forcado UVM_PASSIVE)
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "core_dmem_agt",  "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "core_dmem_agt",  "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "coproc_cfg_agt", "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "coproc_cfg_agt", "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "dma_cfg_agt",    "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_cfg_agt",    "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "dma_axi_agt",    "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_axi_agt",    "is_active", UVM_ACTIVE);
    if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "ram_dp_agt",     "is_active", ia))
      uvm_config_db#(uvm_active_passive_enum)::set(this, "ram_dp_agt",     "is_active", UVM_ACTIVE);

    if ($test$plusargs("MFE_INJECT_ERR")) begin
      ram_dp_agent_cfg rcfg = ram_dp_agent_cfg::type_id::create("rcfg");
      rcfg.inject_err = 1'b1;
      uvm_config_db#(ram_dp_agent_cfg)::set(this, "ram_dp_agt", "cfg", rcfg);
    end

    core_dmem_agt  = core_dmem_agent       ::type_id::create("core_dmem_agt",  this);
    coproc_cfg_agt = coproc_cfg_slave_agent::type_id::create("coproc_cfg_agt", this);
    dma_cfg_agt    = dma_cfg_agent         ::type_id::create("dma_cfg_agt",    this);
    dma_axi_agt    = dma_axi_slave_agent   ::type_id::create("dma_axi_agt",    this);
    ram_dp_agt     = ram_dp_agent          ::type_id::create("ram_dp_agt",     this);

    sb    = mfe_scoreboard::type_id::create("sb",    this);
    cov   = mfe_coverage  ::type_id::create("cov",   this);
    probe = mfe_probe     ::type_id::create("probe", this);
    vsqr  = mfe_vsqr      ::type_id::create("vsqr",  this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // Conexoes TLM: todos os monitores -> scoreboard
    core_dmem_agt.ap.connect(sb.core_imp);
    ram_dp_agt.ap_ram_a.connect(sb.ram_a_imp);
    ram_dp_agt.ap_ram_b.connect(sb.ram_b_imp);
    coproc_cfg_agt.ap.connect(sb.ccfg_imp);
    dma_cfg_agt.ap.connect(sb.dcfg_imp);
    dma_axi_agt.ap.connect(sb.axi_imp);

    // Scoreboard -> cobertura funcional (subscriber)
    sb.ap_cov.connect(cov.analysis_export);

    // Sondas TLM para sincronizacao das virtual sequences
    dma_axi_agt.ap.connect(probe.axi_imp);
    ram_dp_agt.ap_ram_b.connect(probe.ramb_imp);

    // Virtual sequencer
    vsqr.core_sqr    = core_dmem_agt.sqr;
    vsqr.dma_cfg_sqr = dma_cfg_agt.sqr;
    vsqr.probe       = probe;
    vsqr.env         = this;
  endfunction

  // Helpers de configuracao dos escravos reativos
  function void set_coproc_wait_states(int unsigned min_ws, int unsigned max_ws);
    coproc_cfg_agt.set_wait_states(min_ws, max_ws);
  endfunction

  function void set_axi_backpressure(int unsigned max_ws);
    dma_axi_agt.set_backpressure(max_ws);
  endfunction

  function void set_axi_resp(logic [1:0] bresp, logic [1:0] rresp);
    dma_axi_agt.set_resp(bresp, rresp);
  endfunction

  function void axi_write_word(bit [31:0] addr, bit [31:0] data);
    dma_axi_agt.write_word(addr, data);
  endfunction

  function bit [31:0] axi_read_word(bit [31:0] addr);
    return dma_axi_agt.read_word(addr);
  endfunction

  function void preload_ram_word(bit [31:0] addr, bit [31:0] data);
    ram_dp_agt.write_word(addr, data);
    sb.preload_ram_word(addr, data);
  endfunction
endclass
