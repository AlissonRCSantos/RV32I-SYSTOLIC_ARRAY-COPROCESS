// -----------------------------------------------------------------------------
// core_irq_seq_item - evento de interrupcao externa irq_i.
// -----------------------------------------------------------------------------
class core_irq_seq_item extends uvm_sequence_item;
  `uvm_object_utils(core_irq_seq_item)

  rand bit          irq_assert;
  rand int unsigned delay_before;
  rand int unsigned hold_cycles;
  time              timestamp;

  constraint c_timing {
    delay_before inside {[0 : 12]};
    hold_cycles  inside {[1 : 8]};
  }

  function new(string name = "core_irq_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("irq_assert=%0b delay=%0d hold=%0d t=%0t",
                     irq_assert, delay_before, hold_cycles, timestamp);
  endfunction
endclass
