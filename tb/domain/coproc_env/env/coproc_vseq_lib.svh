// -----------------------------------------------------------------------------
// coproc_vsqr          - virtual sequencer: sequencer MMIO + handles do scoreboard,
//                        do dma_emu_agent e do relogio (para esperas em ciclos).
// coproc_base_vseq     - acessos MMIO, esperas por ciclo, por fase e por irq_o.
// coproc_matrix_vseq   - multiplicacao completa (spec secao 4.4): gera A e B, carrega na
//                        memoria do dma_emu_agent, programa ADDR_A/B/C e CTRL, espera
//                        irq_o (IRQ_EN = 1) ou STATUS.DONE por polling (IRQ_EN = 0), limpa
//                        DONE por W1C e confere C na memoria. Opcoes para START com BUSY,
//                        SOFT_RST numa fase escolhida e erro injetado pelo DMA emulado.
// -----------------------------------------------------------------------------
class coproc_vsqr extends uvm_sequencer;
  `uvm_component_utils(coproc_vsqr)
  uvm_sequencer #(coproc_cfg_seq_item) cfg_sqr;
  coproc_scoreboard                    sb;
  dma_emu_agent                        dma;
  virtual coproc_irq_if                vif;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass

class coproc_base_vseq extends uvm_sequence;
  `uvm_object_utils(coproc_base_vseq)
  `uvm_declare_p_sequencer(coproc_vsqr)

  function new(string name = "coproc_base_vseq");
    super.new(name);
  endfunction

  task wr(bit [7:0] off, bit [31:0] data);
    coproc_cfg_access_seq s = coproc_cfg_access_seq::type_id::create("wr");
    s.we = 1; s.addr = off; s.wdata = data;
    s.start(p_sequencer.cfg_sqr, this);
  endtask

  task rd(bit [7:0] off, output bit [31:0] data);
    coproc_cfg_access_seq s = coproc_cfg_access_seq::type_id::create("rd");
    s.we = 0; s.addr = off;
    s.start(p_sequencer.cfg_sqr, this);
    data = s.rdata;
  endtask

  task wait_cycles(int unsigned n);
    repeat (n) @(posedge p_sequencer.vif.clk_i);
  endtask

  // Espera o scoreboard entrar na fase pedida. 0 = timeout.
  task wait_phase(coproc_env_phase_e ph, int unsigned timeout, output bit ok);
    bit got = 0;
    fork
      begin
        while (p_sequencer.sb.cur_phase != ph) p_sequencer.sb.phase_ev.wait_trigger();
        got = 1;
      end
      wait_cycles(timeout);
    join_any
    disable fork;
    ok = got;
  endtask

  task wait_irq(bit level, int unsigned timeout, output bit ok);
    bit got = (p_sequencer.sb.irq_high == level);
    ok = got;
    if (got) return;
    fork
      begin
        if (level) p_sequencer.sb.irq_rose_ev.wait_trigger();
        else       p_sequencer.sb.irq_fell_ev.wait_trigger();
        got = 1;
      end
      wait_cycles(timeout);
    join_any
    disable fork;
    ok = got;
  endtask

  // Le STATUS ate (valor & mask) == expect. 0 = timeout.
  task poll_status(bit [31:0] mask, bit [31:0] expect_val, int unsigned timeout,
                   output bit ok, output bit [31:0] st);
    longint unsigned t0 = p_sequencer.vif.cyc;
    ok = 0;
    do begin
      rd(CP_R_STATUS, st);
      if ((st & mask) == expect_val) begin ok = 1; return; end
      wait_cycles(2);
    end while (p_sequencer.vif.cyc < t0 + timeout);
  endtask
endclass

class coproc_matrix_vseq extends coproc_base_vseq;
  `uvm_object_utils(coproc_matrix_vseq)

  // Botoes
  bit            irq_en          = 1;
  matrix_mode_e  mode            = MX_SIGNED;
  bit [31:0]     addr_a, addr_b, addr_c;
  bit            addrs_set       = 0;     // 0 = sorteia regioes disjuntas na RAM de 64 KB
  int unsigned   hold_cycles     = 0;     // ciclos com irq_o em 1 antes do W1C
  int            soft_rst_at     = -1;    // -1 = nao; senao coproc_env_phase_e
  int unsigned   soft_rst_delay  = 0;     // ciclos apos entrar na fase
  int            start_busy_at   = -1;    // -1 = nao; senao coproc_env_phase_e
  bit            expect_dma_err  = 0;     // o teste configurou erro no DMA emulado
  bit            read_regs       = 0;     // le de volta ADDR_*, CTRL e DIM_M/N/K
  bit            check_mem       = 1;

  // Resultado
  int            a[], b[];
  bit            aborted, finished;

  function new(string name = "coproc_matrix_vseq");
    super.new(name);
  endfunction

  function int unsigned n();
    return p_sequencer.sb.n;
  endfunction

  function void pick_addrs();
    int unsigned slot[3], bytes, span;
    bytes = 4 * n() * n();
    span  = (1024 - bytes) / 4;
    do begin
      foreach (slot[i]) slot[i] = $urandom_range(63, 0);
    end while (slot[0] == slot[1] || slot[0] == slot[2] || slot[1] == slot[2]);
    addr_a = slot[0] * 1024 + 4 * $urandom_range(span, 0);
    addr_b = slot[1] * 1024 + 4 * $urandom_range(span, 0);
    addr_c = slot[2] * 1024 + 4 * $urandom_range(span, 0);
  endfunction

  function int rand_val(matrix_mode_e m, int i, int j, bit is_b);
    int nn = n();
    case (m)
      MX_IDENTITY:    return is_b ? $urandom_range(100, 0) : (i == j);
      MX_SMALL_POS:   return $urandom_range(20, 1);
      MX_SIGNED:      return int'($urandom_range(2000, 0)) - 1000;
      MX_ALT_SIGN:    return ((i + j + is_b) % 2) ? -int'($urandom_range(500, 1)) : int'($urandom_range(500, 1));
      MX_CORNERS: begin
        int c[5] = '{32'sh7FFF_FFFF, 32'sh8000_0000, 1, -1, 0};
        return c[$urandom_range(4, 0)];
      end
      MX_ZERO:        return 0;
      MX_FULL_RANDOM: return int'($urandom());
      MX_GUARD_BIT: begin
        // A = e1 (coluna 0) e B com bit SHIFT_BITS-1 = 1: o acumulador tem bit de guarda 1
        int sb_ = p_sequencer.sb.shift_bits;
        if (!is_b) return (j == 0) ? 1 : 0;
        if (sb_ == 0) return int'($urandom_range(2000, 0)) - 1000;
        return (int'($urandom_range(50, 0)) - 25) * (1 << sb_) + (1 << (sb_ - 1));
      end
      default:        return 0;
    endcase
  endfunction

  task body();
    bit [31:0]   st, v;
    bit          ok;
    int unsigned nn = n() * n();
    int unsigned tmo = 4000 + 80 * nn;
    bit [31:0]   ctrl = {30'd0, irq_en, 1'b1};

    aborted = 0; finished = 0;
    if (!addrs_set) pick_addrs();
    a = new[nn]; b = new[nn];
    for (int i = 0; i < n(); i++)
      for (int j = 0; j < n(); j++) begin
        a[i*n() + j] = rand_val(mode, i, j, 0);
        b[i*n() + j] = rand_val(mode, i, j, 1);
      end
    if (mode == MX_CORNERS) begin              // garante todos os cantos presentes
      int c[5] = '{32'sh7FFF_FFFF, 32'sh8000_0000, 1, -1, 0};
      foreach (c[k]) begin a[k % nn] = c[k]; b[(k + 1) % nn] = c[k]; end
    end
    foreach (a[k]) p_sequencer.dma.write_word(addr_a + 4*k, a[k]);
    foreach (b[k]) p_sequencer.dma.write_word(addr_b + 4*k, b[k]);
    for (int k = 0; k <= nn; k++) p_sequencer.dma.write_word(addr_c + 4*k, 32'hDEAD_BEEF);
    `uvm_info("COPROC_VSEQ", $sformatf("%s IRQ_EN=%0b A=0x%04h B=0x%04h C=0x%04h", mode.name(), irq_en, addr_a, addr_b, addr_c), UVM_MEDIUM)

    wr(CP_R_ADDR_A, addr_a);
    wr(CP_R_ADDR_B, addr_b);
    wr(CP_R_ADDR_C, addr_c);
    if (read_regs) begin
      rd(CP_R_ADDR_A, v); rd(CP_R_ADDR_B, v); rd(CP_R_ADDR_C, v);
      rd(CP_R_DIM_M, v); rd(CP_R_DIM_N, v); rd(CP_R_DIM_K, v);
    end

    if (soft_rst_at == int'(CP_PH_IDLE)) begin       // SOFT_RST com a FSM parada, antes do START
      wr(CP_R_CTRL, {29'd0, 1'b1, irq_en, 1'b0});
      wait_cycles(12);
      rd(CP_R_STATUS, st);
    end

    wr(CP_R_CTRL, ctrl);
    if (read_regs) rd(CP_R_CTRL, v);

    if (start_busy_at >= 0) begin
      wait_phase(coproc_env_phase_e'(start_busy_at), tmo, ok);
      if (!ok) `uvm_error("COPROC_VSEQ", "timeout esperando a fase do START com BUSY")
      wr(CP_R_CTRL, ctrl);                            // deve setar STATUS.ERR e ser ignorado
    end

    if (soft_rst_at > int'(CP_PH_IDLE)) begin
      wait_phase(coproc_env_phase_e'(soft_rst_at), tmo, ok);
      if (!ok) begin `uvm_error("COPROC_VSEQ", "timeout esperando a fase do SOFT_RST") return; end
      wait_cycles(soft_rst_delay);
      wr(CP_R_CTRL, {29'd0, 1'b1, irq_en, 1'b0});
      wait_cycles(12);
      rd(CP_R_STATUS, st);
      aborted = 1;
      return;
    end

    if (expect_dma_err) begin
      poll_status(32'h5, 32'h4, tmo, ok, st);       // ERR = 1 e BUSY = 0
      if (!ok) `uvm_error("COPROC_VSEQ", $sformatf("timeout esperando STATUS.ERR (STATUS=0x%08h)", st))
      if (st[1]) `uvm_error("COPROC_VSEQ", "STATUS.DONE = 1 numa operacao com erro do DMA")
      wr(CP_R_STATUS, 32'h4);
      rd(CP_R_STATUS, st);
      aborted = 1;
      return;
    end

    if (irq_en) begin
      wait_irq(1, tmo, ok);
      if (!ok) begin `uvm_error("COPROC_VSEQ", "timeout esperando irq_o") return; end
      wait_cycles(hold_cycles);
      wr(CP_R_STATUS, (start_busy_at >= 0) ? 32'h6 : 32'h2);
      wait_irq(0, 8, ok);
      if (!ok) `uvm_error("COPROC_VSEQ", "irq_o nao caiu apos o W1C")
    end else begin
      poll_status(32'h3, 32'h2, tmo, ok, st);       // DONE = 1 e BUSY = 0
      if (!ok) begin `uvm_error("COPROC_VSEQ", $sformatf("timeout esperando STATUS.DONE (STATUS=0x%08h)", st)) return; end
      wait_cycles(hold_cycles);
      wr(CP_R_STATUS, (start_busy_at >= 0) ? 32'h6 : 32'h2);
    end
    rd(CP_R_STATUS, st);
    if (check_mem) void'(p_sequencer.sb.check_mem_c(p_sequencer.dma.mem, addr_c));
    if (p_sequencer.dma.read_word(addr_c + 4*nn) != 32'hDEAD_BEEF)
      `uvm_error("E2E_C", "o DMA emulado escreveu depois do fim de C (sentinela)")
    finished = 1;
  endtask
endclass
