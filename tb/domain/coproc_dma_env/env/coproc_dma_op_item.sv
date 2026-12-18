// -----------------------------------------------------------------------------
// coproc_dma_op_item - transacao de ALTO NIVEL: uma operacao matricial completa (ou abortada
// por SOFT_RST) reconstruida pelo scoreboard a partir dos monitores. Nao e estimulo: e a
// observacao consolidada que alimenta a cobertura (coproc_dma_coverage).
// -----------------------------------------------------------------------------
class coproc_dma_op_item extends uvm_sequence_item;
  `uvm_object_utils(coproc_dma_op_item)

  int unsigned     n;
  bit [31:0]       addr_a, addr_b, addr_c;
  bit              irq_en;
  int              a_obs[];          // palavras de A lidas pelo DMA na RAM
  int              b_obs[];          // palavras de B lidas pelo DMA na RAM
  bit [31:0]       c_obs[];          // palavras de C escritas pelo DMA na RAM
  bit [31:0]       c_exp[];          // C esperado (golden model)

  bit              aborted;          // SOFT_RST antes do DONE (ou SOFT_RST em IDLE)
  coproc_phase_e   abort_phase;

  bit              irq_rose_ok;      // irq_o subiu apos a ultima escrita de C
  bit              irq_fell_ok;      // irq_o caiu apos W1C
  bit              done_by_poll;     // DONE observado por polling de STATUS

  int unsigned     op_seq;           // indice da operacao na simulacao (sem reset global)
  bit              has_prev;
  bit              prev_irq_en;

  bit              stall_a, stall_b, stall_c;   // houve mem_ready=0 durante a fase
  int unsigned     stall_max_a, stall_max_b, stall_max_c;

  int unsigned     dma_polls;        // leituras de STATUS do DMA feitas pelo coproc_dma_ctrl
  real             t_start_ns, t_done_ns, latency_cycles;
  int unsigned     errors;           // UVM_ERRORs atribuidos a esta operacao

  function new(string name = "coproc_dma_op_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("op#%0d n=%0d A=0x%08h B=0x%08h C=0x%08h irq_en=%0b aborted=%0b(%s) lat=%0.0f cyc err=%0d",
                     op_seq, n, addr_a, addr_b, addr_c, irq_en, aborted, abort_phase.name(),
                     latency_cycles, errors);
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    coproc_dma_op_item r;
    if (!$cast(r, rhs)) return 0;
    if (r.c_obs.size() != c_obs.size()) return 0;
    foreach (c_obs[i]) if (c_obs[i] !== r.c_obs[i]) return 0;
    return (n == r.n) && (addr_a == r.addr_a) && (addr_b == r.addr_b) && (addr_c == r.addr_c);
  endfunction
endclass
