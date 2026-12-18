// -----------------------------------------------------------------------------
// dma_cfg_seq_item - acesso de leitura/escrita nos registradores do dma_controller.
//   0x00 CTRL (bit0 START, bit1 DIR, bit2 AXI_INC, bit3 SOFT_RST)
//   0x04 STATUS (bit0 BUSY, bit1 DONE W1C, bit2 ERR W1C)
//   0x08 MEM_ADDR | 0x0C AXI_ADDR | 0x10 XFER_LEN | 0x14 XFER_CNT
// -----------------------------------------------------------------------------
class dma_cfg_seq_item extends uvm_sequence_item;
  `uvm_object_utils(dma_cfg_seq_item)

  rand logic        we;
  rand logic [7:0]  addr;
  rand logic [3:0]  be;
  rand logic [31:0] wdata;
  logic [31:0]      rdata;
  logic             ready;
  longint unsigned  cycle_id;

  constraint c_def_be { soft be == 4'hF; }

  function new(string name = "dma_cfg_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("DMA_CFG %s reg=0x%02h be=%04b wdata=0x%08h rdata=0x%08h cyc=%0d",
                     we ? "WR" : "RD", addr, be, wdata, rdata, cycle_id);
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    dma_cfg_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (we === r.we) && (addr === r.addr) && (be === r.be) &&
           (we ? (wdata === r.wdata) : (rdata === r.rdata));
  endfunction
endclass
