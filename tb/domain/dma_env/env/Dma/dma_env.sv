class dma_env extends uvm_env;
  `uvm_component_utils(dma_env)

  dma_cfg_agent  cfg_agt;
  dma_mem_agent  mem_agt;
  dma_axi_agent  axi_agt;
  dma_scoreboard sb;
  dma_coverage   cov;

  function new(string name = "dma_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg_agt = dma_cfg_agent::type_id::create("cfg_agt", this);
    mem_agt = dma_mem_agent::type_id::create("mem_agt", this);
    axi_agt = dma_axi_agent::type_id::create("axi_agt", this);
    sb      = dma_scoreboard::type_id::create("sb", this);
    cov     = dma_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    cfg_agt.ap.connect(sb.cfg_imp);
    mem_agt.ap.connect(sb.mem_imp);
    axi_agt.ap.connect(sb.axi_imp);

    cfg_agt.ap.connect(cov.cfg_imp);
    mem_agt.ap.connect(cov.mem_imp);
    axi_agt.ap.connect(cov.axi_imp);
  endfunction
endclass
