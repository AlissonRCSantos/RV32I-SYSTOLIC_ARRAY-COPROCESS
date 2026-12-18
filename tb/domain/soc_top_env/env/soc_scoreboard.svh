// -----------------------------------------------------------------------------
// soc_scoreboard - verificador automatico elemento-a-elemento (Spec secao 7.1).
//   * Compara C_obs[i][j] vs C_exp[i][j] vindos por TLM (monitor e reference model).
//   * Verifica flags do firmware (0x600D, STATUS=0, DIM_M, modo IRQ vs Polling),
//     sentinela 0xDEADBEEF e autonomia do DMA reportada pelo monitor de barramento.
//   * Reporta pendencias no check_phase e resumo final no report_phase.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_obs)
`uvm_analysis_imp_decl(_exp)
`uvm_analysis_imp_decl(_bus)

class soc_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(soc_scoreboard)

  uvm_analysis_imp_obs #(soc_op_item,   soc_scoreboard) obs_imp;
  uvm_analysis_imp_exp #(soc_op_item,   soc_scoreboard) exp_imp;
  uvm_analysis_imp_bus #(soc_bus_event, soc_scoreboard) bus_imp;

  soc_op_item   obs_q[$];
  soc_op_item   exp_q[$];
  soc_bus_event bus_q[$];

  int unsigned cnt_ops          = 0;
  int unsigned cnt_elem_checks  = 0;
  int unsigned cnt_errors       = 0;
  int unsigned lat_min          = 32'hFFFF_FFFF;
  int unsigned lat_max          = 0;
  longint unsigned lat_sum      = 0;

  function new(string name = "soc_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    obs_imp = new("obs_imp", this);
    exp_imp = new("exp_imp", this);
    bus_imp = new("bus_imp", this);
  endfunction

  function void sb_err(string id, string msg);
    cnt_errors++;
    `uvm_error(id, msg)
  endfunction

  function void write_obs(soc_op_item t);
    obs_q.push_back(t);
    try_compare();
  endfunction

  function void write_exp(soc_op_item t);
    exp_q.push_back(t);
    try_compare();
  endfunction

  function void write_bus(soc_bus_event ev);
    bus_q.push_back(ev);
    try_compare();
  endfunction

  function void try_compare();
    soc_op_item   obs, exp;
    soc_bus_event bus;
    int unsigned  n;
    bit [31:0]    exp_mode_flag;
    int unsigned  op_errs;

    while (obs_q.size() > 0 && exp_q.size() > 0 && bus_q.size() > 0) begin
      obs = obs_q.pop_front();
      exp = exp_q.pop_front();
      bus = bus_q.pop_front();
      n   = obs.n;
      cnt_ops++;
      op_errs = 0;

      if (obs.latency_cycles < lat_min) lat_min = obs.latency_cycles;
      if (obs.latency_cycles > lat_max) lat_max = obs.latency_cycles;
      lat_sum += obs.latency_cycles;

      if (obs.timed_out || obs.flag_end !== 32'h0000_600D) begin
        op_errs++;
        sb_err("SOC_SB_FW", $sformatf(
          "op#%0d nao concluiu firmware (timed_out=%0b FLAG_END=0x%08h)",
          obs.op_id, obs.timed_out, obs.flag_end));
      end

      if (obs.obs_dim !== n) begin
        op_errs++;
        sb_err("SOC_SB_DIM", $sformatf(
          "op#%0d DIM_M divergente: obtido=%0d esperado=%0d",
          obs.op_id, obs.obs_dim, n));
      end

      if (obs.status_after_done !== 32'h0) begin
        op_errs++;
        sb_err("SOC_SB_STAT", $sformatf(
          "op#%0d STATUS nao limpo apos conclusao: 0x%08h",
          obs.op_id, obs.status_after_done));
      end

      exp_mode_flag = obs.use_irq ? 32'd2 : 32'd1;
      if (obs.flag_mode_done !== exp_mode_flag) begin
        op_errs++;
        sb_err("SOC_SB_MODE", $sformatf(
          "op#%0d FLAG_MODE_DONE=%0d, esperado=%0d (use_irq=%0b)",
          obs.op_id, obs.flag_mode_done, exp_mode_flag, obs.use_irq));
      end

      if (obs.use_irq && obs.irq_edges != 1) begin
        op_errs++;
        sb_err("SOC_SB_IRQ", $sformatf(
          "op#%0d esperava 1 borda de IRQ, observado=%0d",
          obs.op_id, obs.irq_edges));
      end else if (!obs.use_irq && obs.irq_edges != 0) begin
        op_errs++;
        sb_err("SOC_SB_IRQ", $sformatf(
          "op#%0d modo polling nao deve gerar IRQ, observado=%0d",
          obs.op_id, obs.irq_edges));
      end

      if (obs.addr_err_seen) begin
        op_errs++;
        sb_err("SOC_SB_AERR", $sformatf("op#%0d observou addr_err_o=1 durante execucao", obs.op_id));
      end

      if (obs.check_sentinel && obs.sentinel_obs !== 32'hDEAD_BEEF) begin
        op_errs++;
        sb_err("SOC_SB_SENT", $sformatf(
          "op#%0d sentinela corrompida apos C: obtido=0x%08h esperado=0xDEADBEEF",
          obs.op_id, obs.sentinel_obs));
      end

      // Comparacao elemento-a-elemento de C[i][j]
      for (int unsigned i = 0; i < n; i++) begin
        for (int unsigned j = 0; j < n; j++) begin
          bit [31:0] v_obs = obs.mat_c[i * n + j];
          bit [31:0] v_exp = exp.mat_c[i * n + j];
          cnt_elem_checks++;
          if (v_obs !== v_exp) begin
            op_errs++;
            sb_err("SOC_SB_DATA", $sformatf(
              "op#%0d divergencia em C[%0d][%0d]: esperado=0x%08h (%0d) obtido=0x%08h (%0d)",
              obs.op_id, i, j, v_exp, signed'(v_exp), v_obs, signed'(v_obs)));
          end
        end
      end

      // Verifica evento do monitor passivo de barramento (autonomia do DMA)
      if (!bus.dma_autonomy_ok) begin
        op_errs++;
        sb_err("SOC_SB_DMA_AUT", $sformatf(
          "op#%0d violacao de autonomia do DMA: %s",
          obs.op_id, bus.convert2string()));
      end
      if (bus.addr_err_count != 0) begin
        op_errs++;
        sb_err("SOC_SB_BUS_ERR", $sformatf(
          "op#%0d monitor de barramento registrou %0d erro(s) de endereco",
          obs.op_id, bus.addr_err_count));
      end

      if (op_errs == 0) begin
        `uvm_info("SOC_SB_PASS", $sformatf(
          "OK %s | %0d elementos conferidos", obs.convert2string(), n * n), UVM_MEDIUM)
      end
    end
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    try_compare();
    if (obs_q.size() != 0)
      sb_err("SOC_SB_PEND", $sformatf("Restaram %0d operacao(oes) observadas pendentes", obs_q.size()));
    if (exp_q.size() != 0)
      sb_err("SOC_SB_PEND", $sformatf("Restaram %0d operacao(oes) esperadas pendentes", exp_q.size()));
    if (bus_q.size() != 0)
      sb_err("SOC_SB_PEND", $sformatf("Restaram %0d evento(s) de barramento pendentes", bus_q.size()));
    if (cnt_ops == 0)
      sb_err("SOC_SB_EMPTY", "Nenhuma operacao foi comparada pelo scoreboard");
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned avg_lat;
    super.report_phase(phase);
    avg_lat = (cnt_ops > 0) ? int'(lat_sum / cnt_ops) : 0;
    if (cnt_ops == 0) lat_min = 0;
    `uvm_info("SOC_SB_SUMMARY", $sformatf(
      "Resumo SOC Scoreboard: ops=%0d checks_elementos=%0d erros=%0d | Latencia(ciclos): min=%0d med=%0d max=%0d",
      cnt_ops, cnt_elem_checks, cnt_errors, lat_min, avg_lat, lat_max), UVM_LOW)
  endfunction
endclass
