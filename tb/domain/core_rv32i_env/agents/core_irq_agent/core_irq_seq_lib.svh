// -----------------------------------------------------------------------------
// core_irq_seq_lib - sequences para gerar pulsos de IRQ em diferentes janelas.
// -----------------------------------------------------------------------------
class core_irq_pulse_seq extends uvm_sequence #(core_irq_seq_item);
  `uvm_object_utils(core_irq_pulse_seq)

  int unsigned num_pulses = 4;
  int unsigned gap_cycles = 12;

  function new(string name = "core_irq_pulse_seq");
    super.new(name);
  endfunction

  task body();
    core_irq_seq_item req;
    for (int unsigned k = 0; k < num_pulses; k++) begin
      req = core_irq_seq_item::type_id::create($sformatf("irq_req_%0d", k));
      start_item(req);
      if (!req.randomize() with {
        irq_assert == 1'b1;
        delay_before inside {[2 : gap_cycles]};
        hold_cycles  inside {[2 : 6]};
      }) begin
        `uvm_fatal("IRQ_SEQ", "Falha ao randomizar core_irq_seq_item")
      end
      finish_item(req);
    end
  endtask
endclass
