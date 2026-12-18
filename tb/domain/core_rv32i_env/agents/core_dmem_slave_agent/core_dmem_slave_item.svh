// -----------------------------------------------------------------------------
// core_dmem_slave_item - transacao observada na interface dmem_* do core_rv32i.
// -----------------------------------------------------------------------------
class core_dmem_slave_item extends uvm_sequence_item;
  `uvm_object_utils(core_dmem_slave_item)

  bit          we;
  bit [3:0]    be;
  bit [31:0]   addr;
  bit [31:0]   wdata;
  bit [31:0]   rdata;
  int unsigned stall_cycles;

  function new(string name = "core_dmem_slave_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s addr=0x%08h be=%04b wdata=0x%08h rdata=0x%08h stall=%0d",
                     we ? "ST" : "LD", addr, be, wdata, rdata, stall_cycles);
  endfunction
endclass
