// -----------------------------------------------------------------------------
// Testes do coproc_dma_env. Selecao: +UVM_TESTNAME=<teste>. Parametros do DUT (ARRAY_SIZE,
// ROUND_MODE, SHIFT_BITS) vem do top (coproc_dma_uvm_tb). +NUM_OPS=<n> ajusta o random_test.
// O veredito final (TEST PASS / TEST FAIL) sai do report_phase da classe base.
// -----------------------------------------------------------------------------
class coproc_dma_base_test extends uvm_test;
  `uvm_component_utils(coproc_dma_base_test)

  coproc_dma_env env;
  int unsigned   n, round_mode, shift_bits;
  int unsigned   num_ops = 20;

  function new(string name = "coproc_dma_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int v;
    super.build_phase(phase);
    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", v)) `uvm_fatal("CFG", "ARRAY_SIZE nao definido") n = v;
    if (!uvm_config_db#(int)::get(this, "", "ROUND_MODE", v)) `uvm_fatal("CFG", "ROUND_MODE nao definido") round_mode = v;
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", v)) `uvm_fatal("CFG", "SHIFT_BITS nao definido") shift_bits = v;
    void'($value$plusargs("NUM_OPS=%d", num_ops));
    uvm_top.set_timeout(50_000_000ns, 0);     // watchdog global (sobrescrevivel com +UVM_TIMEOUT)
    env = coproc_dma_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "cenario do teste");
    run_scenario();
    #(env.clk_ns * 40);                       // deixa monitores/scoreboard drenarem
    phase.drop_objection(this, "cenario concluido");
  endtask

  virtual task run_scenario();
  endtask

  // ---- uma operacao completa
  task do_op(coproc_layout_e ly, coproc_arith_e ar, bit ien, bit poll, bit dims = 0);
    coproc_dma_vseq v = coproc_dma_vseq::type_id::create("v");
    v.setup(n);
    if (!v.randomize() with { layout == ly; arith == ar; irq_en == ien; use_poll == poll; })
      `uvm_fatal("TEST", "randomize da vseq falhou")
    v.check_dims = dims;
    v.start(env.vsqr);
  endtask

  // ---- operacao totalmente aleatoria
  task do_random_op();
    coproc_dma_vseq v = coproc_dma_vseq::type_id::create("v");
    v.setup(n);
    if (!v.randomize()) `uvm_fatal("TEST", "randomize da vseq falhou")
    v.start(env.vsqr);
  endtask

  task do_softrst(coproc_phase_e ph, bit ien);
    coproc_dma_softrst_vseq s = coproc_dma_softrst_vseq::type_id::create("s");
    s.setup(n);
    if (!s.randomize() with { rst_phase == ph; layout == L_DISJOINT; arith == AR_SMALL; irq_en == ien; use_poll == 1; })
      `uvm_fatal("TEST", "randomize da softrst_vseq falhou")
    s.start(env.vsqr);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int unsigned ne = rs.get_severity_count(UVM_ERROR);
    int unsigned nf = rs.get_severity_count(UVM_FATAL);
    super.report_phase(phase);
    if (ne == 0 && nf == 0)
      `uvm_info("TEST_RESULT", $sformatf("TEST PASS [%s] (UVM_ERROR=0 UVM_FATAL=0)", get_type_name()), UVM_NONE)
    else
      `uvm_info("TEST_RESULT", $sformatf("TEST FAIL [%s] (UVM_ERROR=%0d UVM_FATAL=%0d)", get_type_name(), ne, nf), UVM_NONE)
  endfunction
endclass

// 1. Multiplicacao simples ponta a ponta, IRQ_EN=1, sem stalls
class coproc_dma_sanity_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_sanity_test)
  function new(string name = "coproc_dma_sanity_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    env.set_mem_stall(0, 0);
    do_op(L_DISJOINT, AR_IDENT, 1, 0, 1);       // A = identidade: C deve ser igual a B
    do_op(L_DISJOINT, AR_SMALL, 1, 0);
  endtask
endclass

// 2. Sobreposicao in-place: C == A e C == B
class coproc_dma_inplace_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_inplace_test)
  function new(string name = "coproc_dma_inplace_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    coproc_layout_e lys[2] = '{L_INPLACE_A, L_INPLACE_B};
    coproc_arith_e  ars[2] = '{AR_SMALL, AR_RANDOM};
    env.set_mem_stall(0, 0);
    foreach (lys[i]) for (int k = 0; k < 2; k++) do_op(lys[i], ars[k], k[0], !k[0]);
  endtask
endclass

// 3. Stalls aleatorios em mem_ready_i durante A, B e C
class coproc_dma_mem_stall_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_mem_stall_test)
  function new(string name = "coproc_dma_mem_stall_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    coproc_layout_e lys[4] = '{L_DISJOINT, L_ADJACENT, L_INPLACE_A, L_INPLACE_B};
    env.set_mem_stall(1, 5);
    foreach (lys[i]) do_op(lys[i], AR_RANDOM, i[0], !i[0]);
    do_random_op(); do_random_op();
    env.set_mem_stall(0, 0);
  endtask
endclass

// 4. 10 operacoes consecutivas, IRQ_EN alternando, enderecos diferentes, sem reset global
class coproc_dma_back_to_back_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_back_to_back_test)
  function new(string name = "coproc_dma_back_to_back_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    coproc_layout_e lys[4] = '{L_DISJOINT, L_ADJACENT, L_INPLACE_A, L_DISJOINT};
    coproc_arith_e  ars[4] = '{AR_RANDOM, AR_SMALL, AR_SIGNMIX, AR_IDENT};
    env.set_mem_stall(0, 0);
    for (int i = 0; i < 10; i++) do_op(lys[i % 4], ars[(i / 2) % 4], !i[0], i[0] || (i % 4 == 2));
  endtask
endclass

// 5. SOFT_RST no meio de cada fase + recuperacao na operacao seguinte
class coproc_dma_soft_rst_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_soft_rst_test)
  function new(string name = "coproc_dma_soft_rst_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    coproc_phase_e phs[5] = '{PH_IDLE, PH_DMA_A, PH_DMA_B, PH_COMPUTE, PH_DMA_C};
    for (int rep = 0; rep < 2; rep++) begin
      env.set_mem_stall(rep == 1, 3);
      foreach (phs[i]) begin
        do_softrst(phs[i], i[0]);
        do_op(L_DISJOINT, AR_SMALL, 1, 0);       // recuperacao limpa
      end
    end
    env.set_mem_stall(0, 0);
  endtask
endclass

// 6. Valores extremos INT32 e ROUND_MODE (arredondamento depende de ROUND_MODE/SHIFT_BITS do DUT)
class coproc_dma_signed_and_round_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_signed_and_round_test)
  function new(string name = "coproc_dma_signed_and_round_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    coproc_arith_e ars[9] = '{AR_MAXPOS, AR_MINNEG, AR_ZERO, AR_SIGNMIX, AR_SIGNMIX, AR_SIGNMIX, AR_GUARD, AR_GUARD, AR_RANDOM};
    env.set_mem_stall(0, 0);
    foreach (ars[i]) do_op(L_DISJOINT, ars[i], i[0], !i[0]);
  endtask
endclass

// 7. Constrained-random (rodar com ARRAY_SIZE = 2, 4, 8). +NUM_OPS=<n>
class coproc_dma_random_test extends coproc_dma_base_test;
  `uvm_component_utils(coproc_dma_random_test)
  function new(string name = "coproc_dma_random_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_scenario();
    // primeiro garante os cantos de layout (limites da RAM), depois aleatorio puro
    do_op(L_BOUND_LOW,  AR_RANDOM, 1, 0);
    do_op(L_BOUND_HIGH, AR_RANDOM, 0, 1);
    for (int i = 0; i < num_ops; i++) begin
      env.set_mem_stall($urandom_range(0, 1), $urandom_range(1, 5));
      if ($urandom_range(0, 9) == 0) begin
        coproc_phase_e ph;
        void'(std::randomize(ph) with { ph inside {PH_DMA_A, PH_DMA_B, PH_COMPUTE, PH_DMA_C, PH_IDLE}; });
        do_softrst(ph, $urandom_range(0, 1));
      end
      do_random_op();
    end
    env.set_mem_stall(0, 0);
  endtask
endclass
