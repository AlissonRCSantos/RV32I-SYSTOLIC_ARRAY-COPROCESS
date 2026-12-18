// -----------------------------------------------------------------------------
// coproc_dma_coverage - cobertura funcional da integracao Coprocessador + DMA.
// Amostrada a partir de coproc_dma_op_item (publicado pelo scoreboard, que reconstroi a operacao
// dos monitores). Plano: secao 6 da especificacao.
// +COV_DISABLE desliga a amostragem.
// -----------------------------------------------------------------------------
class coproc_dma_coverage extends uvm_subscriber #(coproc_dma_op_item);
  `uvm_component_utils(coproc_dma_coverage)

  coproc_dma_op_item op;
  int unsigned n, n2, round_mode, shift_bits;
  bit          cov_en = 1;

  // ---- variaveis de amostragem
  typedef enum {LY_OTHER, LY_DISJOINT, LY_ADJACENT, LY_INPLACE_A, LY_INPLACE_B} layout_cls_e;
  layout_cls_e layout_cls;
  bit          bnd_low, bnd_high;
  bit          s_stall_a, s_stall_b, s_stall_c;
  bit          s_irq_en, s_aborted;
  bit [2:0]    b2b_trans;               // 0 first, 1 dis->dis, 2 dis->en, 3 en->dis, 4 en->en
  coproc_phase_e s_abort_phase;
  bit          s_round_eff, s_shift_nz, s_guard_diff;
  bit [2:0]    s_flow;                  // 0 nenhum, 1 irq ok, 2 mascarado por polling
  int unsigned s_array_size;
  int signed   p_a, p_b;

  // ------------------------------------------------------------------ cg_e2e_mem_layout
  covergroup cg_e2e_mem_layout;
    option.per_instance = 1;
    cp_addr_layout: coverpoint layout_cls {
      bins disjoint  = {LY_DISJOINT};
      bins adjacent  = {LY_ADJACENT};
      bins inplace_c_eq_a = {LY_INPLACE_A};
      bins inplace_c_eq_b = {LY_INPLACE_B};
    }
    cp_ram_low:  coverpoint bnd_low  { bins starts_at_0x0000     = {1}; }
    cp_ram_high: coverpoint bnd_high { bins ends_at_0xFFFC       = {1}; }
  endgroup

  // ------------------------------------------------------------------ cg_integ_stress
  covergroup cg_integ_stress;
    option.per_instance = 1;
    cp_stall_load_a: coverpoint s_stall_a iff (!s_aborted) { bins stalled = {1}; bins clean = {0}; }
    cp_stall_load_b: coverpoint s_stall_b iff (!s_aborted) { bins stalled = {1}; bins clean = {0}; }
    cp_stall_write_c: coverpoint s_stall_c iff (!s_aborted) { bins stalled = {1}; bins clean = {0}; }
    cp_irq_en: coverpoint s_irq_en iff (!s_aborted) { bins dis = {0}; bins en = {1}; }
    cp_back_to_back: coverpoint b2b_trans iff (!s_aborted) {
      bins first      = {0};
      bins dis_to_dis = {1};
      bins dis_to_en  = {2};
      bins en_to_dis  = {3};
      bins en_to_en   = {4};
    }
    cp_soft_rst_integ: coverpoint s_abort_phase iff (s_aborted) {
      bins in_idle     = {PH_IDLE};
      bins in_dma_a    = {PH_DMA_A};
      bins in_dma_b    = {PH_DMA_B};
      bins in_compute  = {PH_COMPUTE};
      bins in_dma_c    = {PH_DMA_C};
    }
  endgroup

  // ------------------------------------------------------------------ cg_integ_arith (por elemento)
  covergroup cg_integ_arith with function sample(int signed a, int signed b);
    option.per_instance = 1;
    cp_a_sign: coverpoint a { bins neg = {[$:-1]}; bins zero = {0}; bins pos = {[1:$]}; }
    cp_b_sign: coverpoint b { bins neg = {[$:-1]}; bins zero = {0}; bins pos = {[1:$]}; }
    cp_signed_mix: cross cp_a_sign, cp_b_sign;      // +/+, +/-, -/+, -/-, e zeros
    cp_a_corner: coverpoint a {
      bins zero = {0}; bins plus_one = {1}; bins minus_one = {-1};
      bins max_pos = {32'sh7FFFFFFF}; bins min_neg = {32'sh80000000};
    }
    cp_b_corner: coverpoint b {
      bins zero = {0}; bins plus_one = {1}; bins minus_one = {-1};
      bins max_pos = {32'sh7FFFFFFF}; bins min_neg = {32'sh80000000};
    }
  endgroup

  // ------------------------------------------------------------------ arredondamento e configuracao (por operacao)
  covergroup cg_integ_round;
    option.per_instance = 1;
    cp_round_mode: coverpoint s_round_eff iff (!s_aborted) {
      bins round_mode_0_trunc = {0};
      bins round_mode_1_shift_gt0 = {1};
    }
    cp_shift_nz: coverpoint s_shift_nz iff (!s_aborted) { bins shift_zero = {0}; bins shift_gt0 = {1}; }
    cp_round_diff: coverpoint s_guard_diff iff (!s_aborted && s_shift_nz) {
      bins guard_bit_set = {1};     // elemento em que arredondar != truncar
      bins guard_bit_clear = {0};
    }
    cp_array_size: coverpoint s_array_size iff (!s_aborted) { bins n2 = {2}; bins n4 = {4}; bins n8 = {8}; }
  endgroup

  // ------------------------------------------------------------------ cg_irq_e2e
  covergroup cg_irq_e2e;
    option.per_instance = 1;
    cp_irq_post_write: coverpoint s_flow iff (!s_aborted) {
      bins irq_after_last_c_write_and_w1c = {1};   // sobe apos a ultima escrita de C e cai apos W1C
      bins masked_done_by_polling         = {2};   // IRQ_EN=0: DONE so por STATUS, irq_o parado
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_e2e_mem_layout = new();
    cg_integ_stress   = new();
    cg_integ_arith    = new();
    cg_integ_round    = new();
    cg_irq_e2e        = new();
  endfunction

  function void build_phase(uvm_phase phase);
    int v;
    super.build_phase(phase);
    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", v)) `uvm_fatal("CFG", "ARRAY_SIZE nao definido") n = v;
    if (!uvm_config_db#(int)::get(this, "", "ROUND_MODE", v)) `uvm_fatal("CFG", "ROUND_MODE nao definido") round_mode = v;
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", v)) `uvm_fatal("CFG", "SHIFT_BITS nao definido") shift_bits = v;
    n2 = n * n;
    if ($test$plusargs("COV_DISABLE")) cov_en = 0;
  endfunction

  function bit ranges_disjoint(bit [31:0] x, bit [31:0] y, int unsigned sz);
    return (x + sz <= y) || (y + sz <= x);
  endfunction

  // existe elemento cujo arredondamento difere do truncamento (bit de guarda do acumulador = 1)?
  function bit guard_differs(coproc_dma_op_item o);
    bit signed [127:0] acc;
    if (shift_bits == 0) return 0;
    for (int i = 0; i < n; i++)
      for (int j = 0; j < n; j++) begin
        acc = 0;
        for (int k = 0; k < n; k++) acc = acc + $signed(o.a_obs[i*n+k]) * $signed(o.b_obs[k*n+j]);
        if (acc[shift_bits-1]) return 1;
      end
    return 0;
  endfunction

  function void write(coproc_dma_op_item t);
    int unsigned sz;
    if (!cov_en) return;
    op = t;
    sz = 4 * n2;
    s_aborted     = t.aborted;
    s_abort_phase = t.abort_phase;
    s_irq_en      = t.irq_en;
    s_array_size  = n;

    if (!t.aborted) begin
      // layout
      if      (t.addr_c == t.addr_a)  layout_cls = LY_INPLACE_A;
      else if (t.addr_c == t.addr_b)  layout_cls = LY_INPLACE_B;
      else if (t.addr_b == t.addr_a + sz || t.addr_a == t.addr_b + sz) layout_cls = LY_ADJACENT;
      else if (ranges_disjoint(t.addr_a, t.addr_b, sz) && ranges_disjoint(t.addr_a, t.addr_c, sz) &&
               ranges_disjoint(t.addr_b, t.addr_c, sz)) layout_cls = LY_DISJOINT;
      else                            layout_cls = LY_OTHER;
      bnd_low  = (t.addr_a == 0) || (t.addr_b == 0) || (t.addr_c == 0);
      bnd_high = (t.addr_a + sz - 4 == 32'hFFFC) || (t.addr_b + sz - 4 == 32'hFFFC) || (t.addr_c + sz - 4 == 32'hFFFC);

      s_stall_a = t.stall_a; s_stall_b = t.stall_b; s_stall_c = t.stall_c;

      if (!t.has_prev)                      b2b_trans = 0;
      else if (!t.prev_irq_en && !t.irq_en) b2b_trans = 1;
      else if (!t.prev_irq_en &&  t.irq_en) b2b_trans = 2;
      else if ( t.prev_irq_en && !t.irq_en) b2b_trans = 3;
      else                                  b2b_trans = 4;

      s_round_eff  = (round_mode != 0) && (shift_bits > 0);
      s_shift_nz   = (shift_bits > 0);
      s_guard_diff = guard_differs(t);

      if (t.irq_en && t.irq_rose_ok && t.irq_fell_ok) s_flow = 1;
      else if (!t.irq_en && t.done_by_poll)           s_flow = 2;
      else                                            s_flow = 0;

      foreach (t.a_obs[i]) begin
        p_a = t.a_obs[i]; p_b = t.b_obs[i];
        cg_integ_arith.sample(p_a, p_b);
      end
      cg_e2e_mem_layout.sample();
      cg_integ_round.sample();
      cg_irq_e2e.sample();
    end
    cg_integ_stress.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("COV", $sformatf(
      "\n==== cobertura funcional coproc_dma_env ====\n  cg_e2e_mem_layout: %5.1f%%\n  cg_integ_stress  : %5.1f%%\n  cg_integ_arith   : %5.1f%%\n  cg_integ_round   : %5.1f%%\n  cg_irq_e2e       : %5.1f%%\n====",
      cg_e2e_mem_layout.get_inst_coverage(), cg_integ_stress.get_inst_coverage(),
      cg_integ_arith.get_inst_coverage(), cg_integ_round.get_inst_coverage(),
      cg_irq_e2e.get_inst_coverage()), UVM_LOW)
  endfunction
endclass
