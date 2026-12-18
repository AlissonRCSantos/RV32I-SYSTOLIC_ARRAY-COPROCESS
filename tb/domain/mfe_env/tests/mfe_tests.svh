// -----------------------------------------------------------------------------
// mfe_tests.svh - classe base e os 6 testes da especificacao mfe_env (secao 8):
//   1. mfe_decoder_sanity_test
//   2. mfe_out_of_map_test
//   3. mfe_arbiter_conflict_test
//   4. mfe_dual_port_parallel_test
//   5. mfe_byte_enable_test
//   6. mfe_random_stress_test
// Selecao por linha de comando: +UVM_TESTNAME=<teste>
// Veredito explicito no log: TEST PASS / TEST FAIL (UVM_ERROR=.. UVM_FATAL=..)
// -----------------------------------------------------------------------------
class mfe_base_test extends uvm_test;
  `uvm_component_utils(mfe_base_test)

  mfe_env      env;
  int unsigned num_rounds = 6;

  function new(string name = "mfe_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'($value$plusargs("NUM_ROUNDS=%d", num_rounds));
    uvm_top.set_timeout(20_000_000ns, 0);    // watchdog global (sobrescrevivel com +UVM_TIMEOUT)
    env = mfe_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "cenario mfe_env");
    run_scenario();
    #(env.clk_ns * 45);                      // drena monitores e fila de aposentadoria do scoreboard
    phase.drop_objection(this, "cenario concluido");
  endtask

  virtual task run_scenario();
  endtask

  // Helpers convenientes para testes dirigidos
  task core_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] be = 4'hF, int unsigned idle = 0);
    core_dmem_rw_seq s = core_dmem_rw_seq::type_id::create("core_wr");
    s.we = 1'b1; s.addr = addr; s.wdata = data; s.be = be; s.idle_cycles = idle;
    s.start(env.core_dmem_agt.sqr);
  endtask

  task core_rd(bit [31:0] addr, output bit [31:0] rdata, input bit [3:0] be = 4'hF, input int unsigned idle = 0);
    core_dmem_rw_seq s = core_dmem_rw_seq::type_id::create("core_rd");
    s.we = 1'b0; s.addr = addr; s.be = be; s.idle_cycles = idle;
    s.start(env.core_dmem_agt.sqr);
    rdata = s.rdata;
  endtask

  task dma_xfer(bit dir, bit [31:0] mem_addr, bit [31:0] axi_addr, bit [15:0] len,
                output bit [31:0] status_obs, input bit axi_inc = 1'b1);
    dma_cfg_start_seq     st_seq = dma_cfg_start_seq    ::type_id::create("st_seq");
    dma_cfg_poll_done_seq pl_seq = dma_cfg_poll_done_seq::type_id::create("pl_seq");
    st_seq.dir = dir; st_seq.mem_addr = mem_addr; st_seq.axi_addr = axi_addr;
    st_seq.xfer_len = len; st_seq.axi_inc = axi_inc;
    st_seq.start(env.dma_cfg_agt.sqr);
    pl_seq.start(env.dma_cfg_agt.sqr);
    status_obs = pl_seq.status_obs;
  endtask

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

// =============================================================================
// 1. mfe_decoder_sanity_test
// Varredura dirigida de leituras e escritas nas fronteiras da RAM (LOW/MID/HIGH)
// e em todos os offsets MMIO do coprocessador (0x1000_0000..0x1000_001C + 0xFC),
// testando tambem wait states no escravo MMIO.
// =============================================================================
class mfe_decoder_sanity_test extends mfe_base_test;
  `uvm_component_utils(mfe_decoder_sanity_test)
  function new(string name = "mfe_decoder_sanity_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    bit [31:0] rd;
    bit [31:0] ram_addrs[6] = '{
      32'h0000_0000, 32'h0000_00FC, 32'h0000_1234 & 32'hFFFF_FFFC,
      32'h0000_8000, 32'h0000_FF00, 32'h0000_FFFC
    };

    // RAM: fronteiras inferior, intermediaria e superior
    foreach (ram_addrs[i]) begin
      core_wr(ram_addrs[i], 32'h1122_0000 | (int unsigned'(i) * 32'h101));
      core_rd(ram_addrs[i], rd);
    end

    // MMIO do coprocessador sem wait states (0x1000_0000 .. 0x1000_001C e 0x1000_00FC)
    env.set_coproc_wait_states(0, 0);
    for (int unsigned off = 0; off <= 8'h1C; off += 4) begin
      core_wr(32'h1000_0000 + off, 32'hCC00_0000 | off);
      core_rd(32'h1000_0000 + off, rd);
    end
    core_wr(32'h1000_00FC, 32'hDEAD_BEEF);
    core_rd(32'h1000_00FC, rd);

    // MMIO com wait states (2 ciclos) e confirmacao de isolamento da RAM
    env.set_coproc_wait_states(2, 2);
    core_wr(32'h1000_0010, 32'h0000_55AA);
    core_rd(32'h1000_0010, rd);
    env.set_coproc_wait_states(0, 0);

    // Relê endereco 0x0000_0010 na RAM para comprovar que escrita MMIO nao vazou
    core_rd(32'h0000_0010, rd);
  endtask
endclass

// =============================================================================
// 2. mfe_out_of_map_test
// Dispara leituras e escritas em enderecos fora do mapa (fronteiras imediatas e
// regioes altas), validando ready=1 sem stall, rdata=0, addr_err=1 e zero efeitos
// colaterais na RAM e nos registradores MMIO previamente carregados.
// =============================================================================
class mfe_out_of_map_test extends mfe_base_test;
  `uvm_component_utils(mfe_out_of_map_test)
  function new(string name = "mfe_out_of_map_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    bit [31:0] rd;
    bit [31:0] bad_addrs[8] = '{
      32'h0001_0000, 32'h0001_0004, 32'h0FFF_FFFC, 32'h1000_0100,
      32'h1000_FFFC, 32'h2000_0000, 32'h8000_0000, 32'hFFFF_FFFC
    };
    bit [3:0] bes[7] = '{4'b1111, 4'b0011, 4'b1100, 4'b0001, 4'b0010, 4'b0100, 4'b1000};

    // Sentinela na RAM e no MMIO para comprovar ausencia de corrupcao
    core_wr(32'h0000_0000, 32'hA5A5_1234);
    core_wr(32'h0000_FFFC, 32'h5A5A_4321);
    core_wr(32'h1000_0000, 32'h1357_2468);

    foreach (bad_addrs[i]) begin
      bit [3:0] be_i = bes[i % 7];
      core_wr(bad_addrs[i], 32'hBAD0_0000 | int unsigned'(i), be_i);
      core_rd(bad_addrs[i], rd, be_i);
    end

    // Verifica que as sentinelas permaneceram intactas
    core_rd(32'h0000_0000, rd);
    core_rd(32'h0000_FFFC, rd);
    core_rd(32'h1000_0000, rd);
  endtask
endclass

// =============================================================================
// 3. mfe_arbiter_conflict_test
// Executa mfe_arbiter_conflict_vseq forcando colisoes Write-Write @ mesmo addr[15:2]
// com SW, SH e SB, alem dos 4 cenarios paralelos sem stall de arbitro.
// =============================================================================
class mfe_arbiter_conflict_test extends mfe_base_test;
  `uvm_component_utils(mfe_arbiter_conflict_test)
  function new(string name = "mfe_arbiter_conflict_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    mfe_arbiter_conflict_vseq vseq = mfe_arbiter_conflict_vseq::type_id::create("vseq");
    vseq.n_words = 14;
    vseq.start(env.vsqr);
  endtask

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.sb.cnt_ww_conflicts == 0)
      `uvm_error("NO_CONFLICT", "mfe_arbiter_conflict_test terminou sem observar nenhum conflito Write-Write real")
  endfunction
endclass

// =============================================================================
// 4. mfe_dual_port_parallel_test
// Transferencias DMA continuas (DIR=0 e DIR=1) em paralelo com acessos do Core a
// enderecos distintos da RAM e ao MMIO, verificando 0 stalls de arbitro.
// Tambem verifica propagacao de erro AXI (SLVERR) ao STATUS do DMA sem corromper RAM.
// =============================================================================
class mfe_dual_port_parallel_test extends mfe_base_test;
  `uvm_component_utils(mfe_dual_port_parallel_test)
  function new(string name = "mfe_dual_port_parallel_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    mfe_parallel_vseq vseq = mfe_parallel_vseq::type_id::create("vseq");
    bit [31:0] st, rd;

    vseq.dma_len = 16;
    vseq.start(env.vsqr);

    // Erro AXI (SLVERR = 2'b10) nos dois sentidos: STATUS deve sinalizar DONE=1 e ERR=1 (0x6)
    core_wr(32'h0000_0A00, 32'h0000_0000);
    env.set_axi_resp(2'b10, 2'b10);
    dma_xfer(1'b0, 32'h0000_0400, 32'h0000_0000, 16'd4, st);
    if (st !== 32'h6)
      `uvm_error("DMA_ERR_ST", $sformatf("STATUS esperado 0x6 em AXI WR SLVERR, obtido 0x%08h", st))
    dma_xfer(1'b1, 32'h0000_0A00, 32'h0000_0080, 16'd4, st);
    if (st !== 32'h6)
      `uvm_error("DMA_ERR_ST", $sformatf("STATUS esperado 0x6 em AXI RD SLVERR, obtido 0x%08h", st))
    env.set_axi_resp(2'b00, 2'b00);
    // Confirma que a palavra em 0x0A00 nao foi sobrescrita apos SLVERR
    core_rd(32'h0000_0A00, rd);
  endtask

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (env.sb.cnt_ww_conflicts != 0)
      `uvm_error("UNEXP_CONFLICT", $sformatf("Esperados 0 conflitos WW no teste paralelo, observados %0d", env.sb.cnt_ww_conflicts))
  endfunction
endclass

// =============================================================================
// 5. mfe_byte_enable_test
// Valida escritas parciais (SB/SH/SW) do Core combinadas com leituras e escritas
// de palavra inteira (SW) do DMA na mesma palavra de 32 bits.
// =============================================================================
class mfe_byte_enable_test extends mfe_base_test;
  `uvm_component_utils(mfe_byte_enable_test)
  function new(string name = "mfe_byte_enable_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    bit [31:0] st, rd;
    bit [3:0]  bes[7]  = '{4'b1111, 4'b0011, 4'b1100, 4'b0001, 4'b0010, 4'b0100, 4'b1000};
    bit [1:0]  offs[7] = '{2'd0,    2'd0,    2'd2,    2'd0,    2'd1,    2'd2,    2'd3   };

    // 1. DMA (AXI->RAM) grava 8 palavras base na RAM (0x0C00..0x0C1C)
    for (int unsigned i = 0; i < 8; i++)
      env.axi_write_word(32'h0000_0000 + 4*i, 32'h1122_3344 + (i * 32'h0101_0101));
    dma_xfer(1'b1, 32'h0000_0C00, 32'h0000_0000, 16'd8, st);

    // 2. Core aplica todas as 7 mascaras SB/SH/SW sobre as palavras escritas pelo DMA
    for (int unsigned i = 0; i < 7; i++) begin
      bit [31:0] addr_i = (32'h0000_0C00 + 4*i) | {30'd0, offs[i]};
      core_wr(addr_i, 32'hAA_BB_CC_DD, bes[i]);
      core_rd(addr_i, rd, bes[i]);
    end

    // 3. Sequencia cumulativa de 4 SBs + 2 SHs na palavra 7 (0x0C1C)
    core_wr(32'h0000_0C1C, 32'h0000_00EF, 4'b0001);
    core_wr(32'h0000_0C1D, 32'h0000_BE00, 4'b0010);
    core_wr(32'h0000_0C1E, 32'h00AD_0000, 4'b0100);
    core_wr(32'h0000_0C1F, 32'hDE00_0000, 4'b1000);
    core_rd(32'h0000_0C1C, rd, 4'b1111);
    core_wr(32'h0000_0C1C, 32'h0000_CAFE, 4'b0011);
    core_wr(32'h0000_0C1E, 32'hBABE_0000, 4'b1100);
    core_rd(32'h0000_0C1C, rd, 4'b1111);

    // 4. DMA (RAM->AXI) le de volta as 8 palavras modificadas (scoreboard checa dado vs Golden Model)
    dma_xfer(1'b0, 32'h0000_0C00, 32'h0000_0100, 16'd8, st);
  endtask
endclass

// =============================================================================
// 6. mfe_random_stress_test
// Estresse constrained-random simultaneo (Core + DMA + backpressure AXI + wait
// states MMIO), combinado com janela dirigida de conflitos e fronteiras para
// fechar 100% da cobertura funcional do plano (Spec secao 7).
// =============================================================================
class mfe_random_stress_test extends mfe_base_test;
  `uvm_component_utils(mfe_random_stress_test)
  function new(string name = "mfe_random_stress_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  task run_scenario();
    mfe_arbiter_conflict_vseq cseq = mfe_arbiter_conflict_vseq::type_id::create("cseq");
    mfe_parallel_vseq         pseq = mfe_parallel_vseq        ::type_id::create("pseq");
    mfe_random_stress_vseq    rseq = mfe_random_stress_vseq   ::type_id::create("rseq");
    bit [31:0]                rd;

    // 1. Garante fronteiras extremas da RAM (LOW/MID/HIGH), MMIO e OUT_OF_MAP
    core_wr(32'h0000_0000, 32'h1020_3040, 4'hF); core_rd(32'h0000_0000, rd);
    core_wr(32'h0000_4000, 32'h5060_7080, 4'hF); core_rd(32'h0000_4000, rd);
    core_wr(32'h0000_FFFC, 32'h90A0_B0C0, 4'hF); core_rd(32'h0000_FFFC, rd);
    core_wr(32'h1000_0000, 32'hCAFE_0001, 4'hF); core_rd(32'h1000_0000, rd);
    core_wr(32'h0001_0000, 32'hDEAD_0001, 4'hF); core_rd(32'h0001_0000, rd);
    core_wr(32'hFFFF_FFFC, 32'hDEAD_0002, 4'hF); core_rd(32'hFFFF_FFFC, rd);

    // 2. Conflitos sincronizados + paralelismo DMA DIR=0/1 x Core RAM/MMIO
    cseq.n_words = 10;
    cseq.start(env.vsqr);
    pseq.dma_len = 12;
    pseq.start(env.vsqr);

    // 3. Rodadas constrained-random com trafego intenso concorrente
    rseq.num_rounds     = num_rounds;
    rseq.core_per_round = 48;
    rseq.start(env.vsqr);
  endtask
endclass
