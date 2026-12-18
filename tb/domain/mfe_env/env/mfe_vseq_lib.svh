// -----------------------------------------------------------------------------
// mfe_vseq_lib.svh - virtual sequencer e virtual sequences do mfe_env.
//   mfe_vsqr                  : agrupa sequencers de core_dmem e dma_cfg + probe/env
//   mfe_base_vseq             : helpers para acessos dirigidos do Core e do DMA
//   mfe_arbiter_conflict_vseq : Spec secao 4.4 - sincroniza Core + DMA em paralelo
//                               (fork..join) para acertar colisoes exatas Write-Write,
//                               Core-RD+DMA-WR, Core-WR+DMA-RD, Read-Read e Diff-Addr
//   mfe_parallel_vseq         : transfere DMA em paralelo com trafego Core (RAM/MMIO)
//   mfe_random_stress_vseq    : trafego constrained-random intenso concorrente
// -----------------------------------------------------------------------------
typedef class mfe_env;

class mfe_vsqr extends uvm_sequencer;
  `uvm_component_utils(mfe_vsqr)

  uvm_sequencer #(core_dmem_seq_item) core_sqr;
  uvm_sequencer #(dma_cfg_seq_item)   dma_cfg_sqr;
  mfe_probe                           probe;
  mfe_env                             env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

class mfe_base_vseq extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_utils(mfe_base_vseq)
  `uvm_declare_p_sequencer(mfe_vsqr)

  function new(string name = "mfe_base_vseq");
    super.new(name);
  endfunction

  task core_wr(bit [31:0] addr, bit [31:0] data, bit [3:0] be = 4'hF, int unsigned idle = 0);
    core_dmem_rw_seq s = core_dmem_rw_seq::type_id::create("core_wr");
    s.we = 1'b1; s.addr = addr; s.wdata = data; s.be = be; s.idle_cycles = idle;
    s.start(p_sequencer.core_sqr);
  endtask

  task core_rd(bit [31:0] addr, output bit [31:0] rdata, input bit [3:0] be = 4'hF, input int unsigned idle = 0);
    core_dmem_rw_seq s = core_dmem_rw_seq::type_id::create("core_rd");
    s.we = 1'b0; s.addr = addr; s.be = be; s.idle_cycles = idle;
    s.start(p_sequencer.core_sqr);
    rdata = s.rdata;
  endtask

  task dma_start(bit dir, bit [31:0] mem_addr, bit [31:0] axi_addr, bit [15:0] len, bit axi_inc = 1'b1);
    dma_cfg_start_seq s = dma_cfg_start_seq::type_id::create("dma_start");
    s.dir = dir; s.mem_addr = mem_addr; s.axi_addr = axi_addr; s.xfer_len = len; s.axi_inc = axi_inc;
    s.start(p_sequencer.dma_cfg_sqr);
  endtask

  task dma_wait_done(output bit [31:0] status_obs, input bit clear_w1c = 1'b1);
    dma_cfg_poll_done_seq s = dma_cfg_poll_done_seq::type_id::create("dma_poll");
    s.clear_w1c = clear_w1c;
    s.start(p_sequencer.dma_cfg_sqr);
    status_obs = s.status_obs;
  endtask
endclass

// -----------------------------------------------------------------------------
// mfe_arbiter_conflict_vseq (Spec secao 4.4)
// Coordena Core e DMA via TLM (mfe_probe) para forcar:
//   1. Write-Write no mesmo addr[15:2] com SW (4'b1111), SH (4'b0011, 4'b1100) e
//      SB (4'b0001, 4'b0010, 4'b0100, 4'b1000) incluindo offsets de byte diferentes
//   2. Core Read + DMA Write no mesmo addr[15:2] (sem stall de arbitro)
//   3. Core Write + DMA Read no mesmo addr[15:2] (sem stall de arbitro)
//   4. Read-Read no mesmo addr[15:2] (sem stall de arbitro)
//   5. Write-Write em enderecos diferentes (sem stall de arbitro)
// -----------------------------------------------------------------------------
class mfe_arbiter_conflict_vseq extends mfe_base_vseq;
  `uvm_object_utils(mfe_arbiter_conflict_vseq)

  bit [31:0]   base_addr = 32'h0000_1000;
  bit [31:0]   axi_base  = 32'h0000_0000;
  int unsigned n_words   = 12;

  function new(string name = "mfe_arbiter_conflict_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st, rd_val;
    bit [3:0]  be_list[7]  = '{4'b1111, 4'b0011, 4'b1100, 4'b0001, 4'b0010, 4'b0100, 4'b1000};
    bit [1:0]  off_list[7] = '{2'd0,    2'd0,    2'd2,    2'd0,    2'd1,    2'd2,    2'd3   };

    // Sem backpressure AXI para janela deterministica de colisao
    p_sequencer.env.set_axi_backpressure(0);
    p_sequencer.env.set_axi_resp(2'b00, 2'b00);

    // Pre-carrega memoria AXI com padroes reconheciveis para DMA DIR=1 (AXI -> RAM)
    for (int unsigned k = 0; k < n_words; k++)
      p_sequencer.env.axi_write_word(axi_base + 4*k, 32'hD0A0_0000 | k);

    // --------------------------------------------------------- 1. Write-Write @ mesmo addr[15:2]
    // Em DIR=1, apos cada handshake R na AXI (ev_axi_rd), o DMA grava na RAM 2 ciclos depois.
    // Disparando 3 escritas back-to-back no mesmo word assim que ev_axi_rd dispara, garantimos
    // acerto exato no ciclo S_MEM_WRITE do DMA (gerando stall de 1 ciclo e merge por byte-enable).
    p_sequencer.probe.reset_counters();
    fork
      begin : dma_ww_proc
        dma_start(1'b1, base_addr, axi_base, n_words[15:0], 1'b1);
        dma_wait_done(st);
      end
      begin : core_ww_proc
        for (int unsigned k = 0; k < n_words; k++) begin
          bit [3:0]  be_k  = be_list[k % 7];
          bit [31:0] adr_k = (base_addr + 4*k) | {30'd0, off_list[k % 7]};
          p_sequencer.probe.ev_axi_rd.wait_trigger();
          p_sequencer.probe.ev_axi_rd.reset();
          // Janela de 3 escritas seguidas cobre exatamente a borda S_MEM_WRITE do DMA
          core_wr(adr_k, 32'hC01E_A000 | (k << 4) | 1, be_k, 0);
          core_wr(adr_k, 32'hC01E_B000 | (k << 4) | 2, be_k, 0);
          core_wr(adr_k, 32'hC01E_C000 | (k << 4) | 3, be_k, 0);
        end
      end
    join

    // Relê todas as palavras para confirmar merge byte-a-byte intacto
    for (int unsigned k = 0; k < n_words; k++)
      core_rd(base_addr + 4*k, rd_val);

    // --------------------------------------------------------- 2. Core RD + DMA WR @ mesmo addr[15:2]
    for (int unsigned k = 0; k < 8; k++)
      p_sequencer.env.axi_write_word(axi_base + 4*k, 32'h5A5A_0000 | k);

    p_sequencer.probe.reset_counters();
    fork
      begin
        dma_start(1'b1, base_addr + 32'h100, axi_base, 16'd8, 1'b1);
        dma_wait_done(st);
      end
      begin
        for (int unsigned k = 0; k < 8; k++) begin
          bit [31:0] tmp;
          p_sequencer.probe.ev_axi_rd.wait_trigger();
          p_sequencer.probe.ev_axi_rd.reset();
          core_rd(base_addr + 32'h100 + 4*k, tmp, 4'hF, 0);
          core_rd(base_addr + 32'h100 + 4*k, tmp, 4'hF, 0);
        end
      end
    join

    // --------------------------------------------------------- 3. Core WR + DMA RD @ mesmo addr[15:2]
    // Pre-popula RAM via Core para o scoreboard conhecer o conteudo
    for (int unsigned k = 0; k < 8; k++)
      core_wr(base_addr + 32'h200 + 4*k, 32'h1100_0000 | k, 4'hF, 0);

    p_sequencer.probe.reset_counters();
    fork
      begin
        dma_start(1'b0, base_addr + 32'h200, axi_base + 32'h100, 16'd8, 1'b1);
        dma_wait_done(st);
      end
      begin
        // Apos cada AXI WR (ev_axi_wr) de k, DMA le a palavra k+1 na RAM 3 ciclos depois
        for (int unsigned k = 0; k < 7; k++) begin
          bit [31:0] adr_next = base_addr + 32'h200 + 4*(k + 1);
          p_sequencer.probe.ev_axi_wr.wait_trigger();
          p_sequencer.probe.ev_axi_wr.reset();
          core_wr(adr_next, 32'h2200_0000 | (k + 1), 4'hF, 0);
          core_wr(adr_next, 32'h3300_0000 | (k + 1), 4'hF, 0);
          core_wr(adr_next, 32'h4400_0000 | (k + 1), 4'hF, 0);
          core_wr(adr_next, 32'h5500_0000 | (k + 1), 4'hF, 0);
        end
      end
    join

    // --------------------------------------------------------- 4. Read-Read @ mesmo addr[15:2]
    p_sequencer.probe.reset_counters();
    fork
      begin
        dma_start(1'b0, base_addr + 32'h200, axi_base + 32'h200, 16'd8, 1'b1);
        dma_wait_done(st);
      end
      begin
        for (int unsigned k = 0; k < 7; k++) begin
          bit [31:0] adr_next = base_addr + 32'h200 + 4*(k + 1);
          bit [31:0] tmp;
          p_sequencer.probe.ev_axi_wr.wait_trigger();
          p_sequencer.probe.ev_axi_wr.reset();
          // idle=1 alinha start_cycle exatamente no ciclo +3 (S_MEM_READ do DMA)
          core_rd(adr_next, tmp, 4'hF, 1);
          core_rd(adr_next, tmp, 4'hF, 0);
        end
      end
    join

    // --------------------------------------------------------- 5. Escritas simultaneas em enderecos DISTINTOS
    p_sequencer.probe.reset_counters();
    fork
      begin
        dma_start(1'b1, base_addr + 32'h300, axi_base, 16'd8, 1'b1);
        dma_wait_done(st);
      end
      begin
        for (int unsigned k = 0; k < 8; k++) begin
          p_sequencer.probe.ev_axi_rd.wait_trigger();
          p_sequencer.probe.ev_axi_rd.reset();
          core_wr(base_addr + 32'h400 + 4*k, 32'hCAFE_0000 | k, 4'hF, 0);
          core_wr(base_addr + 32'h400 + 4*k, 32'hBEEF_0000 | k, 4'hF, 0);
        end
      end
    join
  endtask
endclass

// -----------------------------------------------------------------------------
// mfe_parallel_vseq - DMA (DIR=0 e DIR=1) concorrendo com Core em RAM (outro bloco)
// e em MMIO do coprocessador (garante stall_cycles == 0 no arbitro).
// -----------------------------------------------------------------------------
class mfe_parallel_vseq extends mfe_base_vseq;
  `uvm_object_utils(mfe_parallel_vseq)

  int unsigned dma_len = 16;

  function new(string name = "mfe_parallel_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st, rd;
    p_sequencer.env.set_axi_backpressure(1);
    p_sequencer.env.set_axi_resp(2'b00, 2'b00);

    // Prepara bloco da RAM (0x0400) e bloco AXI (0x0080)
    for (int unsigned i = 0; i < dma_len; i++) begin
      core_wr(32'h0000_0400 + 4*i, 32'hA000_0000 + i);
      p_sequencer.env.axi_write_word(32'h0000_0080 + 4*i, 32'hB000_0000 + i);
    end

    // Fase 1: DMA DIR=0 (RAM -> AXI) concorrendo com Core em RAM (0x2000) e MMIO (0x1000_0000)
    fork
      begin
        dma_start(1'b0, 32'h0000_0400, 32'h0000_0000, dma_len[15:0], 1'b1);
        dma_wait_done(st);
      end
      begin
        for (int unsigned i = 0; i < dma_len; i++) begin
          core_wr(32'h0000_2000 + 4*i, 32'h5000_0000 + i);
          core_wr(32'h1000_0000 + ((i % 8) * 4), 32'h7000_0000 + i);
          core_rd(32'h1000_0000 + ((i % 8) * 4), rd);
        end
      end
    join

    // Fase 2: DMA DIR=1 (AXI -> RAM em 0x0800) concorrendo com Core em RAM (0x2400) e MMIO
    fork
      begin
        dma_start(1'b1, 32'h0000_0800, 32'h0000_0080, dma_len[15:0], 1'b1);
        dma_wait_done(st);
      end
      begin
        for (int unsigned i = 0; i < dma_len; i++) begin
          core_wr(32'h0000_2400 + 4*i, 32'h6000_0000 + i);
          core_rd(32'h0000_2000 + 4*i, rd);
          core_wr(32'h1000_0000 + ((i % 8) * 4), 32'h8000_0000 + i);
          core_rd(32'h1000_0000 + ((i % 8) * 4), rd);
        end
      end
    join

    // Leitura final pelo Core do bloco gravado pelo DMA
    for (int unsigned i = 0; i < dma_len; i++)
      core_rd(32'h0000_0800 + 4*i, rd);

    p_sequencer.env.set_axi_backpressure(0);
  endtask
endclass

// -----------------------------------------------------------------------------
// mfe_random_stress_vseq - trafego constrained-random simultaneo Core + DMA,
// concentrando enderecos numa janela pequena da RAM para induzir conflitos naturais,
// combinando backpressure AXI, wait states MMIO e acessos em todas as regioes.
// -----------------------------------------------------------------------------
class mfe_random_stress_vseq extends mfe_base_vseq;
  `uvm_object_utils(mfe_random_stress_vseq)

  int unsigned num_rounds = 6;
  int unsigned core_per_round = 40;

  function new(string name = "mfe_random_stress_vseq");
    super.new(name);
  endfunction

  task body();
    bit [31:0] st;
    // Garante pre-carga de dados aleatorios na janela da RAM e na AXI
    for (int unsigned i = 0; i < 64; i++) begin
      core_wr(32'h0000_0000 + 4*i, $urandom());
      p_sequencer.env.axi_write_word(4*i, $urandom());
    end

    for (int unsigned r = 0; r < num_rounds; r++) begin
      bit        dir_r   = r[0];
      bit [15:0] len_r   = 16'($urandom_range(8, 24));
      bit [31:0] mbase_r = ($urandom_range(0, 1) == 0) ? 32'h0000_0000 : 32'h0000_FF00;
      bit [31:0] abase_r = 32'h0000_0000;
      p_sequencer.env.set_axi_backpressure($urandom_range(0, 3));
      p_sequencer.env.set_coproc_wait_states(0, $urandom_range(0, 2));

      fork
        begin
          dma_start(dir_r, mbase_r, abase_r, len_r, 1'b1);
          dma_wait_done(st);
        end
        begin
          // Metade na janela quente do DMA (conflitos naturais), metade em todas as regioes
          core_dmem_rand_seq hot = core_dmem_rand_seq::type_id::create("hot");
          core_dmem_rand_seq all = core_dmem_rand_seq::type_id::create("all");
          hot.num_items     = core_per_round / 2;
          hot.force_region  = 1;
          hot.target_region = REG_RAM;
          hot.use_window    = 1;
          hot.win_lo        = mbase_r;
          hot.win_hi        = mbase_r + 32'h0000_005C;
          hot.max_idle      = 0;
          hot.start(p_sequencer.core_sqr);

          all.num_items     = core_per_round / 2;
          all.force_region  = 0;
          all.use_window    = 0;
          all.max_idle      = 2;
          all.start(p_sequencer.core_sqr);
        end
      join
    end

    p_sequencer.env.set_axi_backpressure(0);
    p_sequencer.env.set_coproc_wait_states(0, 0);
  endtask
endclass
