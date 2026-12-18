// -----------------------------------------------------------------------------
// coproc_cov_collect - plano de cobertura funcional (spec secao 7).
// Recebe eventos consolidados do scoreboard (coproc_cov_item).
//   cg_coproc_cfg   : cp_irq_en, cp_soft_rst (fase), cp_start_while_busy
//   cg_arith_signed : cp_a_sign x cp_b_sign (cx_sign_pairs), cp_corner_vals, cp_round_diff
//   cg_axi_protocol : cp_axi_addr, cp_axi_bp
//   cg_irq_flow     : cp_irq_lifecycle, cp_back_to_back
// Alem dos covergroups (IMC), mantem um contador proprio de bins, impresso no
// report_phase (COPROC_COV): permite ver o fechamento em simuladores sem suporte a
// covergroup (compilar com +define+COPROC_NO_CG).
// -----------------------------------------------------------------------------
class coproc_cov_collect extends uvm_subscriber #(coproc_cov_item);
  `uvm_component_utils(coproc_cov_collect)

  int unsigned hits[string];
  string       required[$];
  int          shift_bits;
  bit          enabled = 1;
  string       sgn_a[3] = '{"NEG", "ZERO", "POS"};
  string       sgn_b[3] = '{"NEG", "ZERO", "POS"};


`ifndef COPROC_NO_CG
  // Cada covergroup recebe o tipo do evento e so conta os coverpoints daquele tipo (iff).
  covergroup cg_coproc_cfg with function sample(coproc_cov_kind_e k, bit irq_en, coproc_env_phase_e ph);
    cp_irq_en : coverpoint irq_en iff (k == COV_OP_START) { bins IRQ_DISABLED = {0}; bins IRQ_ENABLED = {1}; }
    cp_soft_rst : coverpoint ph iff (k == COV_SOFT_RST) {
      bins IDLE = {CP_PH_IDLE}; bins DMA_A = {CP_PH_A}; bins DMA_B = {CP_PH_B};
      bins COMPUTE = {CP_PH_COMPUTE}; bins DMA_C = {CP_PH_C};
    }
    cp_start_while_busy : coverpoint k iff (k == COV_START_BUSY) { bins START_WHILE_BUSY = {COV_START_BUSY}; }
  endgroup

  covergroup cg_arith_signed with function sample(coproc_cov_kind_e k, int a, int b, int v, bit guard);
    cp_a_sign : coverpoint a iff (k == COV_AB_PAIR) { bins NEG = {[$:-1]}; bins ZERO = {0}; bins POS = {[1:$]}; }
    cp_b_sign : coverpoint b iff (k == COV_AB_PAIR) { bins NEG = {[$:-1]}; bins ZERO = {0}; bins POS = {[1:$]}; }
    cx_sign_pairs : cross cp_a_sign, cp_b_sign;
    cp_corner_vals : coverpoint v iff (k == COV_VALUE) {
      bins MAX_POS = {32'sh7FFF_FFFF}; bins MIN_NEG = {32'sh8000_0000};
      bins PLUS_1 = {1}; bins MINUS_1 = {-1}; bins ZERO = {0};
    }
    cp_round_diff : coverpoint guard iff (k == COV_C_ELEM) { bins GUARD_BIT_SET = {1}; }
  endgroup

  covergroup cg_axi_protocol with function sample(axi_kind_e kind, int unsigned gap);
    cp_axi_addr : coverpoint kind { bins IN_A = {AXI_K_IN_A}; bins IN_B = {AXI_K_IN_B};
                                    bins OUT_C = {AXI_K_OUT_C}; bins INVALID = {AXI_K_INVALID}; }
    cp_axi_bp   : coverpoint gap  { bins GAP_0 = {0}; bins GAP_1 = {1}; bins GAP_2_5 = {[2:5]}; }
  endgroup

  covergroup cg_irq_flow with function sample(coproc_cov_kind_e k, irq_stage_e st, int unsigned b2b);
    cp_irq_lifecycle : coverpoint st iff (k == COV_IRQ) {
      bins ROSE_AFTER_DMA_C = {IRQ_STAGE_ROSE_AFTER_C};
      bins HELD_HIGH        = {IRQ_STAGE_HELD_HIGH};
      bins CLEARED_W1C      = {IRQ_STAGE_CLEARED_W1C};
    }
    cp_back_to_back : coverpoint b2b iff (k == COV_B2B) { bins BACK_TO_BACK = {[2:$]}; }
  endgroup
