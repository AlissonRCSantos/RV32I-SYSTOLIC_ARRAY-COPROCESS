// -----------------------------------------------------------------------------
// coproc_dma_scoreboard - checagem End-to-End Memoria -> Memoria + protocolo + IRQ.
//
//  ap_coproc_cfg : acessos MMIO ao coprocessador (START, ADDR_*, STATUS, SOFT_RST)
//  ap_mem        : leituras de A/B e escritas de C do DMA na RAM (lado da RAM)
//  ap_dma_cfg    : programacao do DMA feita pelo coproc_dma_ctrl (passivo)
//  ap_axi        : beats AXI4-Lite DMA <-> coproc_axi_slave (passivo)
//  ap_irq        : bordas de irq_o
//
// O esperado vem do Golden Model (DPI-C/Python) alimentado SO com o que o DMA leu da RAM, nunca
// com saida do DUT. Todo tempo usado aqui e o instante em que o monitor publica o item
// (mesma borda de amostragem do monitor).
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_ccfg)
`uvm_analysis_imp_decl(_dcfg)
`uvm_analysis_imp_decl(_mem)
`uvm_analysis_imp_decl(_axi)
`uvm_analysis_imp_decl(_irq)

class coproc_dma_scoreboard extends uvm_component;
  `uvm_component_utils(coproc_dma_scoreboard)

  uvm_analysis_imp_ccfg #(coproc_cfg_seq_item, coproc_dma_scoreboard) ccfg_imp;
  uvm_analysis_imp_dcfg #(dma_cfg_seq_item,    coproc_dma_scoreboard) dcfg_imp;
  uvm_analysis_imp_mem  #(dma_mem_seq_item,    coproc_dma_scoreboard) mem_imp;
  uvm_analysis_imp_axi  #(dma_axi_seq_item,    coproc_dma_scoreboard) axi_imp;
  uvm_analysis_imp_irq  #(coproc_irq_seq_item, coproc_dma_scoreboard) irq_imp;
  uvm_analysis_port     #(coproc_dma_op_item)                         ap_op;

  // ---- parametros (config_db) e knobs
  int unsigned n, n2, round_mode, shift_bits;
  real         clk_ns          = 10.0;
  int unsigned irq_window_cyc  = 64;    // irq_o deve subir ate N ciclos apos a ultima escrita de C
  int unsigned fall_window_cyc = 3;     // irq_o deve cair ate N ciclos apos W1C / SOFT_RST
  int unsigned quiet_cyc       = 4;     // folga p/ atividade residual apos SOFT_RST
  real         op_timeout_ns   = 5_000_000.0;

  coproc_ref_wrapper ref_m;

  // ---- estado do modelo dos registradores do coprocessador
  bit          irq_en_s, done_shadow, err_shadow, irq_level;
  bit [31:0]   sh_a, sh_b, sh_c;

  // ---- estado da operacao corrente
  coproc_dma_op_item cur;
  bit          op_active, data_complete, compute_done, pending_retire;
  int unsigned rd_cnt, wr_cnt, axi_wr_cnt, axi_rd_cnt, dma_phase;
  real         last_wr_ns;
  int          mem_rd_data[]; bit mem_rd_valid[];     // [0 .. 2*n2-1]
  int          axi_wr_data[]; bit axi_wr_valid[];     // [0 .. 2*n2-1]
  bit [31:0]   mem_wr_data[]; bit mem_wr_valid[];     // [0 .. n2-1]
  bit [31:0]   axi_rd_data[]; bit axi_rd_valid[];     // [0 .. n2-1]
  bit [31:0]   dc_mem, dc_axi, dc_len;

  // ---- prazos
  bit  rise_expected, expect_fall;
  real rise_deadline, fall_deadline, quiet_until;
  int  dma_rst_pending;

  // ---- estatisticas
  int unsigned ops_started, ops_done, ops_pass, ops_fail, ops_aborted;
  int unsigned words_checked, words_bad, n_errors, soft_rsts;
  int unsigned op_seq_ctr;
  bit          has_prev; bit prev_irq_en;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int v;
    super.build_phase(phase);
    ccfg_imp = new("ccfg_imp", this);
    dcfg_imp = new("dcfg_imp", this);
    mem_imp  = new("mem_imp",  this);
    axi_imp  = new("axi_imp",  this);
    irq_imp  = new("irq_imp",  this);
    ap_op    = new("ap_op",    this);

    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", v)) `uvm_fatal("CFG", "ARRAY_SIZE nao definido no config_db")
    n = v;
    if (!uvm_config_db#(int)::get(this, "", "ROUND_MODE", v)) `uvm_fatal("CFG", "ROUND_MODE nao definido no config_db")
    round_mode = v;
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", v)) `uvm_fatal("CFG", "SHIFT_BITS nao definido no config_db")
    shift_bits = v;
    void'(uvm_config_db#(real)::get(this, "", "clk_period_ns", clk_ns));
    n2 = n * n;

    ref_m = new();
    ref_m.init(n, round_mode, shift_bits);
    `uvm_info("SB", $sformatf("Golden model inicializado: ARRAY_SIZE=%0d ROUND_MODE=%0d SHIFT_BITS=%0d",
                              n, round_mode, shift_bits), UVM_LOW)
  endfunction

  // ===========================================================================
  // utilidades
  // ===========================================================================
  function real now_ns();  return $realtime; endfunction
  function real cyc2ns(int unsigned c); return c * clk_ns; endfunction

  function void op_err(string id, string msg);
    n_errors++;
    if (cur != null) cur.errors++;
    `uvm_error(id, msg)
  endfunction

  function coproc_phase_e current_phase();
    if (!op_active)              return PH_IDLE;
    if (axi_wr_cnt < n2)         return PH_DMA_A;
    if (axi_wr_cnt < 2*n2)       return PH_DMA_B;
    if (axi_rd_cnt == 0)         return PH_COMPUTE;
    return PH_DMA_C;
  endfunction

  // ===========================================================================
  // ciclo de vida de uma operacao
  // ===========================================================================
  function void begin_op();
    flush_pending_retire();
    cur = coproc_dma_op_item::type_id::create($sformatf("op%0d", op_seq_ctr));
    cur.n = n; cur.addr_a = sh_a; cur.addr_b = sh_b; cur.addr_c = sh_c; cur.irq_en = irq_en_s;
    cur.op_seq = op_seq_ctr++; cur.has_prev = has_prev; cur.prev_irq_en = prev_irq_en;
    cur.a_obs = new[n2]; cur.b_obs = new[n2]; cur.c_obs = new[n2]; cur.c_exp = new[n2];
    cur.t_start_ns = now_ns();
    has_prev = 1; prev_irq_en = irq_en_s;

    mem_rd_data = new[2*n2]; mem_rd_valid = new[2*n2]; axi_wr_data = new[2*n2]; axi_wr_valid = new[2*n2];
    mem_wr_data = new[n2];   mem_wr_valid = new[n2];   axi_rd_data = new[n2];   axi_rd_valid = new[n2];
    foreach (mem_rd_valid[i]) begin mem_rd_valid[i] = 0; axi_wr_valid[i] = 0; end
    foreach (mem_wr_valid[i]) begin mem_wr_valid[i] = 0; axi_rd_valid[i] = 0; end

    op_active = 1; data_complete = 0; compute_done = 0;
    rd_cnt = 0; wr_cnt = 0; axi_wr_cnt = 0; axi_rd_cnt = 0; dma_phase = 0;
    ref_m.reset_op();
    ops_started++;
    `uvm_info("SB", $sformatf("START #%0d: A=0x%08h B=0x%08h C=0x%08h IRQ_EN=%0b", cur.op_seq,
                              sh_a, sh_b, sh_c, irq_en_s), UVM_MEDIUM)
    if (sh_a + 4*n2 > 32'h1_0000 || sh_b + 4*n2 > 32'h1_0000 || sh_c + 4*n2 > 32'h1_0000)
      `uvm_warning("SB", "matriz ultrapassa a RAM de 64 KB (estimulo invalido)")
  endfunction

  // DONE foi observado (irq_o ou polling de STATUS)
  function void mark_done(string how);
    if (!op_active) return;
    cur.t_done_ns = now_ns();
    cur.latency_cycles = (cur.t_done_ns - cur.t_start_ns) / clk_ns;
    cur.done_by_poll = (how == "poll");
    op_active = 0; done_shadow = 1; pending_retire = 1;
    ops_done++;
    if (cur.errors == 0) ops_pass++; else ops_fail++;
    `uvm_info("SB", $sformatf("DONE #%0d (via %s): latencia=%0.0f ciclos, %s", cur.op_seq, how,
              cur.latency_cycles, (cur.errors == 0) ? "E2E OK" : "E2E COM ERROS"), UVM_MEDIUM)
  endfunction

  // publica o item para a cobertura
  function void retire_op();
    if (!pending_retire || cur == null) return;
    pending_retire = 0;
    ap_op.write(cur);
  endfunction

  function void flush_pending_retire();
    retire_op();
  endfunction

  function void abort_op(bit by_softrst_idle);
    coproc_dma_op_item a;
    flush_pending_retire();
    if (by_softrst_idle) begin
      a = coproc_dma_op_item::type_id::create("softrst_idle");
      a.n = n; a.aborted = 1; a.abort_phase = PH_IDLE; a.op_seq = op_seq_ctr;
    end else begin
      a = cur;
      a.aborted = 1; a.abort_phase = current_phase();
      ops_aborted++;
      op_active = 0;
      `uvm_info("SB", $sformatf("SOFT_RST abortou a op #%0d na fase %s (A:%0d/%0d lidas, C:%0d/%0d escritas)",
                a.op_seq, a.abort_phase.name(), rd_cnt, 2*n2, wr_cnt, n2), UVM_MEDIUM)
    end
    ap_op.write(a);
  endfunction

  // ===========================================================================
  // ap_coproc_cfg : MMIO do coprocessador
  // ===========================================================================
  function void write_ccfg(coproc_cfg_seq_item t);
    if (t.we === 1'b1) handle_cfg_write(t);
    else               handle_cfg_read(t);
  endfunction

  function void set_expect_fall();
    expect_fall = 1; fall_deadline = now_ns() + cyc2ns(fall_window_cyc);
  endfunction

  function void irq_en_change(bit new_en);
    if (irq_level && irq_en_s && !new_en) set_expect_fall();
    if (done_shadow && new_en && !irq_en_s && !irq_level) begin
      rise_expected = 1; rise_deadline = now_ns() + cyc2ns(fall_window_cyc);
    end
    irq_en_s = new_en;
  endfunction

  function void handle_cfg_write(coproc_cfg_seq_item t);
    case (t.addr)
      R_ADDR_A, R_ADDR_B, R_ADDR_C: begin
        if (!op_active) begin
          if (t.addr == R_ADDR_A) sh_a = {t.wdata[31:2], 2'b00};
          if (t.addr == R_ADDR_B) sh_b = {t.wdata[31:2], 2'b00};
          if (t.addr == R_ADDR_C) sh_c = {t.wdata[31:2], 2'b00};
        end   // com BUSY=1 a escrita e ignorada pelo RTL
      end

      R_CTRL: begin
        if (t.wdata[2]) begin
          do_soft_reset(t.wdata[1]);
        end else begin
          irq_en_change(t.wdata[1]);
          if (t.wdata[0]) begin
            if (op_active) begin
              err_shadow = 1;
              `uvm_info("SB", "START com BUSY=1 ignorado (ERR esperado em STATUS)", UVM_MEDIUM)
            end else begin
              begin_op();
            end
          end
        end
      end

      R_STATUS: begin
        if (t.wdata[1] && done_shadow) begin
          done_shadow = 0;
          if (irq_level) set_expect_fall();
          else           retire_op();
        end
        if (t.wdata[2]) err_shadow = 0;
      end
      default: ;
    endcase
  endfunction

  function void do_soft_reset(bit new_en);
    soft_rsts++;
    if (op_active) abort_op(0);
    else           abort_op(1);
    done_shadow = 0; err_shadow = 0; data_complete = 0; compute_done = 0;
    rise_expected = 0;
    if (irq_level) set_expect_fall();
    irq_en_s = new_en;
    dma_rst_pending++;
    dma_phase = 0;
    quiet_until = now_ns() + cyc2ns(quiet_cyc);
  endfunction

  function void handle_cfg_read(coproc_cfg_seq_item t);
    bit [31:0] exp_dim = n;
    case (t.addr)
      R_STATUS: begin
        if (t.rdata[1] && !done_shadow) begin
          if (!op_active)
            op_err("STATUS", "STATUS.DONE=1 sem operacao em andamento (DONE espurio)");
          else begin
            if (!data_complete)
              op_err("DONE_EARLY", $sformatf("STATUS.DONE=1 antes da escrita das N^2=%0d palavras de C na RAM (escritas=%0d)", n2, wr_cnt));
            mark_done("poll");
          end
        end else if (!t.rdata[1] && done_shadow) begin
          op_err("STATUS", "STATUS.DONE caiu sem W1C nem SOFT_RST");
        end
        if (op_active && !data_complete && !t.rdata[0])
          op_err("STATUS", "STATUS.BUSY=0 com operacao em andamento");
        if (!op_active && t.rdata[0])
          op_err("STATUS", "STATUS.BUSY=1 sem operacao em andamento");
        if (t.rdata[2] !== err_shadow)
          op_err("STATUS", $sformatf("STATUS.ERR=%0b, esperado %0b", t.rdata[2], err_shadow));
      end
      R_ADDR_A: if (t.rdata !== sh_a) op_err("REGS", $sformatf("ADDR_A=0x%08h, esperado 0x%08h", t.rdata, sh_a));
      R_ADDR_B: if (t.rdata !== sh_b) op_err("REGS", $sformatf("ADDR_B=0x%08h, esperado 0x%08h", t.rdata, sh_b));
      R_ADDR_C: if (t.rdata !== sh_c) op_err("REGS", $sformatf("ADDR_C=0x%08h, esperado 0x%08h", t.rdata, sh_c));
      R_CTRL:   if (t.rdata !== {30'b0, irq_en_s, 1'b0}) op_err("REGS", $sformatf("CTRL=0x%08h, esperado 0x%08h", t.rdata, {30'b0, irq_en_s, 1'b0}));
      R_DIM_M, R_DIM_N, R_DIM_K:
        if (t.rdata !== exp_dim) op_err("REGS", $sformatf("DIM(0x%02h)=%0d, esperado %0d", t.addr, t.rdata, n));
      default: ;
    endcase
  endfunction

  // ===========================================================================
  // ap_mem : lado da RAM
  // ===========================================================================
  function void write_mem(dma_mem_seq_item t);
    int unsigned k, idx;
    bit [31:0] exp_addr;
    string ph;

    if (!op_active) begin
      if (now_ns() > quiet_until)
        op_err("DMA_IDLE", $sformatf("acesso a RAM do DMA (%s addr=0x%08h) sem operacao ativa", (t.we === 1'b1) ? "WR" : "RD", t.addr));
      return;
    end

    if (t.addr[31:16] != 16'h0)
      op_err("WINDOW", $sformatf("endereco 0x%08h fora da RAM de 64 KB", t.addr));
    if (t.be !== 4'hF)
      op_err("PROTO", $sformatf("mem_be=0x%0h, esperado 0xF", t.be));

    if (t.we !== 1'b1) begin
      // -------------------------- leitura de A / B
      k = rd_cnt;
      if (k >= 2*n2) begin
        op_err("DMA_EXTRA", $sformatf("leitura extra da RAM (addr=0x%08h) apos A e B completas", t.addr));
        return;
      end
      if (k < n2) begin exp_addr = sh_a + 4*k;       ph = "A"; idx = k;
                        ref_m.push_a(idx, int'(t.rdata));  cur.a_obs[idx] = int'(t.rdata);
                        if (t.stall_cycles > 0) cur.stall_a = 1; if (t.stall_cycles > cur.stall_max_a) cur.stall_max_a = t.stall_cycles; end
      else         begin exp_addr = sh_b + 4*(k-n2); ph = "B"; idx = k - n2;
                        ref_m.push_b(idx, int'(t.rdata));  cur.b_obs[idx] = int'(t.rdata);
                        if (t.stall_cycles > 0) cur.stall_b = 1; if (t.stall_cycles > cur.stall_max_b) cur.stall_max_b = t.stall_cycles; end
      if (t.addr !== exp_addr)
        op_err("DMA_ADDR", $sformatf("leitura de %s[%0d]: addr=0x%08h, esperado 0x%08h", ph, idx, t.addr, exp_addr));
      mem_rd_data[k] = int'(t.rdata); mem_rd_valid[k] = 1;
      match_in(k);
      rd_cnt++;
      if (rd_cnt == 2*n2) begin
        if (ref_m.compute() != 0) op_err("REF", "golden model: faltaram palavras de A/B");
        compute_done = 1;
        for (int i = 0; i < n2; i++) cur.c_exp[i] = ref_m.expected(i);
      end
    end else begin
      // -------------------------- escrita de C
      k = wr_cnt;
      if (!compute_done) begin
        op_err("DMA_ORDER", $sformatf("escrita na RAM (0x%08h) antes de A e B terem sido lidas (rd=%0d/%0d)", t.addr, rd_cnt, 2*n2));
        return;
      end
      if (k >= n2) begin
        op_err("WINDOW", $sformatf("escrita extra na RAM (0x%08h): janela de C ja completa", t.addr));
        return;
      end
      if (t.addr < sh_c || t.addr > sh_c + 4*n2 - 4)
        op_err("WINDOW", $sformatf("DMA escreveu FORA da janela de C [0x%08h..0x%08h]: addr=0x%08h",
                                   sh_c, sh_c + 4*n2 - 4, t.addr));
      else if (t.addr !== sh_c + 4*k)
        op_err("DMA_ADDR", $sformatf("escrita de C[%0d][%0d]: addr=0x%08h, esperado 0x%08h", k/n, k%n, t.addr, sh_c + 4*k));
      if (ref_m.check_c(int'(k), t.wdata) != 0) begin
        words_bad++;
        op_err("E2E_C", $sformatf("C[%0d][%0d] divergente: esperado=0x%08h obtido=0x%08h (addr=0x%08h)",
                                  k/n, k%n, ref_m.expected(int'(k)), t.wdata, t.addr));
      end
      words_checked++;
      cur.c_obs[k] = t.wdata;
      mem_wr_data[k] = t.wdata; mem_wr_valid[k] = 1;
      match_out(k);
      if (t.stall_cycles > 0) cur.stall_c = 1;
      if (t.stall_cycles > cur.stall_max_c) cur.stall_max_c = t.stall_cycles;
      wr_cnt++;
      if (wr_cnt == n2) begin
        data_complete = 1;
        last_wr_ns = now_ns();
        if (irq_en_s) begin
          rise_expected = 1; rise_deadline = last_wr_ns + cyc2ns(irq_window_cyc);
        end
      end
    end
  endfunction

  // ===========================================================================
  // ap_axi : transporte AXI4-Lite
  // ===========================================================================
  function void write_axi(dma_axi_seq_item t);
    int unsigned k;
    if (!op_active) begin
      if (now_ns() > quiet_until)
        op_err("DMA_IDLE", $sformatf("beat AXI (%s addr=0x%08h) sem operacao ativa", t.is_write ? "W" : "R", t.addr));
      return;
    end
    if (t.resp !== 2'b00)
      op_err("AXI_RESP", $sformatf("resposta AXI %s com resp=%0b (esperado OKAY)", t.is_write ? "B" : "R", t.resp));

    if (t.is_write === 1'b1) begin
      k = axi_wr_cnt;
      if (k >= 2*n2) begin op_err("AXI_EXTRA", "escrita AXI extra (alem de A e B)"); return; end
      if (t.addr !== ((k < n2) ? COPROC_AXI_IN_A : COPROC_AXI_IN_B))
        op_err("AXI_ADDR", $sformatf("escrita AXI #%0d: addr=0x%08h, esperado 0x%08h", k, t.addr,
                                     (k < n2) ? COPROC_AXI_IN_A : COPROC_AXI_IN_B));
      if (t.wstrb !== 4'hF) op_err("PROTO", $sformatf("wstrb=0x%0h, esperado 0xF", t.wstrb));
      axi_wr_data[k] = int'(t.wdata); axi_wr_valid[k] = 1;
      match_in(k);
      axi_wr_cnt++;
    end else begin
      k = axi_rd_cnt;
      if (k >= n2) begin op_err("AXI_EXTRA", "leitura AXI extra (alem de N^2 palavras de C)"); return; end
      if (t.addr !== COPROC_AXI_OUT_C)
        op_err("AXI_ADDR", $sformatf("leitura AXI #%0d: addr=0x%08h, esperado 0x%08h", k, t.addr, COPROC_AXI_OUT_C));
      // isola o coprocessador: o dado que ele ENTREGA na AXI deve ser o C esperado
      if (compute_done && ref_m.check_c(int'(k), t.rdata) != 0)
        op_err("COPROC_C", $sformatf("coprocessador entregou C[%0d][%0d] errado na AXI: esperado=0x%08h obtido=0x%08h (calculo/skew/drenagem)",
                                     k/n, k%n, ref_m.expected(int'(k)), t.rdata));
      axi_rd_data[k] = t.rdata; axi_rd_valid[k] = 1;
      match_out(k);
      axi_rd_cnt++;
    end
  endfunction

  // transporte RAM->AXI: palavra k lida da RAM deve ser a k-esima escrita AXI
  function void match_in(int unsigned k);
    if (mem_rd_valid[k] && axi_wr_valid[k] && mem_rd_data[k] !== axi_wr_data[k])
      op_err("XPORT", $sformatf("DMA corrompeu a palavra %0d de %s: RAM=0x%08h, AXI=0x%08h",
                                (k < n2) ? k : k - n2, (k < n2) ? "A" : "B", mem_rd_data[k], axi_wr_data[k]));
  endfunction

  // transporte AXI->RAM: palavra k lida da AXI deve ser a k-esima escrita na RAM
  function void match_out(int unsigned k);
    if (mem_wr_valid[k] && axi_rd_valid[k] && mem_wr_data[k] !== axi_rd_data[k])
      op_err("XPORT", $sformatf("DMA corrompeu a palavra %0d de C: AXI=0x%08h, RAM=0x%08h",
                                k, axi_rd_data[k], mem_wr_data[k]));
  endfunction

  // ===========================================================================
  // ap_dma_cfg : programacao do DMA pelo coproc_dma_ctrl
  // ===========================================================================
  function void write_dcfg(dma_cfg_seq_item t);
    if (t.we === 1'b1) begin
      case (t.addr)
        8'h08: dc_mem = t.wdata;
        8'h0C: dc_axi = t.wdata;
        8'h10: dc_len = t.wdata;
        8'h00: begin
          if (t.wdata[3]) begin
            if (dma_rst_pending > 0) dma_rst_pending--;
            else op_err("DMA_RST", "SOFT_RST escrito no DMA sem SOFT_RST correspondente no coprocessador");
            quiet_until = now_ns() + cyc2ns(quiet_cyc);
          end else if (t.wdata[0]) begin
            check_dma_cmd(t);
          end
        end
        8'h04: begin
          if (op_active && t.wdata !== 32'h6)
            op_err("DMA_PROG", $sformatf("limpeza W1C do STATUS do DMA = 0x%0h, esperado 0x6 (DONE|ERR)", t.wdata));
        end
        default: ;
      endcase
      if (!op_active && t.addr != 8'h00 && now_ns() > quiet_until)
        op_err("DMA_IDLE", $sformatf("escrita em dma_cfg[0x%02h] sem operacao ativa", t.addr));
    end else begin
      if (op_active && t.addr == 8'h04) cur.dma_polls++;
    end
  endfunction

  function void check_dma_cmd(dma_cfg_seq_item t);
    bit [31:0] exp_mem, exp_axi;
    bit        exp_dir;
    if (!op_active) begin
      if (now_ns() > quiet_until) op_err("DMA_IDLE", "comando START ao DMA sem operacao ativa");
      return;
    end
    if (dma_phase > 2) begin op_err("DMA_PROG", "mais de 3 comandos ao DMA em uma operacao"); return; end
    exp_mem = (dma_phase == 0) ? sh_a : (dma_phase == 1) ? sh_b : sh_c;
    exp_axi = COPROC_AXI_IN_A + 4*dma_phase;
    exp_dir = (dma_phase == 2);
    if (dc_mem !== exp_mem) op_err("DMA_PROG", $sformatf("cmd %0d: MEM_ADDR=0x%08h, esperado 0x%08h", dma_phase, dc_mem, exp_mem));
    if (dc_axi !== exp_axi) op_err("DMA_PROG", $sformatf("cmd %0d: AXI_ADDR=0x%08h, esperado 0x%08h", dma_phase, dc_axi, exp_axi));
    if (dc_len !== n2)      op_err("DMA_PROG", $sformatf("cmd %0d: XFER_LEN=%0d, esperado %0d", dma_phase, dc_len, n2));
    if (t.wdata[2:0] !== {1'b0, exp_dir, 1'b1})
      op_err("DMA_PROG", $sformatf("cmd %0d: CTRL=0x%0h, esperado 0x%0h (AXI_INC=0, DIR=%0b, START)", dma_phase, t.wdata[2:0], {1'b0, exp_dir, 1'b1}, exp_dir));
    // a fase anterior tem que ter terminado no AXI antes de reprogramar o DMA
    if (dma_phase == 1 && axi_wr_cnt != n2)
      op_err("DMA_ORDER", $sformatf("DMA reprogramado p/ B com apenas %0d/%0d palavras de A enviadas", axi_wr_cnt, n2));
    if (dma_phase == 2 && axi_wr_cnt != 2*n2)
      op_err("DMA_ORDER", $sformatf("DMA reprogramado p/ C com apenas %0d/%0d palavras de A+B enviadas", axi_wr_cnt, 2*n2));
    dma_phase++;
  endfunction

  // ===========================================================================
  // ap_irq
  // ===========================================================================
  function void write_irq(coproc_irq_seq_item t);
    bit ok;
    if (t.event_type == IRQ_ROSE) begin
      irq_level = 1;
      ok = 1;
      if (!irq_en_s) begin
        op_err("IRQ_MASK", "irq_o subiu com IRQ_EN=0"); ok = 0;
      end
      if (!op_active && !done_shadow) begin
        op_err("IRQ_SPUR", "irq_o subiu sem operacao concluida"); ok = 0;
      end else begin
        if (!data_complete) begin
          op_err("IRQ_EARLY", $sformatf("irq_o subiu ANTES da escrita da palavra N^2-1 de C na RAM (escritas=%0d/%0d)", wr_cnt, n2)); ok = 0;
        end else if (!(now_ns() > last_wr_ns)) begin
          op_err("IRQ_EARLY", "irq_o subiu no mesmo instante (ou antes) da ultima escrita de C"); ok = 0;
        end else if (rise_expected && (now_ns() - last_wr_ns) > cyc2ns(irq_window_cyc)) begin
          op_err("IRQ_TIMING", $sformatf("irq_o subiu %0.0f ciclos apos a ultima escrita de C (limite %0d)",
                                         (now_ns() - last_wr_ns) / clk_ns, irq_window_cyc)); ok = 0;
        end
        if (cur != null) cur.irq_rose_ok = ok;
        if (op_active) mark_done("irq");
      end
      rise_expected = 0;
    end else begin
      irq_level = 0;
      if (!expect_fall)
        op_err("IRQ_FALL", "irq_o desceu sem W1C de DONE, SOFT_RST ou IRQ_EN=0");
      else if (cur != null && pending_retire && !done_shadow)
        cur.irq_fell_ok = 1;
      expect_fall = 0;
      retire_op();
    end
  endfunction

  // ===========================================================================
  // prazos e timeout
  // ===========================================================================
  task run_phase(uvm_phase phase);
    forever begin
      #(clk_ns);
      if (rise_expected && now_ns() > rise_deadline) begin
        op_err("IRQ_TIMING", $sformatf("irq_o nao subiu em %0d ciclos apos a ultima escrita de C", irq_window_cyc));
        rise_expected = 0;
      end
      if (expect_fall && now_ns() > fall_deadline) begin
        op_err("IRQ_TIMING", $sformatf("irq_o nao desceu em %0d ciclos apos W1C/SOFT_RST/IRQ_EN=0", fall_window_cyc));
        expect_fall = 0;
      end
      if (op_active && (now_ns() - cur.t_start_ns) > op_timeout_ns) begin
        op_err("TIMEOUT", $sformatf("operacao #%0d nao concluiu em %0.0f ns (fase %s)", cur.op_seq, op_timeout_ns, current_phase().name()));
        ops_fail++; op_active = 0;
      end
    end
  endtask

  // ===========================================================================
  // fim de teste
  // ===========================================================================
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (op_active)
      op_err("PENDING", $sformatf("operacao #%0d iniciada e nunca concluida (fase %s)", cur.op_seq, current_phase().name()));
    if (dma_rst_pending > 0)
      op_err("DMA_RST", $sformatf("%0d SOFT_RST do coprocessador sem o SOFT_RST correspondente no DMA", dma_rst_pending));
    flush_pending_retire();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("SB_SUMMARY", $sformatf(
      "\n==== coproc_dma_scoreboard (ARRAY_SIZE=%0d ROUND_MODE=%0d SHIFT_BITS=%0d) ====\n  operacoes iniciadas : %0d\n  concluidas          : %0d (corretas=%0d, com erro=%0d)\n  abortadas (SOFT_RST): %0d\n  palavras de C comparadas: %0d (divergentes=%0d)\n  erros do scoreboard : %0d\n====",
      n, round_mode, shift_bits, ops_started, ops_done, ops_pass, ops_fail, ops_aborted,
      words_checked, words_bad, n_errors), UVM_LOW)
  endfunction
endclass
