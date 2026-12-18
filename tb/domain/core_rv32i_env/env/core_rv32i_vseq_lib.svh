// -----------------------------------------------------------------------------
// core_rv32i_vseq_lib - virtual sequencer e virtual sequences (IMEM + IRQ + DMEM).
// -----------------------------------------------------------------------------
class core_rv32i_vsqr extends uvm_sequencer;
  `uvm_component_utils(core_rv32i_vsqr)

  uvm_sequencer #(core_imem_seq_item) imem_sqr;
  uvm_sequencer #(core_irq_seq_item)  irq_sqr;
  core_dmem_slave_cfg                 dmem_cfg;

  function new(string name = "core_rv32i_vsqr", uvm_component parent = null);
    super.new(name, parent);
  endfunction
endclass

// Executa programa de IRQ com injecoes assincronas em janelas mascaradas e habilitadas
class core_rv32i_irq_vseq extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_utils(core_rv32i_irq_vseq)
  `uvm_declare_p_sequencer(core_rv32i_vsqr)

  function new(string name = "core_rv32i_irq_vseq");
    super.new(name);
  endfunction

  task body();
    core_imem_irq_prog_seq prog = core_imem_irq_prog_seq::type_id::create("prog");
    core_irq_pulse_seq     irqs = core_irq_pulse_seq    ::type_id::create("irqs");
    irqs.num_pulses = 6;
    irqs.gap_cycles = 14;
    fork
      prog.start(p_sequencer.imem_sqr);
      irqs.start(p_sequencer.irq_sqr);
    join
  endtask
endclass

// Regressao aleatoria combinando instrucoes aleatorias + stalls DMEM + pulsos IRQ
class core_rv32i_random_vseq extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_utils(core_rv32i_random_vseq)
  `uvm_declare_p_sequencer(core_rv32i_vsqr)

  int unsigned num_instrs = 120;

  function new(string name = "core_rv32i_random_vseq");
    super.new(name);
  endfunction

  task body();
    core_imem_random_seq imem_seq = core_imem_random_seq::type_id::create("imem_seq");
    core_irq_pulse_seq   irqs     = core_irq_pulse_seq  ::type_id::create("irqs");
    imem_seq.num_instrs = num_instrs;
    irqs.num_pulses     = 5;
    irqs.gap_cycles     = 20;
    fork
      imem_seq.start(p_sequencer.imem_sqr);
      irqs.start(p_sequencer.irq_sqr);
    join
  endtask
endclass
