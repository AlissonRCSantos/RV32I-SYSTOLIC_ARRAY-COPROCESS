// -----------------------------------------------------------------------------
// mfe_cov_item - evento observado consolidado publicado pelo scoreboard (ap_cov)
// para o subscriber mfe_coverage. Sempre derivado das transacoes dos monitores.
// -----------------------------------------------------------------------------
class mfe_cov_item extends uvm_sequence_item;
  `uvm_object_utils(mfe_cov_item)

  mfe_cov_kind_e    kind;

  // Campos para cg_decoder
  mfe_dec_region_e  dec_region;
  bit               core_we;
  mfe_be_kind_e     core_be_kind;

  // Campos para cg_arbiter
  mfe_conc_e        concurrency;
  int unsigned      arb_stall_cycles;   // ciclos de stall do ARBITRO (0 = paralelo, >=1 = conflito)

  // Campos para cg_mfe_dma
  mfe_dma_conc_e    dma_conc;

  function new(string name = "mfe_cov_item");
    super.new(name);
  endfunction

  function string convert2string();
    case (kind)
      COV_EVT_DECODER:  return $sformatf("COV_DEC reg=%s we=%0b be=%s", dec_region.name(), core_we, core_be_kind.name());
      COV_EVT_ARBITER:  return $sformatf("COV_ARB conc=%s arb_stall=%0d be=%s", concurrency.name(), arb_stall_cycles, core_be_kind.name());
      COV_EVT_DMA_CONC: return $sformatf("COV_DMA %s", dma_conc.name());
      default:          return "COV_UNKNOWN";
    endcase
  endfunction
endclass
