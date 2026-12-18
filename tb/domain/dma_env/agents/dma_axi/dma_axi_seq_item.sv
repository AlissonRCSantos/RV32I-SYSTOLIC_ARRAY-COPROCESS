class dma_axi_seq_item extends uvm_sequence_item;
  logic             is_write;
  logic [31:0]      addr;
  logic [31:0]      wdata;
  logic [3:0]       wstrb;
  rand logic [31:0] rdata;
  rand logic [1:0]  resp;
  rand int unsigned aw_delay, w_delay, b_delay, ar_delay, r_delay;

  constraint c_resp_ok_bias { resp dist {2'b00 := 95, 2'b10 := 5}; }
  constraint c_delays { aw_delay inside {[0:4]}; w_delay inside {[0:4]}; b_delay inside {[0:4]};
                        ar_delay inside {[0:4]}; r_delay inside {[0:4]}; }

  `uvm_object_utils(dma_axi_seq_item)
  function new(string name = "dma_axi_seq_item"); super.new(name); endfunction

  function string convert2string();
    return $sformatf("%s addr=0x%08h %s=0x%08h wstrb=0x%0h resp=%0b delays(aw/w/b/ar/r)=%0d/%0d/%0d/%0d/%0d",
                     is_write ? "WR" : "RD", addr, is_write ? "wdata" : "rdata", is_write ? wdata : rdata,
                     wstrb, resp, aw_delay, w_delay, b_delay, ar_delay, r_delay);
  endfunction

  function void do_copy(uvm_object rhs);
    dma_axi_seq_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel")
    is_write = r.is_write; addr = r.addr; wdata = r.wdata; wstrb = r.wstrb; rdata = r.rdata; resp = r.resp;
    aw_delay = r.aw_delay; w_delay = r.w_delay; b_delay = r.b_delay; ar_delay = r.ar_delay; r_delay = r.r_delay;
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    dma_axi_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (is_write === r.is_write) && (addr === r.addr) && (resp === r.resp) &&
           (is_write ? ((wdata === r.wdata) && (wstrb === r.wstrb)) : (rdata === r.rdata));
  endfunction
endclass
