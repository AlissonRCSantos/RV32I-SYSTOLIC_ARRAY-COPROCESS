// -----------------------------------------------------------------------------
// Sequences do dma_cfg_agent:
//   dma_cfg_rw_seq        : leitura/escrita de um registrador do DMA
//   dma_cfg_start_seq     : programa MEM_ADDR, AXI_ADDR, XFER_LEN e dispara CTRL.START
//   dma_cfg_poll_done_seq : faz polling de STATUS.DONE (com timeout) e limpa W1C
// -----------------------------------------------------------------------------
class dma_cfg_rw_seq extends uvm_sequence #(dma_cfg_seq_item);
  `uvm_object_utils(dma_cfg_rw_seq)

  bit        we;
  bit [7:0]  addr;
  bit [3:0]  be    = 4'hF;
  bit [31:0] wdata = 32'h0;
  bit [31:0] rdata;

  function new(string name = "dma_cfg_rw_seq");
    super.new(name);
  endfunction

  task body();
    dma_cfg_seq_item it = dma_cfg_seq_item::type_id::create("it");
    start_item(it);
    if (!it.randomize() with {
      this.we    == local::we;
      this.addr  == local::addr;
      this.be    == local::be;
      this.wdata == local::wdata;
    }) `uvm_fatal("DMA_CFG_SEQ", "randomize falhou em dma_cfg_rw_seq")
    finish_item(it);
    rdata = it.rdata;
  endtask
endclass

class dma_cfg_start_seq extends uvm_sequence #(dma_cfg_seq_item);
  `uvm_object_utils(dma_cfg_start_seq)

  bit        dir      = 1'b0;   // 0 = RAM->AXI, 1 = AXI->RAM
  bit        axi_inc  = 1'b1;
  bit [31:0] mem_addr = 32'h0;
  bit [31:0] axi_addr = 32'h0;
  bit [15:0] xfer_len = 16'd4;

  function new(string name = "dma_cfg_start_seq");
    super.new(name);
  endfunction

  task wr_reg(bit [7:0] a, bit [31:0] d);
    dma_cfg_seq_item it = dma_cfg_seq_item::type_id::create("it");
    start_item(it);
    if (!it.randomize() with { we == 1'b1; addr == local::a; be == 4'hF; wdata == local::d; })
      `uvm_fatal("DMA_CFG_SEQ", "randomize falhou em wr_reg")
    finish_item(it);
  endtask

  task body();
    wr_reg(8'h08, mem_addr);
    wr_reg(8'h0C, axi_addr);
    wr_reg(8'h10, {16'h0, xfer_len});
    wr_reg(8'h00, {29'd0, axi_inc, dir, 1'b1});   // CTRL: AXI_INC | DIR | START
  endtask
endclass

class dma_cfg_poll_done_seq extends uvm_sequence #(dma_cfg_seq_item);
  `uvm_object_utils(dma_cfg_poll_done_seq)

  int unsigned max_polls = 2000;
  bit          clear_w1c = 1'b1;
  bit [31:0]   status_obs;

  function new(string name = "dma_cfg_poll_done_seq");
    super.new(name);
  endfunction

  task rw_reg(bit w, bit [7:0] a, bit [31:0] d, output bit [31:0] r);
    dma_cfg_seq_item it = dma_cfg_seq_item::type_id::create("it");
    start_item(it);
    if (!it.randomize() with { we == local::w; addr == local::a; be == 4'hF; wdata == local::d; })
      `uvm_fatal("DMA_CFG_SEQ", "randomize falhou em rw_reg")
    finish_item(it);
    r = it.rdata;
  endtask

  task body();
    int unsigned n = 0;
    bit [31:0]   st = 0;
    while (!st[1] && n < max_polls) begin
      rw_reg(1'b0, 8'h04, 32'h0, st);
      n++;
    end
    status_obs = st;
    if (!st[1])
      `uvm_error("DMA_TIMEOUT", $sformatf("DMA STATUS.DONE nao subiu apos %0d polls (STATUS=0x%08h)", n, st))
    if (clear_w1c) begin
      bit [31:0] dummy;
      rw_reg(1'b1, 8'h04, 32'h6, dummy);   // limpa DONE (bit1) e ERR (bit2)
    end
  endtask
endclass
