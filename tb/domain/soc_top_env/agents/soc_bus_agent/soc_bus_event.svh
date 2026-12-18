// -----------------------------------------------------------------------------
// soc_bus_event - resumo de observacao passiva do barramento por operacao.
// Verifica autonomia do DMA (CPU nao grava na regiao de C apos START), ausencia
// de erros de endereco e mede ciclos entre START e conclusao.
// -----------------------------------------------------------------------------
class soc_bus_event extends uvm_sequence_item;
  `uvm_object_utils(soc_bus_event)

  bit [31:0]       addr_c;
  int unsigned     cpu_writes_to_c;
  int unsigned     dma_writes_to_c;
  int unsigned     core_mmio_wr;
  int unsigned     core_ram_wr;
  int unsigned     addr_err_count;
  int unsigned     ww_stalls;
  int unsigned     irq_edges;
  int unsigned     coproc_cycles;
  bit              dma_autonomy_ok;

  function new(string name = "soc_bus_event");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf(
      "addr_C=0x%04h dma_autonomy=%0b cpu_wr_C=%0d dma_wr_C=%0d mmio_wr=%0d ww_stall=%0d err=%0d irq=%0d cyc=%0d",
      addr_c, dma_autonomy_ok, cpu_writes_to_c, dma_writes_to_c,
      core_mmio_wr, ww_stalls, addr_err_count, irq_edges, coproc_cycles
    );
  endfunction
endclass
