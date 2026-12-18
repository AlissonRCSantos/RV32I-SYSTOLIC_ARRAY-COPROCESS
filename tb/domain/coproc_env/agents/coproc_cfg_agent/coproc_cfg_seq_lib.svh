// -----------------------------------------------------------------------------
// coproc_cfg_access_seq - um acesso MMIO dirigido. Apos start(), rdata tem o dado lido.
// -----------------------------------------------------------------------------
class coproc_cfg_access_seq extends uvm_sequence #(coproc_cfg_seq_item);
  `uvm_object_utils(coproc_cfg_access_seq)

  bit          we;
  bit [7:0]    addr;
  bit [31:0]   wdata;
  bit [3:0]    be   = 4'hF;
  int unsigned idle = 0;
  bit [31:0]   rdata;

  function new(string name = "coproc_cfg_access_seq");
    super.new(name);
  endfunction

  task body();
    coproc_cfg_seq_item it = coproc_cfg_seq_item::type_id::create("it");
    start_item(it);
    it.we = we; it.addr = addr; it.wdata = wdata; it.be = be; it.idle_cycles = idle;
    finish_item(it);
    rdata = it.rdata;
  endtask
endclass
