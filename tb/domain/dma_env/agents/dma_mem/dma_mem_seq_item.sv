localparam int unsigned DMA_RAM_WORDS = 16384;

class dma_mem_seq_item extends uvm_sequence_item;
  logic             we;
  logic [31:0]      addr;
  logic [3:0]       be;
  logic [31:0]      wdata;
  rand logic [31:0] rdata;
  rand int unsigned stall_cycles;

  constraint c_stall_dist { stall_cycles dist {0 := 60, 1 := 25, [2:5] := 15}; }

  `uvm_object_utils(dma_mem_seq_item)
  function new(string name = "dma_mem_seq_item"); super.new(name); endfunction

  function string convert2string();
    return $sformatf("%s addr=0x%08h be=0x%0h %s=0x%08h stall=%0d", we ? "WR" : "RD", addr, be,
                     we ? "wdata" : "rdata", we ? wdata : rdata, stall_cycles);
  endfunction

  function void do_copy(uvm_object rhs);
    dma_mem_seq_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel")
    we = r.we; addr = r.addr; be = r.be; wdata = r.wdata; rdata = r.rdata; stall_cycles = r.stall_cycles;
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    dma_mem_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (we === r.we) && (addr === r.addr) && (be === r.be) && (we ? (wdata === r.wdata) : (rdata === r.rdata));
  endfunction
endclass