`endif

  function new(string name, uvm_component parent);
    super.new(name, parent);
`ifndef COPROC_NO_CG
    cg_coproc_cfg = new(); cg_arith_signed = new(); cg_axi_protocol = new(); cg_irq_flow = new();
`endif
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", shift_bits)) shift_bits = 0;
    if ($test$plusargs("COV_DISABLE")) enabled = 0;
    required = '{
      "cg_coproc_cfg.cp_irq_en.IRQ_DISABLED", "cg_coproc_cfg.cp_irq_en.IRQ_ENABLED",
      "cg_coproc_cfg.cp_soft_rst.IDLE", "cg_coproc_cfg.cp_soft_rst.DMA_A", "cg_coproc_cfg.cp_soft_rst.DMA_B",
      "cg_coproc_cfg.cp_soft_rst.COMPUTE", "cg_coproc_cfg.cp_soft_rst.DMA_C",
      "cg_coproc_cfg.cp_start_while_busy",
      "cg_arith_signed.cp_a_sign.NEG", "cg_arith_signed.cp_a_sign.ZERO", "cg_arith_signed.cp_a_sign.POS",
      "cg_arith_signed.cp_b_sign.NEG", "cg_arith_signed.cp_b_sign.ZERO", "cg_arith_signed.cp_b_sign.POS",
      "cg_arith_signed.cp_corner_vals.MAX_POS", "cg_arith_signed.cp_corner_vals.MIN_NEG",
      "cg_arith_signed.cp_corner_vals.PLUS_1", "cg_arith_signed.cp_corner_vals.MINUS_1",
      "cg_arith_signed.cp_corner_vals.ZERO",
      "cg_axi_protocol.cp_axi_addr.IN_A", "cg_axi_protocol.cp_axi_addr.IN_B",
      "cg_axi_protocol.cp_axi_addr.OUT_C", "cg_axi_protocol.cp_axi_addr.INVALID",
      "cg_axi_protocol.cp_axi_bp.GAP_0", "cg_axi_protocol.cp_axi_bp.GAP_1", "cg_axi_protocol.cp_axi_bp.GAP_2_5",
      "cg_irq_flow.cp_irq_lifecycle.ROSE_AFTER_DMA_C", "cg_irq_flow.cp_irq_lifecycle.HELD_HIGH",
      "cg_irq_flow.cp_irq_lifecycle.CLEARED_W1C", "cg_irq_flow.cp_back_to_back"
    };
    foreach (sgn_a[i]) foreach (sgn_b[j]) required.push_back($sformatf("cg_arith_signed.cx_sign_pairs.%s_%s", sgn_a[i], sgn_b[j]));
    // cp_round_diff so faz sentido com SHIFT_BITS > 0 (bit de guarda existe)
    if (shift_bits > 0) required.push_back("cg_arith_signed.cp_round_diff.GUARD_BIT_SET");
  endfunction

  static function string sgn(int v);
    return (v < 0) ? "NEG" : (v == 0) ? "ZERO" : "POS";
  endfunction

  function void hit(string b);
    if (hits.exists(b)) hits[b]++; else hits[b] = 1;
  endfunction

  function void write(coproc_cov_item t);
    if (!enabled) return;
    case (t.kind)
      COV_OP_START: begin
        hit(t.irq_en ? "cg_coproc_cfg.cp_irq_en.IRQ_ENABLED" : "cg_coproc_cfg.cp_irq_en.IRQ_DISABLED");
      end
      COV_SOFT_RST: begin
        string nm[coproc_env_phase_e] = '{CP_PH_IDLE:"IDLE", CP_PH_A:"DMA_A", CP_PH_B:"DMA_B", CP_PH_COMPUTE:"COMPUTE", CP_PH_C:"DMA_C"};
        hit({"cg_coproc_cfg.cp_soft_rst.", nm[t.phase]});
      end
      COV_START_BUSY: begin
        hit("cg_coproc_cfg.cp_start_while_busy");
      end
      COV_AB_PAIR: begin
        hit({"cg_arith_signed.cp_a_sign.", sgn(t.a_val)});
        hit({"cg_arith_signed.cp_b_sign.", sgn(t.b_val)});
        hit({"cg_arith_signed.cx_sign_pairs.", sgn(t.a_val), "_", sgn(t.b_val)});
      end
      COV_VALUE: begin
        case (t.val)
          32'sh7FFF_FFFF: hit("cg_arith_signed.cp_corner_vals.MAX_POS");
          32'sh8000_0000: hit("cg_arith_signed.cp_corner_vals.MIN_NEG");
          1:              hit("cg_arith_signed.cp_corner_vals.PLUS_1");
          -1:             hit("cg_arith_signed.cp_corner_vals.MINUS_1");
          0:              hit("cg_arith_signed.cp_corner_vals.ZERO");
          default: ;
        endcase
      end
      COV_C_ELEM: begin
        if (t.guard_bit) hit("cg_arith_signed.cp_round_diff.GUARD_BIT_SET");
      end
      COV_AXI: begin
        case (t.axi_kind)
          AXI_K_IN_A:  hit("cg_axi_protocol.cp_axi_addr.IN_A");
          AXI_K_IN_B:  hit("cg_axi_protocol.cp_axi_addr.IN_B");
          AXI_K_OUT_C: hit("cg_axi_protocol.cp_axi_addr.OUT_C");
          default:     hit("cg_axi_protocol.cp_axi_addr.INVALID");
        endcase
        if (t.gap == 0)      hit("cg_axi_protocol.cp_axi_bp.GAP_0");
        else if (t.gap == 1) hit("cg_axi_protocol.cp_axi_bp.GAP_1");
        else if (t.gap <= 5) hit("cg_axi_protocol.cp_axi_bp.GAP_2_5");
      end
      COV_IRQ: begin
        case (t.stage)
          IRQ_STAGE_ROSE_AFTER_C: hit("cg_irq_flow.cp_irq_lifecycle.ROSE_AFTER_DMA_C");
          IRQ_STAGE_HELD_HIGH:    hit("cg_irq_flow.cp_irq_lifecycle.HELD_HIGH");
          default:                hit("cg_irq_flow.cp_irq_lifecycle.CLEARED_W1C");
        endcase
      end
      COV_B2B: begin
        if (t.b2b_count >= 2) hit("cg_irq_flow.cp_back_to_back");
      end
      default: ;
    endcase
`ifndef COPROC_NO_CG
    cg_coproc_cfg.sample(t.kind, t.irq_en, t.phase);
    cg_arith_signed.sample(t.kind, t.a_val, t.b_val, t.val, t.guard_bit);
    if (t.kind == COV_AXI) cg_axi_protocol.sample(t.axi_kind, t.gap);
    cg_irq_flow.sample(t.kind, t.stage, t.b2b_count);
`endif
  endfunction

  function void report_phase(uvm_phase phase);
    int    got = 0;
    string miss = "";
    super.report_phase(phase);
    if (!enabled) return;
    foreach (required[i]) if (hits.exists(required[i])) got++; else miss = {miss, "\n    ", required[i]};
    `uvm_info("COPROC_COV", $sformatf("bins atingidos: %0d/%0d (%0.1f%%)%s", got, required.size(),
              100.0 * got / required.size(), (miss == "") ? "" : {"\n  faltando:", miss}), UVM_NONE)
`ifndef COPROC_NO_CG
    `uvm_info("COPROC_COV", $sformatf("covergroups: cg_coproc_cfg=%0.1f%% cg_arith_signed=%0.1f%% cg_axi_protocol=%0.1f%% cg_irq_flow=%0.1f%%",
              cg_coproc_cfg.get_coverage(), cg_arith_signed.get_coverage(),
              cg_axi_protocol.get_coverage(), cg_irq_flow.get_coverage()), UVM_NONE)
`endif
  endfunction
endclass
