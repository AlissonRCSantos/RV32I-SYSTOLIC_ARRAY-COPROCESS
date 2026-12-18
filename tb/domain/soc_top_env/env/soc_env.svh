// -----------------------------------------------------------------------------
// soc_env - ambiente UVM do top-level soc_top (Spec secao 5).
//   * mem_agt   (UVM_ACTIVE: sequencer + driver backdoor + monitor passivo)
//   * bus_agt   (UVM_PASSIVE: monitor passivo de barramento / autonomia DMA)
//   * ref_model (soc_ref_model via DPI-C / Python ou SV nativo)
//   * sb        (soc_scoreboard elemento-a-elemento)
//   * cov       (soc_coverage, uvm_subscriber)
// -----------------------------------------------------------------------------
class soc_env extends uvm_env;
  `uvm_component_utils(soc_env)

  soc_mem_agent  mem_agt;
  soc_bus_agent  bus_agt;
  soc_ref_model  ref_model;
  soc_scoreboard sb;
  soc_coverage   cov;

  int unsigned   array_size = 4;
  real           clk_ns     = 10.0;

  function new(string name = "soc_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'(uvm_config_db#(int unsigned)::get(this, "", "ARRAY_SIZE", array_size));
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));

    mem_agt   = soc_mem_agent ::type_id::create("mem_agt",   this);
    bus_agt   = soc_bus_agent ::type_id::create("bus_agt",   this);
    ref_model = soc_ref_model ::type_id::create("ref_model", this);
    sb        = soc_scoreboard::type_id::create("sb",        this);
    cov       = soc_coverage  ::type_id::create("cov",       this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // Conexoes TLM (Spec secao 5): Monitor -> RefModel, Scoreboard e Cobertura
    mem_agt.ap.connect(ref_model.in_imp);
    mem_agt.ap.connect(sb.obs_imp);
    mem_agt.ap.connect(cov.analysis_export);

    // Reference Model -> Scoreboard
    ref_model.ap.connect(sb.exp_imp);

    // Monitor Passivo de Barramento -> Scoreboard e Cobertura
    bus_agt.ap.connect(sb.bus_imp);
    bus_agt.ap.connect(cov.bus_imp);
  endfunction
endclass
