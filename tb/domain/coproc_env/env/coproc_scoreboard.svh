// -----------------------------------------------------------------------------
// coproc_scoreboard - checagem do systolic_coprocessor (spec secao 6).
// Rastreia a operacao so pelos eventos dos monitores (ap_coproc_cfg, ap_dma_cfg,
// ap_axi, ap_irq), sem olhar sinais internos do RTL.
//
//   ID de erro       Regra
//   REGS             leitura de ADDR_*, CTRL, DIM_M/N/K e STATUS (BUSY/DONE/ERR) vs. modelo
//   DMA_PROG         programacao do DMA: MEM_ADDR, AXI_ADDR, XFER_LEN = N^2, CTRL = START|DIR<<1
//   DMA_ORDER        ordem das fases DMA_A -> DMA_B -> DMA_C e dos acessos em cada fase
//   DMA_W1C          limpeza do STATUS do DMA com 0x6 apos o polling ver DONE
//   DMA_IDLE         acesso em dma_cfg_* sem operacao em andamento
//   DMA_RST          SOFT_RST do coprocessador nao propagou CTRL.SOFT_RST ao DMA
//   AXI_RESP         OKAY nas portas validas; SLVERR em endereco/direcao invalidos
//   AXI_COUNT        N^2 palavras por fase (A, B e C), sem palavras extras
//   COPROC_C         palavra de C lida em 0x2000_0008 diverge do Golden Model
//   COPROC_AB        C lida antes de A e B completos
//   IRQ_EARLY        irq_o subiu antes do fim da transferencia DMA_C
//   IRQ_MASK         irq_o subiu com CTRL.IRQ_EN = 0
//   IRQ_TIMING       irq_o subiu mais de irq_window ciclos apos o fim de DMA_C
//   IRQ_MISSING      irq_o nao subiu apos DMA_C com IRQ_EN = 1
//   IRQ_FALL         irq_o nao caiu no ciclo seguinte ao W1C de STATUS.DONE
//   IRQ_SPUR         irq_o caiu sem W1C nem SOFT_RST
//   PENDING          operacao inacabada no check_phase
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_coproc_cfg)
`uvm_analysis_imp_decl(_dma_cfg)
`uvm_analysis_imp_decl(_axi)
`uvm_analysis_imp_decl(_irq)

class coproc_scoreboard extends uvm_component;
  `uvm_component_utils(coproc_scoreboard)

  uvm_analysis_imp_coproc_cfg #(coproc_cfg_seq_item, coproc_scoreboard) imp_coproc_cfg;
  uvm_analysis_imp_dma_cfg    #(dma_cfg_seq_item,    coproc_scoreboard) imp_dma_cfg;
  uvm_analysis_imp_axi        #(dma_axi_seq_item,    coproc_scoreboard) imp_axi;
  uvm_analysis_imp_irq        #(coproc_irq_seq_item, coproc_scoreboard) imp_irq;
  uvm_analysis_port #(coproc_cov_item)                                  ap_cov;

  virtual coproc_irq_if vif;              // so relogio, contador de ciclos e nivel de irq
  coproc_env_ref_model    ref_model;

  // Parametros de sintese (uvm_config_db, propagados ao Golden Model)
  int n, round_mode, shift_bits, nn;
  int unsigned irq_window = 0;            // 0 = valor padrao calculado no build

  // Modelo dos registradores MMIO
  bit [31:0] m_addr_a, m_addr_b, m_addr_c;
  bit        m_irq_en, done_exp, err_exp;

  // Estado da operacao
  bit              op_active;
  bit [31:0]       op_addr[3];
  coproc_env_phase_e   cur_phase = CP_PH_IDLE;
  int              dma_ph;                // 0 = A, 1 = B, 2 = C (fase sendo programada/executada)
  int              dma_step;              // 0..3 escritas de programacao; 4 = START visto (polling)
  bit              poll_done, poll_err;
  int unsigned     cnt[3];
  int              a_vals[], b_vals[];
  longint unsigned op_start_cyc, last_evt_cyc;
  int unsigned     b2b_count;

  // Interrupcao
  bit              dmac_pending;          // DMA_C concluiu e irq_o ainda nao subiu
  longint unsigned dmac_cyc;
  bit              irq_high;
  longint unsigned rose_cyc;
  bit              w1c_pending;           // W1C de DONE com irq_o em 1
  longint unsigned w1c_cyc;
  bit              soft_fall_ok;          // SOFT_RST autoriza a descida de irq_o
  bit              dma_rst_pending;
  longint unsigned soft_cyc;

  // Estatisticas
  int unsigned n_ops_started, n_ops_done, n_ops_err, n_ops_aborted, n_c_checked, n_irq, n_errors;

  uvm_event phase_ev, irq_rose_ev, irq_fell_ev;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    imp_coproc_cfg = new("imp_coproc_cfg", this);
    imp_dma_cfg    = new("imp_dma_cfg", this);
    imp_axi        = new("imp_axi", this);
    imp_irq        = new("imp_irq", this);
    ap_cov         = new("ap_cov", this);
    phase_ev       = new("phase_ev");
    irq_rose_ev    = new("irq_rose_ev");
    irq_fell_ev    = new("irq_fell_ev");
    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", n))          `uvm_fatal("CFG", "ARRAY_SIZE ausente no config_db")
    if (!uvm_config_db#(int)::get(this, "", "ROUND_MODE", round_mode)) `uvm_fatal("CFG", "ROUND_MODE ausente no config_db")
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", shift_bits)) `uvm_fatal("CFG", "SHIFT_BITS ausente no config_db")
    if (!uvm_config_db#(virtual coproc_irq_if)::get(this, "", "irq_vif", vif))
      `uvm_fatal("NOVIF", "coproc_irq_if ausente no config_db (chave \"irq_vif\")")
    nn = n * n;
    // Medido no RTL: irq_o sobe 2 ciclos apos o W1C do STATUS do DMA na fase C
    // (S_CLR -> S_DONE -> ST_DONE). Janela da spec: N ciclos, com piso de 3.
    if (irq_window == 0) irq_window = (n > 3) ? n : 3;
    ref_model = new();
    ref_model.init(n, round_mode, shift_bits);
    `uvm_info("COPROC_SB", $sformatf("Golden Model iniciado: ARRAY_SIZE=%0d ROUND_MODE=%0d SHIFT_BITS=%0d (janela de IRQ=%0d ciclos)",
              n, round_mode, shift_bits, irq_window), UVM_LOW)
  endfunction

  function void err(string id, string msg);
    n_errors++;
    `uvm_error(id, msg)
  endfunction

  function void set_phase(coproc_env_phase_e p);
    if (p != cur_phase) begin
      `uvm_info("COPROC_SB", $sformatf("fase %s -> %s", cur_phase.name(), p.name()), UVM_HIGH)
      cur_phase = p;
      phase_ev.trigger();
    end
  endfunction

  function void cov(coproc_cov_item c);
    ap_cov.write(c);
  endfunction

  function coproc_cov_item new_cov(coproc_cov_kind_e k);
    coproc_cov_item c = coproc_cov_item::type_id::create("cov");
    c.kind = k; c.phase = cur_phase; c.irq_en = m_irq_en;
    return c;
  endfunction

  function void end_op(bit ok, longint unsigned cyc);
    op_active    = 0;
    last_evt_cyc = cyc;
    set_phase(CP_PH_IDLE);
  endfunction

  // ===================================================================== MMIO
  function void write_coproc_cfg(coproc_cfg_seq_item t);
    if (t.we) mmio_write(t); else mmio_read(t);
  endfunction

  function void mmio_write(coproc_cfg_seq_item t);
    coproc_cov_item c;
    case (t.addr)
      CP_R_CTRL: if (t.be[0]) begin
        m_irq_en = t.wdata[1];
        if (t.wdata[2]) begin                                   // SOFT_RST
          c = new_cov(COV_SOFT_RST); cov(c);
          `uvm_info("COPROC_SB", $sformatf("SOFT_RST na fase %s", cur_phase.name()), UVM_MEDIUM)
          if (op_active) n_ops_aborted++;
          done_exp = 0; err_exp = 0; dmac_pending = 0;
          ref_model.reset_op();
          soft_fall_ok    = 1;
          dma_rst_pending = 1;
          soft_cyc        = t.cyc;
          end_op(0, t.cyc);
        end else if (t.wdata[0]) begin                          // START
          if (op_active) begin
            c = new_cov(COV_START_BUSY); cov(c);
            err_exp = 1;
            last_evt_cyc = t.cyc;
            `uvm_info("COPROC_SB", "START com BUSY = 1: STATUS.ERR esperado", UVM_MEDIUM)
          end else begin
            start_op(t.cyc);
          end
        end
      end
      CP_R_STATUS: if (t.be[0]) begin
        if (t.wdata[1]) begin
          done_exp = 0;
          if (irq_high) begin w1c_pending = 1; w1c_cyc = t.cyc; end
        end
        if (t.wdata[2]) err_exp = 0;
      end
      CP_R_ADDR_A: if (!op_active) m_addr_a = apply_be(m_addr_a, t.wdata, t.be);
      CP_R_ADDR_B: if (!op_active) m_addr_b = apply_be(m_addr_b, t.wdata, t.be);
      CP_R_ADDR_C: if (!op_active) m_addr_c = apply_be(m_addr_c, t.wdata, t.be);
      default: ;
    endcase
  endfunction

  static function bit [31:0] apply_be(bit [31:0] cur, bit [31:0] wd, bit [3:0] be);
    bit [31:0] r = cur;
    for (int l = 0; l < 4; l++) if (be[l]) r[l*8 +: 8] = wd[l*8 +: 8];
    return {r[31:2], 2'b00};
  endfunction

  function void start_op(longint unsigned cyc);
    coproc_cov_item c;
    op_active = 1;
    op_addr[0] = m_addr_a; op_addr[1] = m_addr_b; op_addr[2] = m_addr_c;
    dma_ph = 0; dma_step = 0; poll_done = 0; poll_err = 0;
    cnt[0] = 0; cnt[1] = 0; cnt[2] = 0;
    a_vals = new[nn]; b_vals = new[nn];
    dmac_pending = 0;
    op_start_cyc = cyc; last_evt_cyc = cyc;
    ref_model.reset_op();
    n_ops_started++;
    b2b_count++;
    c = new_cov(COV_OP_START); cov(c);
    c = new_cov(COV_B2B); c.b2b_count = b2b_count; cov(c);
    set_phase(CP_PH_A);
    `uvm_info("COPROC_SB", $sformatf("operacao #%0d: A=0x%08h B=0x%08h C=0x%08h IRQ_EN=%0b",
              n_ops_started, op_addr[0], op_addr[1], op_addr[2], m_irq_en), UVM_MEDIUM)
  endfunction

  function void mmio_read(coproc_cfg_seq_item t);
    bit gray = (t.cyc <= last_evt_cyc + 4);   // transicoes de BUSY/DONE/ERR ainda em curso
    case (t.addr)
      CP_R_DIM_M, CP_R_DIM_N, CP_R_DIM_K:
        if (t.rdata !== n) err("REGS", $sformatf("DIM (0x%02h) = %0d, esperado ARRAY_SIZE = %0d", t.addr, t.rdata, n));
      CP_R_ADDR_A: if (t.rdata !== m_addr_a) err("REGS", $sformatf("ADDR_A = 0x%08h, esperado 0x%08h", t.rdata, m_addr_a));
      CP_R_ADDR_B: if (t.rdata !== m_addr_b) err("REGS", $sformatf("ADDR_B = 0x%08h, esperado 0x%08h", t.rdata, m_addr_b));
      CP_R_ADDR_C: if (t.rdata !== m_addr_c) err("REGS", $sformatf("ADDR_C = 0x%08h, esperado 0x%08h", t.rdata, m_addr_c));
      CP_R_CTRL:   if (t.rdata !== {30'd0, m_irq_en, 1'b0}) err("REGS", $sformatf("CTRL = 0x%08h, esperado 0x%08h", t.rdata, {30'd0, m_irq_en, 1'b0}));
      CP_R_STATUS: if (!gray) begin
        if (t.rdata[0] !== op_active) err("REGS", $sformatf("STATUS.BUSY = %0b, esperado %0b (fase %s)", t.rdata[0], op_active, cur_phase.name()));
        if (t.rdata[1] !== done_exp)  err("REGS", $sformatf("STATUS.DONE = %0b, esperado %0b", t.rdata[1], done_exp));
        if (t.rdata[2] !== err_exp)   err("REGS", $sformatf("STATUS.ERR = %0b, esperado %0b", t.rdata[2], err_exp));
      end
      default: if (t.rdata !== 32'h0) err("REGS", $sformatf("offset nao mapeado 0x%02h leu 0x%08h", t.addr, t.rdata));
    endcase
  endfunction

  // ===================================================================== dma_cfg_*
  function void write_dma_cfg(dma_cfg_seq_item t);
    bit [31:0] exp_mem, exp_axi, exp_ctrl;
    if (t.we && t.addr == CP_D_CTRL && t.wdata[3]) begin           // SOFT_RST propagado ao DMA
      if (!dma_rst_pending) err("DMA_RST", "CTRL.SOFT_RST escrito no DMA sem SOFT_RST do coprocessador");
      dma_rst_pending = 0;
      return;
    end
    if (!op_active) begin
      if (t.cyc <= last_evt_cyc) return;                        // mesma borda do fim/abort da operacao
      err("DMA_IDLE", $sformatf("acesso ao DMA sem operacao em andamento: %s", t.convert2string()));
      return;
    end
    if (cur_phase == CP_PH_COMPUTE) begin                          // programacao de C comeca
      if (dma_ph != 2) err("DMA_ORDER", "programacao do DMA apos COMPUTE fora da fase C");
      set_phase(CP_PH_C);
    end
    exp_mem  = op_addr[dma_ph];
    exp_axi  = (dma_ph == 0) ? CP_AXI_IN_A : (dma_ph == 1) ? CP_AXI_IN_B : CP_AXI_OUT_C;
    exp_ctrl = (dma_ph == 2) ? 32'h3 : 32'h1;
    if (dma_step < 4) begin
      bit [7:0]  exp_off[4] = '{CP_D_MEM_ADDR, CP_D_AXI_ADDR, CP_D_XFER_LEN, CP_D_CTRL};
      bit [31:0] exp_val[4];
      exp_val[0] = exp_mem; exp_val[1] = exp_axi; exp_val[2] = nn; exp_val[3] = exp_ctrl;
      if (!t.we || t.addr != exp_off[dma_step]) begin
        err("DMA_ORDER", $sformatf("fase %0s: esperado %s do offset 0x%02h, observado %s",
            ph_name(dma_ph), "escrita", exp_off[dma_step], t.convert2string()));
        return;
      end
      if (t.wdata !== exp_val[dma_step])
        err("DMA_PROG", $sformatf("fase %0s: offset 0x%02h = 0x%08h, esperado 0x%08h",
            ph_name(dma_ph), t.addr, t.wdata, exp_val[dma_step]));
      dma_step++;
      if (dma_step == 4) begin poll_done = 0; poll_err = 0; cnt[dma_ph] = 0; end
      return;
    end
    // dma_step == 4: polling de STATUS e limpeza W1C
    if (!t.we) begin
      if (t.addr != CP_D_STATUS) err("DMA_ORDER", $sformatf("leitura inesperada do DMA: %s", t.convert2string()));
      else if (t.rdata[1]) begin poll_done = 1; poll_err = t.rdata[2]; end
      return;
    end
    if (t.addr != CP_D_STATUS || !poll_done) begin
      err("DMA_ORDER", $sformatf("fase %0s: escrita antes do STATUS.DONE do DMA: %s", ph_name(dma_ph), t.convert2string()));
      return;
    end
    if (t.wdata[2:1] !== 2'b11) err("DMA_W1C", $sformatf("limpeza do STATUS do DMA com 0x%08h, esperado 0x6", t.wdata));
    phase_complete(t.cyc);
  endfunction

  static function string ph_name(int p);
    return (p == 0) ? "DMA_A" : (p == 1) ? "DMA_B" : "DMA_C";
  endfunction

  function void phase_complete(longint unsigned cyc);
    if (poll_err) begin
      `uvm_info("COPROC_SB", $sformatf("DMA reportou ERR na fase %s: operacao encerrada com STATUS.ERR", ph_name(dma_ph)), UVM_MEDIUM)
      err_exp = 1;
      n_ops_err++;
      end_op(0, cyc);
      return;
    end
    if (cnt[dma_ph] != nn)
      err("AXI_COUNT", $sformatf("fase %s concluiu com %0d palavras AXI, esperado %0d", ph_name(dma_ph), cnt[dma_ph], nn));
    case (dma_ph)
      0: begin dma_ph = 1; dma_step = 0; set_phase(CP_PH_B); end
      1: begin dma_ph = 2; dma_step = 0; set_phase(CP_PH_COMPUTE); end
      2: begin
        dma_step     = 0;
        done_exp     = 1;
        dmac_pending = 1;
        dmac_cyc     = cyc;
        n_ops_done++;
        end_op(1, cyc);
      end
    endcase
  endfunction

  // ===================================================================== AXI4-Lite
  function void write_axi(dma_axi_seq_item t);
    coproc_cov_item c = new_cov(COV_AXI);
    axi_kind_e      k;
    bit             valid_port;
    if (t.is_write && t.addr == CP_AXI_IN_A)       k = AXI_K_IN_A;
    else if (t.is_write && t.addr == CP_AXI_IN_B)  k = AXI_K_IN_B;
    else if (!t.is_write && t.addr == CP_AXI_OUT_C) k = AXI_K_OUT_C;
    else                                         k = AXI_K_INVALID;
    c.axi_kind = k; c.gap = t.gap; cov(c);

    valid_port = (k != AXI_K_INVALID);
    if (valid_port && t.resp !== 2'b00) err("AXI_RESP", $sformatf("resposta %0d em porta valida: %s", t.resp, t.convert2string()));
    if (!valid_port) begin
      if (t.resp !== 2'b10) err("AXI_RESP", $sformatf("endereco/direcao invalido sem SLVERR: %s", t.convert2string()));
      return;
    end
    if (!op_active) begin
      if (t.end_cyc <= last_evt_cyc) return;                    // mesma borda do SOFT_RST
      err("AXI_COUNT", $sformatf("transacao AXI sem operacao em andamento: %s", t.convert2string()));
      return;
    end
    case (k)
      AXI_K_IN_A: begin
        if (dma_ph != 0 || dma_step != 4) err("DMA_ORDER", "escrita em IN_A fora da fase DMA_A");
        if (cnt[0] >= nn) begin err("AXI_COUNT", "palavra extra em IN_A"); return; end
        a_vals[cnt[0]] = int'(t.wdata);
        ref_model.push_a(cnt[0], int'(t.wdata));
        cnt[0]++;
      end
      AXI_K_IN_B: begin
        if (dma_ph != 1 || dma_step != 4) err("DMA_ORDER", "escrita em IN_B fora da fase DMA_B");
        if (cnt[1] >= nn) begin err("AXI_COUNT", "palavra extra em IN_B"); return; end
        b_vals[cnt[1]] = int'(t.wdata);
        ref_model.push_b(cnt[1], int'(t.wdata));
        cnt[1]++;
      end
      AXI_K_OUT_C: begin
        int r;
        if (dma_ph != 2 || dma_step != 4) err("DMA_ORDER", "leitura de OUT_C fora da fase DMA_C");
        if (cnt[2] >= nn) begin err("AXI_COUNT", "palavra extra lida de OUT_C"); return; end
        if (cnt[2] == 0) begin
          if (ref_model.compute() != 0 || cnt[0] != nn || cnt[1] != nn)
            err("COPROC_AB", $sformatf("C lida com A=%0d e B=%0d palavras recebidas (esperado %0d)", cnt[0], cnt[1], nn));
          sample_arith();
        end
        r = ref_model.check_c(cnt[2], int'(t.rdata));
        if (r != 0)
          err("COPROC_C", $sformatf("C[%0d][%0d] observado 0x%08h, esperado 0x%08h",
              cnt[2] / n, cnt[2] % n, t.rdata, ref_model.expected(cnt[2])));
        else n_c_checked++;
        cnt[2]++;
      end
      default: ;
    endcase
  endfunction

  // Amostras aritmeticas para a cobertura: pares (a, b) usados em cada produto,
  // valores de canto e bit de guarda do arredondamento de cada elemento de C.
  function void sample_arith();
    coproc_cov_item c;
    foreach (a_vals[i]) begin c = new_cov(COV_VALUE); c.val = a_vals[i]; cov(c); end
    foreach (b_vals[i]) begin c = new_cov(COV_VALUE); c.val = b_vals[i]; cov(c); end
    for (int i = 0; i < n; i++)
      for (int j = 0; j < n; j++) begin
        logic signed [127:0] acc = 0;
        for (int k = 0; k < n; k++) begin
          c = new_cov(COV_AB_PAIR); c.a_val = a_vals[i*n + k]; c.b_val = b_vals[k*n + j]; cov(c);
          acc += 128'(signed'(a_vals[i*n + k])) * 128'(signed'(b_vals[k*n + j]));
        end
        c = new_cov(COV_C_ELEM);
        c.guard_bit = (shift_bits > 0) ? acc[shift_bits - 1] : 1'b0;
        cov(c);
      end
  endfunction

  // ===================================================================== irq_o
  function void write_irq(coproc_irq_seq_item t);
    coproc_cov_item c;
    if (t.event_type == IRQ_ROSE) begin
      n_irq++;
      if (!m_irq_en)
        err("IRQ_MASK", $sformatf("irq_o subiu com CTRL.IRQ_EN = 0 (cyc %0d)", t.cyc));
      else if (!dmac_pending && !done_exp)
        err("IRQ_EARLY", $sformatf("irq_o subiu antes do fim de DMA_C (cyc %0d, fase %s)", t.cyc, cur_phase.name()));
      else if (dmac_pending && t.cyc > dmac_cyc + irq_window)
        err("IRQ_TIMING", $sformatf("irq_o subiu %0d ciclos apos DMA_C (maximo %0d)", t.cyc - dmac_cyc, irq_window));
      else if (dmac_pending) begin
        `uvm_info("COPROC_SB", $sformatf("irq_o subiu %0d ciclos apos o fim de DMA_C", t.cyc - dmac_cyc), UVM_MEDIUM)
        c = new_cov(COV_IRQ); c.stage = IRQ_STAGE_ROSE_AFTER_C; cov(c);
      end
      dmac_pending = 0;
      irq_high = 1; rose_cyc = t.cyc;
      irq_rose_ev.trigger();
    end else begin
      if (w1c_pending) begin
        if (t.cyc > w1c_cyc + 1)
          err("IRQ_FALL", $sformatf("irq_o caiu %0d ciclos apos o W1C (esperado 1)", t.cyc - w1c_cyc));
        if (t.cyc >= rose_cyc + 2) begin c = new_cov(COV_IRQ); c.stage = IRQ_STAGE_HELD_HIGH; cov(c); end
        c = new_cov(COV_IRQ); c.stage = IRQ_STAGE_CLEARED_W1C; cov(c);
      end else if (!soft_fall_ok) begin
        err("IRQ_SPUR", $sformatf("irq_o caiu sem W1C nem SOFT_RST (cyc %0d)", t.cyc));
      end
      irq_high = 0; w1c_pending = 0; soft_fall_ok = 0;
      irq_fell_ev.trigger();
    end
  endfunction

  // Prazos que dependem da passagem do tempo (subida obrigatoria, descida apos W1C,
  // propagacao do SOFT_RST ao DMA).
  task run_phase(uvm_phase phase);
    forever begin
      @(vif.mon_cb);
      if (vif.rst_n_i !== 1'b1) continue;
      if (dmac_pending && m_irq_en && vif.mon_cb.cyc > dmac_cyc + irq_window + 1) begin
        err("IRQ_MISSING", $sformatf("irq_o nao subiu ate %0d ciclos apos DMA_C com IRQ_EN = 1", irq_window));
        dmac_pending = 0;
      end
      if (dmac_pending && !m_irq_en && vif.mon_cb.cyc > dmac_cyc + irq_window + 1) dmac_pending = 0;
      if (w1c_pending && vif.mon_cb.cyc > w1c_cyc + 3) begin
        err("IRQ_FALL", "irq_o continuou em 1 depois do W1C de STATUS.DONE");
        w1c_pending = 0;
      end
      if (dma_rst_pending && vif.mon_cb.cyc > soft_cyc + 64) begin
        err("DMA_RST", "SOFT_RST do coprocessador nao chegou ao DMA (CTRL.SOFT_RST) em 64 ciclos");
        dma_rst_pending = 0;
      end
      if (soft_fall_ok && !irq_high && vif.mon_cb.cyc > soft_cyc + 4) soft_fall_ok = 0;
    end
  endtask

  // Fim a fim: C gravada pelo DMA emulado na memoria comportamental == Golden Model
  function int check_mem_c(dma_emu_mem mem, bit [31:0] addr_c);
    int bad = 0;
    for (int i = 0; i < nn; i++) begin
      bit [31:0] got = mem.read_word(addr_c + 4*i);
      if (got !== ref_model.expected(i)) begin
        bad++;
        err("E2E_C", $sformatf("memoria em 0x%08h (C[%0d][%0d]) = 0x%08h, esperado 0x%08h",
            addr_c + 4*i, i / n, i % n, got, ref_model.expected(i)));
      end
    end
    return bad;
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (op_active) err("PENDING", $sformatf("operacao inacabada na fase %s", cur_phase.name()));
    if (dma_rst_pending) err("PENDING", "SOFT_RST nao propagado ao DMA");
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COPROC_SB_SUMMARY", $sformatf(
      "N=%0d ROUND_MODE=%0d SHIFT_BITS=%0d | operacoes: iniciadas=%0d concluidas=%0d com_erro=%0d abortadas=%0d | C verificados=%0d | irq=%0d | erros=%0d",
      n, round_mode, shift_bits, n_ops_started, n_ops_done, n_ops_err, n_ops_aborted, n_c_checked, n_irq, n_errors), UVM_NONE)
  endfunction
endclass
