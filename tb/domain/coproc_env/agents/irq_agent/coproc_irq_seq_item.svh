// -----------------------------------------------------------------------------
// coproc_irq_seq_item - transicao de irq_o observada pelo irq_monitor.
// -----------------------------------------------------------------------------
typedef enum {IRQ_ROSE, IRQ_FELL} irq_ev_e;

class coproc_irq_seq_item extends uvm_sequence_item;
  `uvm_object_utils(coproc_irq_seq_item)

  logic            irq_level;    // nivel atual de irq_o
  irq_ev_e         event_type;   // IRQ_ROSE ou IRQ_FELL
  time             timestamp;    // tempo de simulacao da transicao
  longint unsigned cyc;          // ciclo em que o novo nivel foi amostrado

  function new(string name = "coproc_irq_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s nivel=%0b t=%0t cyc=%0d", event_type.name(), irq_level, timestamp, cyc);
  endfunction
endclass
