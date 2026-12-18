// -----------------------------------------------------------------------------
// soc_mem_monitor - monitor passivo (nunca consulta driver nem sequence).
//   1. Detecta liberacao do reset com PARAM_MAGIC presente na DMEM.
//   2. Le os enderecos, modo (IRQ/Polling) e matrizes A e B diretamente da DMEM
//      antes da execucao do DMA (essencial para operacoes in-place).
//   3. Aguarda FLAG_END == 0x600D (com watchdog), mede latencia em ciclos, coleta C,
//      sentinela e flags da DMEM, e publica via uvm_analysis_port.
// -----------------------------------------------------------------------------
class soc_mem_monitor extends uvm_monitor;
  `uvm_component_utils(soc_mem_monitor)

  soc_mem_cfg                  cfg;
  virtual soc_mem_if           vif;
  uvm_analysis_port #(soc_op_item) ap;

  longint unsigned op_counter = 0;

  function new(string name = "soc_mem_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(soc_mem_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("SOC_MON_CFG", "soc_mem_cfg nao encontrado no config_db")
    vif = cfg.vif;
    if (vif == null)
      `uvm_fatal("SOC_MON_VIF", "virtual soc_mem_if nulo em soc_mem_monitor")
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      // Aguarda reset ser liberado com um bloco de parametros valido
      do begin
        @(posedge vif.clk_i);
      end while (vif.rst_n_i !== 1'b1 || vif.read_dmem_word(SOC_ADDR_PARAM_MAGIC) !== SOC_PARAM_MAGIC_VAL);

      observe_one_op();

      // Aguarda proxima borda de reset para iniciar a proxima operacao
      while (vif.rst_n_i === 1'b1) begin
        @(posedge vif.clk_i);
      end
    end
  endtask

  task observe_one_op();
    soc_op_item  obs;
    int unsigned n;
    int unsigned cyc;
    int          t_start;
    int          t_done;
    bit          irq_prev;
    bit          started;
    bit [31:0]   sent_addr;

    bit [31:0]   tmp_irq;
    op_counter++;
    n = cfg.array_size;

    obs = soc_op_item::type_id::create($sformatf("obs_op_%0d", op_counter));
    obs.op_id      = op_counter;
    obs.n          = n;
    obs.round_mode = cfg.round_mode;
    obs.shift_bits = cfg.shift_bits;
    obs.addr_a     = vif.read_dmem_word(SOC_ADDR_PARAM_A);
    obs.addr_b     = vif.read_dmem_word(SOC_ADDR_PARAM_B);
    obs.addr_c     = vif.read_dmem_word(SOC_ADDR_PARAM_C);
    tmp_irq        = vif.read_dmem_word(SOC_ADDR_PARAM_IRQ);
    obs.use_irq    = tmp_irq[0];

    // Classifica o layout exclusivamente pelos enderecos observados na DMEM
    if (obs.addr_c == obs.addr_a)
      obs.layout = SOC_LAYOUT_INPLACE_CA;
    else if (obs.addr_c == obs.addr_b)
      obs.layout = SOC_LAYOUT_INPLACE_CB;
    else if (obs.addr_a < 32'h0000_2000 && obs.addr_b < 32'h0000_2000 && obs.addr_c < 32'h0000_2000)
      obs.layout = SOC_LAYOUT_RAM_LOW;
    else if (obs.addr_a >= 32'h0000_C000 && obs.addr_b >= 32'h0000_C000 && obs.addr_c >= 32'h0000_C000)
      obs.layout = SOC_LAYOUT_RAM_HIGH;
    else
      obs.layout = SOC_LAYOUT_DISJOINT;

    // Captura A e B da memoria do DUT antes de qualquer escrita de C
    for (int unsigned i = 0; i < n * n; i++) begin
      obs.mat_a[i] = signed'(vif.read_dmem_word(obs.addr_a + 4 * i));
      obs.mat_b[i] = signed'(vif.read_dmem_word(obs.addr_b + 4 * i));
    end

    cyc               = 0;
    t_start           = -1;
    t_done            = -1;
    started           = 1'b0;
    irq_prev          = (vif.irq_obs === 1'b1);
    obs.irq_edges     = 0;
    obs.addr_err_seen = 1'b0;
    obs.timed_out     = 1'b0;

    while (vif.rst_n_i === 1'b1 &&
           vif.read_dmem_word(SOC_ADDR_FLAG_END) !== 32'h0000_600D &&
           cyc < cfg.watchdog_cycles) begin
      @(posedge vif.clk_i);
      cyc++;
      if (vif.coproc_start_obs === 1'b1 && !started) begin
        started = 1'b1;
        t_start = cyc;
      end
      if ((vif.irq_obs === 1'b1) && !irq_prev) begin
        obs.irq_edges++;
        if (t_done < 0) t_done = cyc;
      end
      irq_prev = (vif.irq_obs === 1'b1);
      if (vif.addr_err_obs === 1'b1) obs.addr_err_seen = 1'b1;
    end

    // Mais 1 ciclo para garantir visibilidade caso injetor de erro ou ultima escrita ocorra na borda
    @(posedge vif.clk_i);

    obs.flag_end          = vif.read_dmem_word(SOC_ADDR_FLAG_END);
    obs.flag_mode_done    = vif.read_dmem_word(SOC_ADDR_FLAG_MODE);
    obs.status_after_done = vif.read_dmem_word(SOC_ADDR_OBS_STATUS);
    obs.obs_dim           = vif.read_dmem_word(SOC_ADDR_OBS_DIM);
    obs.total_cycles      = cyc;

    if (t_start >= 0 && t_done > t_start)
      obs.latency_cycles = t_done - t_start;
    else if (t_start >= 0)
      obs.latency_cycles = cyc - t_start;
    else
      obs.latency_cycles = cyc;

    if (obs.flag_end !== 32'h0000_600D) begin
      obs.timed_out = 1'b1;
      `uvm_error("SOC_MON_TIMEOUT", $sformatf(
        "Timeout na op#%0d apos %0d ciclos (FLAG_END=0x%08h)",
        op_counter, cyc, obs.flag_end))
    end

    for (int unsigned i = 0; i < n * n; i++) begin
      obs.mat_c[i] = vif.read_dmem_word(obs.addr_c + 4 * i);
    end

    sent_addr = obs.addr_c + 4 * n * n;
    obs.check_sentinel = ((sent_addr < obs.addr_a || sent_addr >= obs.addr_a + 4 * n * n) &&
                          (sent_addr < obs.addr_b || sent_addr >= obs.addr_b + 4 * n * n));
    obs.sentinel_obs = vif.read_dmem_word(sent_addr);

    ap.write(obs);
  endtask
endclass
