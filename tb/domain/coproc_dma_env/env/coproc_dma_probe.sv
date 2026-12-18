// -----------------------------------------------------------------------------
// coproc_dma_probe - observador leve (TLM) usado pelas sequences para sincronizar com o DUT sem
// acessar sinais: eventos de IRQ e contador de acessos do DMA a RAM (ap_mem).
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_pirq)
`uvm_analysis_imp_decl(_pmem)

class coproc_dma_probe extends uvm_component;
  `uvm_component_utils(coproc_dma_probe)

  uvm_analysis_imp_pirq #(coproc_irq_seq_item, coproc_dma_probe) irq_imp;
  uvm_analysis_imp_pmem #(dma_mem_seq_item,    coproc_dma_probe) mem_imp;

  uvm_event    ev_irq_rose, ev_irq_fell, ev_mem_target;
  int unsigned mem_cnt, mem_target;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ev_irq_rose   = new("ev_irq_rose");
    ev_irq_fell   = new("ev_irq_fell");
    ev_mem_target = new("ev_mem_target");
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    irq_imp = new("irq_imp", this);
    mem_imp = new("mem_imp", this);
  endfunction

  function void write_pirq(coproc_irq_seq_item t);
    if (t.event_type == IRQ_ROSE) ev_irq_rose.trigger();
    else                          ev_irq_fell.trigger();
  endfunction

  function void write_pmem(dma_mem_seq_item t);
    mem_cnt++;
    if (mem_target != 0 && mem_cnt >= mem_target) begin
      mem_target = 0;
      ev_mem_target.trigger();
    end
  endfunction

  function void reset_op();
    mem_cnt = 0; mem_target = 0;
    ev_irq_rose.reset(); ev_irq_fell.reset(); ev_mem_target.reset();
  endfunction

  // espera ate k acessos do DMA a RAM (leituras + escritas) desde reset_op()
  task wait_mem_count(int unsigned k);
    if (mem_cnt >= k) return;
    mem_target = k;
    ev_mem_target.reset();
    ev_mem_target.wait_trigger();
  endtask
endclass
