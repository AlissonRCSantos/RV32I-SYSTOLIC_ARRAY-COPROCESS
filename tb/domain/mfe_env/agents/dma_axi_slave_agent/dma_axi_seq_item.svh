// -----------------------------------------------------------------------------
// dma_axi_seq_item - 1 transacao AXI4-Lite concluida (escrita no B ou leitura no R).
// Campos compativeis com CONTRACT.md (is_write, addr, wdata, wstrb, rdata, resp)
// mais cycle_id para alinhamento no scoreboard e sincronizacao na vseq de conflito.
// -----------------------------------------------------------------------------
class dma_axi_seq_item extends uvm_sequence_item;
  `uvm_object_utils(dma_axi_seq_item)

  logic             is_write;
  logic [31:0]      addr;
  logic [31:0]      wdata;
  logic [3:0]       wstrb;
  logic [31:0]      rdata;
  logic [1:0]       resp;        // bresp em escrita, rresp em leitura
  longint unsigned  cycle_id;

  function new(string name = "dma_axi_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("AXI %s addr=0x%08h wdata=0x%08h wstrb=%04b rdata=0x%08h resp=%02b cyc=%0d",
                     is_write ? "WR" : "RD", addr, wdata, wstrb, rdata, resp, cycle_id);
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    dma_axi_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (is_write === r.is_write) && (addr === r.addr) && (resp === r.resp) &&
           (is_write ? (wdata === r.wdata && wstrb === r.wstrb) : (rdata === r.rdata));
  endfunction
endclass
