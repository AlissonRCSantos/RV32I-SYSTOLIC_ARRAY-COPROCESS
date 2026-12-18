// -----------------------------------------------------------------------------
// ram_dp_seq_item - acesso efetivo capturado na Porta A (Core) ou Porta B (DMA).
//   we       : 1 = escrita efetiva (|ram_we), 0 = leitura (ram_we == 4'b0000)
//   addr     : endereco local em bytes dentro dos 64 KB ({word_addr, 2'b00})
//   be       : mascara de byte-enable aplicada na RAM
//   wdata    : palavra escrita (valida quando we == 1)
//   rdata    : palavra lida (READ-FIRST, capturada 1 ciclo apos en == 1)
//   cycle_id : ciclo exato em que en == 1 foi amostrado na borda de clock
// -----------------------------------------------------------------------------
class ram_dp_seq_item extends uvm_sequence_item;
  `uvm_object_utils(ram_dp_seq_item)

  ram_port_e        port_id;
  bit               we;
  bit [15:0]        addr;
  bit [3:0]         be;
  bit [31:0]        wdata;
  bit [31:0]        rdata;
  longint unsigned  cycle_id;

  function new(string name = "ram_dp_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s %s addr=0x%04h(w=0x%04h) be=%04b wdata=0x%08h rdata=0x%08h cyc=%0d",
                     port_id.name(), we ? "WR" : "RD", addr, addr[15:2], be, wdata, rdata, cycle_id);
  endfunction

  function void do_copy(uvm_object rhs);
    ram_dp_seq_item r;
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel")
    super.do_copy(rhs);
    port_id = r.port_id; we = r.we; addr = r.addr; be = r.be;
    wdata = r.wdata; rdata = r.rdata; cycle_id = r.cycle_id;
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    ram_dp_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (port_id == r.port_id) && (we == r.we) && (addr == r.addr) &&
           (be == r.be) && (we ? (wdata == r.wdata) : (rdata == r.rdata));
  endfunction
endclass
