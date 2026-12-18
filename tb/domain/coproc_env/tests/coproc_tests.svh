// -----------------------------------------------------------------------------
// coproc_tests.svh - classe base e os 8 testes da especificacao (secao 8):
//   1. coproc_sanity_test           5. coproc_back_to_back_test
//   2. coproc_signed_corners_test   6. coproc_axi_stress_test
//   3. coproc_round_vs_trunc_test   7. coproc_error_and_rst_test
//   4. coproc_irq_timing_test       8. coproc_random_test
// Selecao: +UVM_TESTNAME=<teste>. Veredito no log: TEST PASS / TEST FAIL (...).
// -----------------------------------------------------------------------------
class coproc_base_test extends uvm_test;
  `uvm_component_utils(coproc_base_test)

  coproc_env   env;
  int unsigned num_ops = 12;

  function new(string name = "coproc_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'($value$plusargs("NUM_OPS=%d", num_ops));
    uvm_config_db#(uvm_active_passive_enum)::set(this, "env.coproc_cfg_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "env.dma_emu_agt",    "is_active", UVM_ACTIVE);
    env = coproc_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.set_timeout(50_000_000ns, 0);
    if (uvm_top.get_report_verbosity_level() >= UVM_MEDIUM) uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "cenario coproc_env");
    @(posedge env.sb.vif.rst_n_i);
    repeat (3) @(posedge env.sb.vif.clk_i);
    run_scenario();
    repeat (20) @(posedge env.sb.vif.clk_i);   // drena monitores e prazos do scoreboard
    phase.drop_objection(this, "cenario concluido");
  endtask

  virtual task run_scenario();
  endtask

  // Uma multiplicacao completa com os botoes mais usados
  task op(matrix_mode_e mode, bit irq_en = 1, int unsigned hold = 0, bit read_regs = 0,
          output coproc_matrix_vseq vs);
    vs = coproc_matrix_vseq::type_id::create("op");
    vs.mode = mode; vs.irq_en = irq_en; vs.hold_cycles = hold; vs.read_regs = read_regs;
    vs.start(env.vsqr);
  endtask

  task run_op(matrix_mode_e mode, bit irq_en = 1, int unsigned hold = 0, bit read_regs = 0);
    coproc_matrix_vseq vs;
    op(mode, irq_en, hold, read_regs, vs);
  endtask

  task soft_rst_op(coproc_env_phase_e ph, int unsigned delay = 0);
    coproc_matrix_vseq vs = coproc_matrix_vseq::type_id::create("soft_rst_op");
    vs.mode = MX_SIGNED; vs.irq_en = $urandom_range(1, 0);
    vs.soft_rst_at = int'(ph); vs.soft_rst_delay = delay;
    vs.start(env.vsqr);
  endtask

  task dma_err_op(int phase_id, int unsigned after_words);
    coproc_matrix_vseq vs = coproc_matrix_vseq::type_id::create("dma_err_op");
    env.dma_emu_agt.cfg.err_phase       = phase_id;
    env.dma_emu_agt.cfg.err_after_words = after_words;
    vs.mode = MX_SIGNED; vs.irq_en = 1; vs.expect_dma_err = 1;
    vs.start(env.vsqr);
    env.dma_emu_agt.cfg.err_phase = -1;
  endtask

  task start_busy_op(coproc_env_phase_e ph, bit irq_en = 1);
    coproc_matrix_vseq vs = coproc_matrix_vseq::type_id::create("start_busy_op");
    vs.mode = MX_SIGNED; vs.irq_en = irq_en; vs.start_busy_at = int'(ph);
    vs.start(env.vsqr);
  endtask

  function matrix_mode_e any_mode();
    return matrix_mode_e'($urandom_range(int'(MX_GUARD_BIT), 0));
  endfunction

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int ne = rs.get_severity_count(UVM_ERROR);
    int nf = rs.get_severity_count(UVM_FATAL);
    super.report_phase(phase);
    if (ne == 0 && nf == 0)
      `uvm_info("TEST_RESULT", $sformatf("TEST PASS [%s] (UVM_ERROR=0 UVM_FATAL=0)", get_type_name()), UVM_NONE)
    else
      `uvm_info("TEST_RESULT", $sformatf("TEST FAIL [%s] (UVM_ERROR=%0d UVM_FATAL=%0d)", get_type_name(), ne, nf), UVM_NONE)
  endfunction
endclass

// 1. Matriz identidade e valores pequenos, IRQ_EN = 1, leitura de DIM_M/N/K
class coproc_sanity_test extends coproc_base_test;
  `uvm_component_utils(coproc_sanity_test)
  function new(string name = "coproc_sanity_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    run_op(MX_IDENTITY,  1, 0, 1);
    run_op(MX_SMALL_POS, 1, 0, 1);
  endtask
endclass

// 2. Negativos, sinais alternados, matriz nula, +1/-1, MAX_POS e MIN_NEG
class coproc_signed_corners_test extends coproc_base_test;
  `uvm_component_utils(coproc_signed_corners_test)
  function new(string name = "coproc_signed_corners_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    run_op(MX_CORNERS,     1);
    run_op(MX_CORNERS,     0);
    run_op(MX_ZERO,        1);
    run_op(MX_ALT_SIGN,    1);
    run_op(MX_SIGNED,      0);
    run_op(MX_FULL_RANDOM, 1);
    run_op(MX_CORNERS,     1);
  endtask
endclass

// 3. Bit de guarda = 1 com SHIFT_BITS > 0 (rodar com ROUND_MODE = 0 e 1)
class coproc_round_vs_trunc_test extends coproc_base_test;
  `uvm_component_utils(coproc_round_vs_trunc_test)
  function new(string name = "coproc_round_vs_trunc_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    if (env.sb.shift_bits == 0)
      `uvm_warning("ROUND", "SHIFT_BITS = 0: nao ha bit de guarda; rode com SHIFT_BITS > 0 (run.sh -s <n>) para ROUND_MODE 0 e 1")
    repeat (4) run_op(MX_GUARD_BIT, 1);
    run_op(MX_FULL_RANDOM, 1);
    run_op(MX_SIGNED, 0);
  endtask
endclass

// 4. IRQ_EN = 1 (sobe so apos DMA_C, fica alto, cai no W1C) e IRQ_EN = 0 (polling, sem irq)
class coproc_irq_timing_test extends coproc_base_test;
  `uvm_component_utils(coproc_irq_timing_test)
  function new(string name = "coproc_irq_timing_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    run_op(MX_SIGNED, 1, 0);
    run_op(MX_SIGNED, 1, 25);          // irq_o mantido em 1 por 25 ciclos antes do W1C
    run_op(MX_SIGNED, 0, 0);           // polling: STATUS.DONE sobe, irq_o fica em 0
    repeat (50) @(posedge env.sb.vif.clk_i);
    run_op(MX_SIGNED, 0, 10);
    run_op(MX_SMALL_POS, 1, 3);
  endtask
endclass

// 5. Varias multiplicacoes seguidas sem reset global (acumuladores e ponteiros limpos)
class coproc_back_to_back_test extends coproc_base_test;
  `uvm_component_utils(coproc_back_to_back_test)
  function new(string name = "coproc_back_to_back_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    matrix_mode_e seq_modes[8] = '{MX_FULL_RANDOM, MX_ZERO, MX_FULL_RANDOM, MX_IDENTITY,
                                   MX_CORNERS, MX_SIGNED, MX_ALT_SIGN, MX_FULL_RANDOM};
    foreach (seq_modes[i]) run_op(seq_modes[i], i % 2, $urandom_range(5, 0));
  endtask
endclass

// 6. Wait states em dma_cfg_ready, intervalos e atrasos AXI, acessos AXI invalidos (SLVERR)
class coproc_axi_stress_test extends coproc_base_test;
  `uvm_component_utils(coproc_axi_stress_test)
  function new(string name = "coproc_axi_stress_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    env.dma_emu_agt.cfg.set_stress();
    `uvm_info("STRESS", env.dma_emu_agt.cfg.convert2string(), UVM_LOW)
    repeat (num_ops > 8 ? 8 : num_ops) run_op(any_mode(), $urandom_range(1, 0), $urandom_range(4, 0));
    env.dma_emu_agt.cfg.set_quiet();
    run_op(MX_SIGNED, 1);
  endtask
endclass

// 7. START com BUSY, erro do DMA emulado em cada fase e SOFT_RST em cada fase, com recuperacao
class coproc_error_and_rst_test extends coproc_base_test;
  `uvm_component_utils(coproc_error_and_rst_test)
  function new(string name = "coproc_error_and_rst_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    int unsigned nn = env.sb.n * env.sb.n;
    start_busy_op(CP_PH_A, 1);
    start_busy_op(CP_PH_COMPUTE, 0);
    run_op(MX_SIGNED, 1);
    for (int p = 0; p < 3; p++) begin
      dma_err_op(p, $urandom_range(nn - 1, 0));
      run_op(MX_SIGNED, 1);
    end
    soft_rst_op(CP_PH_IDLE);
    soft_rst_op(CP_PH_A, $urandom_range(nn, 0));
    run_op(MX_SIGNED, 1);
    soft_rst_op(CP_PH_B, $urandom_range(nn, 0));
    run_op(MX_SIGNED, 0);
    soft_rst_op(CP_PH_COMPUTE, 2);
    run_op(MX_SIGNED, 1);
    soft_rst_op(CP_PH_C, $urandom_range(nn, 0));
    run_op(MX_SIGNED, 1);
    env.dma_emu_agt.cfg.set_stress();          // SOFT_RST com stalls no DMA emulado
    soft_rst_op(CP_PH_A, $urandom_range(nn, 0));
    soft_rst_op(CP_PH_C, $urandom_range(nn, 0));
    env.dma_emu_agt.cfg.set_quiet();
    run_op(MX_FULL_RANDOM, 1);
  endtask
endclass

// 8. Constrained-random: modos, IRQ_EN, botoes do DMA emulado, SOFT_RST, START com BUSY e erros
class coproc_random_test extends coproc_base_test;
  `uvm_component_utils(coproc_random_test)
  function new(string name = "coproc_random_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    int unsigned nn = env.sb.n * env.sb.n;
    for (int i = 0; i < num_ops; i++) begin
      int unsigned r = $urandom_range(99, 0);
      if ($urandom_range(1, 0)) env.dma_emu_agt.cfg.set_stress(); else env.dma_emu_agt.cfg.set_quiet();
      if (r < 10)       soft_rst_op(coproc_env_phase_e'($urandom_range(int'(CP_PH_C), int'(CP_PH_IDLE))),
                                    $urandom_range(nn, 0) / ($urandom_range(1, 0) ? 1 : 8));
      else if (r < 15)  start_busy_op(coproc_env_phase_e'($urandom_range(int'(CP_PH_C), int'(CP_PH_A))), $urandom_range(1, 0));
      else if (r < 20)  dma_err_op($urandom_range(2, 0), $urandom_range(nn - 1, 0));
      else              run_op(any_mode(), $urandom_range(1, 0), $urandom_range(6, 0));
    end
    env.dma_emu_agt.cfg.set_quiet();
    run_op(MX_SIGNED, 1);
  endtask
endclass
