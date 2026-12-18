// -----------------------------------------------------------------------------
// soc_coverage - cobertura funcional do soc_top_env (Spec secao 7.2).
// Amostra exclusivamente transacoes publicadas pelos monitores passivos via TLM.
// -----------------------------------------------------------------------------
class soc_coverage extends uvm_subscriber #(soc_op_item);
  `uvm_component_utils(soc_coverage)

  uvm_analysis_imp_bus #(soc_bus_event, soc_coverage) bus_imp;

  bit              cov_en = 1'b1;

  // Variaveis amostradas da operacao
  int unsigned     s_n;
  soc_layout_e     s_layout;
  bit              s_use_irq;
  int unsigned     s_latency;
  bit              s_has_zero;
  bit              s_has_neg;
  bit              s_has_pos;
  bit              s_has_min_int32;

  // Variaveis amostradas do barramento
  bit              s_dma_autonomy;
  int unsigned     s_ww_stalls;

  covergroup cg_soc_ops;
    option.per_instance = 1;
    cp_array_size: coverpoint s_n {
      bins n2 = {2};
      bins n4 = {4};
      bins n8 = {8};
    }
    cp_layout: coverpoint s_layout {
      bins disjoint   = {SOC_LAYOUT_DISJOINT};
      bins inplace_ca = {SOC_LAYOUT_INPLACE_CA};
      bins inplace_cb = {SOC_LAYOUT_INPLACE_CB};
      bins ram_low    = {SOC_LAYOUT_RAM_LOW};
      bins ram_high   = {SOC_LAYOUT_RAM_HIGH};
    }
    cp_sync_mode: coverpoint s_use_irq {
      bins polling = {1'b0};
      bins irq_isr = {1'b1};
    }
    cp_latency: coverpoint s_latency {
      bins lat_short = {[1 : 250]};
      bins lat_mid   = {[251 : 700]};
      bins lat_long  = {[701 : 5000]};
    }
    cx_layout_sync: cross cp_layout, cp_sync_mode;
  endgroup

  covergroup cg_soc_data;
    option.per_instance = 1;
    cp_zero:      coverpoint s_has_zero      { bins yes = {1}; bins no = {0}; }
    cp_neg:       coverpoint s_has_neg       { bins yes = {1}; bins no = {0}; }
    cp_pos:       coverpoint s_has_pos       { bins yes = {1}; bins no = {0}; }
    cp_min_int32: coverpoint s_has_min_int32 { bins yes = {1}; bins no = {0}; }
  endgroup

  covergroup cg_soc_bus;
    option.per_instance = 1;
    cp_dma_autonomy: coverpoint s_dma_autonomy { bins ok = {1'b1}; }
    cp_ww_stalls:    coverpoint s_ww_stalls    { bins none = {0}; bins some = {[1:$]}; }
  endgroup

  function new(string name = "soc_coverage", uvm_component parent = null);
    super.new(name, parent);
    bus_imp = new("bus_imp", this);
    cg_soc_ops  = new();
    cg_soc_data = new();
    cg_soc_bus  = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if ($test$plusargs("COV_DISABLE")) cov_en = 1'b0;
  endfunction

  function void write(soc_op_item t);
    if (!cov_en) return;
    s_n        = t.n;
    s_layout   = t.layout;
    s_use_irq  = t.use_irq;
    s_latency  = t.latency_cycles;

    s_has_zero      = 1'b0;
    s_has_neg       = 1'b0;
    s_has_pos       = 1'b0;
    s_has_min_int32 = 1'b0;
    for (int unsigned i = 0; i < t.n * t.n; i++) begin
      int signed v = signed'(t.mat_c[i]);
      if (v == 0)               s_has_zero = 1'b1;
      if (v < 0)                s_has_neg  = 1'b1;
      if (v > 0)                s_has_pos  = 1'b1;
      if (t.mat_c[i] == 32'h8000_0000) s_has_min_int32 = 1'b1;
    end

    cg_soc_ops.sample();
    cg_soc_data.sample();
  endfunction

  function void write_bus(soc_bus_event ev);
    if (!cov_en) return;
    s_dma_autonomy = ev.dma_autonomy_ok;
    s_ww_stalls    = ev.ww_stalls;
    cg_soc_bus.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (cov_en) begin
      `uvm_info("SOC_COV", $sformatf(
        "Cobertura Funcional: ops=%.1f%% data=%.1f%% bus=%.1f%%",
        cg_soc_ops.get_inst_coverage(),
        cg_soc_data.get_inst_coverage(),
        cg_soc_bus.get_inst_coverage()), UVM_LOW)
    end
  endfunction
endclass
