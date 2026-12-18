// -----------------------------------------------------------------------------
// mfe_coverage - modelo de cobertura funcional do mfe_env (Spec secao 7).
// Ligado via TLM (uvm_subscriber) ao analysis port ap_cov do mfe_scoreboard
// (sempre amostrado a partir dos monitores, nunca do driver).
// Pode ser desabilitado via +COV_DISABLE.
// -----------------------------------------------------------------------------
class mfe_coverage extends uvm_subscriber #(mfe_cov_item);
  `uvm_component_utils(mfe_coverage)

  bit              cov_en = 1'b1;

  // Variaveis de amostragem
  mfe_dec_region_e s_dec_region;
  bit              s_core_we;
  mfe_be_kind_e    s_be_kind;
  mfe_conc_e       s_conc;
  int unsigned     s_arb_stall;
  mfe_dma_conc_e   s_dma_conc;

  // 1. Cobertura do memory_decoder
  covergroup cg_decoder;
    option.per_instance = 1;
    cp_region: coverpoint s_dec_region {
      bins ram_low     = {MFE_REG_RAM_LOW};
      bins ram_mid     = {MFE_REG_RAM_MID};
      bins ram_high    = {MFE_REG_RAM_HIGH};
      bins coproc_mmio = {MFE_REG_COPROC_MMIO};
      bins out_of_map  = {MFE_REG_OUT_OF_MAP};
    }
    cp_we: coverpoint s_core_we {
      bins rd = {1'b0};
      bins wr = {1'b1};
    }
    cp_be: coverpoint s_be_kind {
      bins sw    = {BE_SW};
      bins sh_lo = {BE_SH_LO};
      bins sh_hi = {BE_SH_HI};
      bins sb0   = {BE_SB0};
      bins sb1   = {BE_SB1};
      bins sb2   = {BE_SB2};
      bins sb3   = {BE_SB3};
    }
    cx_region_we: cross cp_region, cp_we;
    cx_we_be:     cross cp_we, cp_be;
  endgroup

  // 2. Cobertura do bus_arbiter (concorrencia, stall e byte-enable sob conflito)
  covergroup cg_arbiter;
    option.per_instance = 1;
    cp_concurrency: coverpoint s_conc {
      bins no_conflict_diff_addr = {CONC_NO_CONFLICT_DIFF_ADDR};
      bins read_read_same_addr   = {CONC_READ_READ_SAME_ADDR};
      bins core_rd_dma_wr_same   = {CONC_CORE_RD_DMA_WR_SAME_ADDR};
      bins core_wr_dma_rd_same   = {CONC_CORE_WR_DMA_RD_SAME_ADDR};
      bins write_write_same_addr = {CONC_WRITE_WRITE_SAME_ADDR};
    }
    cp_core_stall: coverpoint s_arb_stall {
      bins parallel       = {0};
      bins conflict_stall = {[1:$]};
    }
    cp_conflict_be: coverpoint s_be_kind iff (s_conc == CONC_WRITE_WRITE_SAME_ADDR) {
      bins sw = {BE_SW};
      bins sh = {BE_SH_LO, BE_SH_HI};
      bins sb = {BE_SB0, BE_SB1, BE_SB2, BE_SB3};
    }
    cx_conc_stall: cross cp_concurrency, cp_core_stall {
      // Conflito Write-Write SEMPRE gera stall; demais cenarios NUNCA geram stall de arbitro
      ignore_bins ww_no_stall = binsof(cp_concurrency.write_write_same_addr) && binsof(cp_core_stall.parallel);
      ignore_bins ok_stalled  = !binsof(cp_concurrency.write_write_same_addr) && binsof(cp_core_stall.conflict_stall);
    }
  endgroup

  // 3. Cobertura de concorrencia DMA (DIR=0/1) x acessos do Core (RAM/MMIO)
  covergroup cg_mfe_dma;
    option.per_instance = 1;
    cp_dma_dir_conc: coverpoint s_dma_conc {
      bins dir0_core_ram  = {DMA_DIR0_CORE_RAM};
      bins dir0_core_mmio = {DMA_DIR0_CORE_MMIO};
      bins dir1_core_ram  = {DMA_DIR1_CORE_RAM};
      bins dir1_core_mmio = {DMA_DIR1_CORE_MMIO};
    }
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg_decoder = new();
    cg_arbiter = new();
    cg_mfe_dma = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if ($test$plusargs("COV_DISABLE")) cov_en = 1'b0;
  endfunction

  function void write(mfe_cov_item t);
    if (!cov_en) return;
    case (t.kind)
      COV_EVT_DECODER: begin
        s_dec_region = t.dec_region;
        s_core_we    = t.core_we;
        s_be_kind    = t.core_be_kind;
        cg_decoder.sample();
      end
      COV_EVT_ARBITER: begin
        s_conc      = t.concurrency;
        s_arb_stall = t.arb_stall_cycles;
        s_be_kind   = t.core_be_kind;
        cg_arbiter.sample();
      end
      COV_EVT_DMA_CONC: begin
        s_dma_conc = t.dma_conc;
        cg_mfe_dma.sample();
      end
      default: ;
    endcase
  endfunction

  function void report_phase(uvm_phase phase);
    real c_dec, c_arb, c_dma;
    super.report_phase(phase);
    if (!cov_en) return;
    c_dec = cg_decoder.get_inst_coverage();
    c_arb = cg_arbiter.get_inst_coverage();
    c_dma = cg_mfe_dma.get_inst_coverage();
    `uvm_info("MFE_COV", $sformatf(
      "Cobertura funcional: cg_decoder=%0.1f%% | cg_arbiter=%0.1f%% | cg_mfe_dma=%0.1f%% | media=%0.1f%%",
      c_dec, c_arb, c_dma, (c_dec + c_arb + c_dma) / 3.0), UVM_LOW)
  endfunction
endclass
