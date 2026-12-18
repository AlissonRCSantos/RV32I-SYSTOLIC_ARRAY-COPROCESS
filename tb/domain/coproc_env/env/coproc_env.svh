// -----------------------------------------------------------------------------
// coproc_env - ambiente do systolic_coprocessor isolado (spec secao 3).
//   coproc_cfg_agt (ativo/passivo) -> ap -----------> sb.imp_coproc_cfg
//   dma_emu_agt (reativo)          -> ap_dma_cfg ---> sb.imp_dma_cfg
//                                  -> ap_axi -------> sb.imp_axi
//   irq_mon                        -> ap -----------> sb.imp_irq
//   sb.ap_cov ---------------------------------------> cov
// Nomes de instancia seguem o CONTRACT.md (coproc_cfg_agt, irq_mon).
// -----------------------------------------------------------------------------
class coproc_env extends uvm_env;
  `uvm_component_utils(coproc_env)

  coproc_cfg_agent   coproc_cfg_agt;
  dma_emu_agent      dma_emu_agt;
  irq_monitor        irq_mon;
  coproc_scoreboard  sb;
  coproc_cov_collect cov;
  coproc_vsqr        vsqr;
  real               clk_ns = 10.0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));
    coproc_cfg_agt = coproc_cfg_agent  ::type_id::create("coproc_cfg_agt", this);
    dma_emu_agt    = dma_emu_agent     ::type_id::create("dma_emu_agt", this);
    irq_mon        = irq_monitor       ::type_id::create("irq_mon", this);
    sb             = coproc_scoreboard ::type_id::create("sb", this);
    cov            = coproc_cov_collect::type_id::create("cov", this);
    vsqr           = coproc_vsqr       ::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    coproc_cfg_agt.ap.connect(sb.imp_coproc_cfg);
    dma_emu_agt.ap_dma_cfg.connect(sb.imp_dma_cfg);
    dma_emu_agt.ap_axi.connect(sb.imp_axi);
    irq_mon.ap.connect(sb.imp_irq);
    sb.ap_cov.connect(cov.analysis_export);
    vsqr.cfg_sqr = coproc_cfg_agt.sqr;
    vsqr.sb      = sb;
    vsqr.dma     = dma_emu_agt;
    vsqr.vif     = sb.vif;
  endfunction
endclass
