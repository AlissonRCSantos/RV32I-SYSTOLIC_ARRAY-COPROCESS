class dma_cfg_seq_item extends uvm_sequence_item;
  rand logic        we;
  rand logic [7:0]  addr;
  rand logic [3:0]  be;
  rand logic [31:0] wdata;
  logic [31:0]      rdata;
  logic             ready;

  constraint c_addr_valid { addr inside {8'h00, 8'h04, 8'h08, 8'h0C, 8'h10, 8'h14}; }
  constraint c_word_align { addr[1:0] == 2'b00; }
  constraint c_be_default { soft be == 4'b1111; }

  `uvm_object_utils(dma_cfg_seq_item)

  function new(string name = "dma_cfg_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s addr=0x%02h be=0x%0h wdata=0x%08h rdata=0x%08h ready=%0b",
                     we ? "WR" : "RD", addr, be, wdata, rdata, ready);
  endfunction

  function void do_copy(uvm_object rhs);
    dma_cfg_seq_item r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel")
    we = r.we; addr = r.addr; be = r.be; wdata = r.wdata; rdata = r.rdata; ready = r.ready;
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    dma_cfg_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (we === r.we) && (addr === r.addr) && (be === r.be) &&
           (we ? (wdata === r.wdata) : (rdata === r.rdata));
  endfunction
endclass
