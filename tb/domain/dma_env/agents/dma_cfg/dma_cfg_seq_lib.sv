localparam bit [7:0] DMA_REG_CTRL     = 8'h00;
localparam bit [7:0] DMA_REG_STATUS   = 8'h04;
localparam bit [7:0] DMA_REG_MEM_ADDR = 8'h08;
localparam bit [7:0] DMA_REG_AXI_ADDR = 8'h0C;
localparam bit [7:0] DMA_REG_XFER_LEN = 8'h10;
localparam bit [7:0] DMA_REG_XFER_CNT = 8'h14;

class dma_cfg_base_seq extends uvm_sequence #(dma_cfg_seq_item);
  `uvm_object_utils(dma_cfg_base_seq)
  function new(string name = "dma_cfg_base_seq"); super.new(name); endfunction

  task cfg_access(bit we, bit [7:0] addr, bit [31:0] wdata, bit [3:0] be, output bit [31:0] rdata,
                  input bit any_addr = 0);
    dma_cfg_seq_item it = dma_cfg_seq_item::type_id::create("it");
    if (any_addr) it.c_addr_valid.constraint_mode(0);
    start_item(it);
    if (!it.randomize() with { we == local::we; addr == local::addr; wdata == local::wdata; be == local::be; })
      `uvm_fatal("CFG_SEQ", "randomize falhou")
    finish_item(it);
    rdata = it.rdata;
  endtask

  task cfg_write(bit [7:0] addr, bit [31:0] wdata, bit [3:0] be = 4'hF);
    bit [31:0] d;
    cfg_access(1'b1, addr, wdata, be, d);
  endtask

  task cfg_read(bit [7:0] addr, output bit [31:0] rdata, input bit any_addr = 0);
    cfg_access(1'b0, addr, 32'h0, 4'hF, rdata, any_addr);
  endtask
endclass

class dma_cfg_rw_seq extends dma_cfg_base_seq;
  `uvm_object_utils(dma_cfg_rw_seq)
  bit we; bit [7:0] addr; bit [31:0] wdata; bit [3:0] be = 4'hF; bit [31:0] rdata;
  function new(string name = "dma_cfg_rw_seq"); super.new(name); endfunction
  task body(); cfg_access(we, addr, wdata, be, rdata); endtask
endclass

class dma_xfer_seq extends dma_cfg_base_seq;
  `uvm_object_utils(dma_xfer_seq)
  rand bit [31:0]   mem_addr, axi_addr;
  rand int unsigned len;
  rand bit          dir, axi_inc;
  bit               wait_done = 1;
  bit               clear_after = 1;
  int unsigned      max_polls = 0;
  bit [31:0]        status, xfer_cnt;

  constraint c_align { mem_addr[1:0] == 2'b00; }
  function new(string name = "dma_xfer_seq"); super.new(name); endfunction

  task body();
    bit [31:0] st;
    int unsigned polls = 0, limit = (max_polls != 0) ? max_polls : (len * 80 + 2000);
    cfg_write(DMA_REG_MEM_ADDR, mem_addr);
    cfg_write(DMA_REG_AXI_ADDR, axi_addr);
    cfg_write(DMA_REG_XFER_LEN, len);
    cfg_write(DMA_REG_CTRL,     {29'b0, axi_inc, dir, 1'b1});
    if (!wait_done) return;
    do begin
      cfg_read(DMA_REG_STATUS, st);
      polls++;
    end while (!st[1] && polls < limit);
    if (!st[1]) `uvm_error("XFER_TO", $sformatf("timeout aguardando STATUS.DONE apos %0d leituras", polls))
    status = st;
    cfg_read(DMA_REG_XFER_CNT, xfer_cnt);
    if (clear_after) cfg_write(DMA_REG_STATUS, 32'h6, 4'b0001);
  endtask
endclass

class dma_soft_rst_seq extends dma_cfg_base_seq;
  `uvm_object_utils(dma_soft_rst_seq)
  function new(string name = "dma_soft_rst_seq"); super.new(name); endfunction
  task body(); cfg_write(DMA_REG_CTRL, 32'h8, 4'b0001); endtask
endclass

class dma_reg_test_seq extends dma_cfg_base_seq;
  `uvm_object_utils(dma_reg_test_seq)
  function new(string name = "dma_reg_test_seq"); super.new(name); endfunction
  task body();
    bit [31:0] r;
    cfg_read(DMA_REG_CTRL, r);     cfg_read(DMA_REG_STATUS, r);   cfg_read(DMA_REG_MEM_ADDR, r);
    cfg_read(DMA_REG_AXI_ADDR, r); cfg_read(DMA_REG_XFER_LEN, r); cfg_read(DMA_REG_XFER_CNT, r);
    cfg_write(DMA_REG_MEM_ADDR, 32'h1234_5678);                   cfg_read(DMA_REG_MEM_ADDR, r);
    cfg_write(DMA_REG_MEM_ADDR, 32'hAABB_CCDD, 4'b0101);          cfg_read(DMA_REG_MEM_ADDR, r);
    cfg_write(DMA_REG_AXI_ADDR, 32'h2000_0040);                   cfg_read(DMA_REG_AXI_ADDR, r);
    cfg_write(DMA_REG_XFER_LEN, 32'hFFFF_0010);                   cfg_read(DMA_REG_XFER_LEN, r);
    cfg_write(DMA_REG_XFER_CNT, 32'hDEAD_BEEF);                   cfg_read(DMA_REG_XFER_CNT, r);
    cfg_read(8'hFC, r, 1'b1);
  endtask
endclass

class dma_start_busy_seq extends dma_cfg_base_seq;
  `uvm_object_utils(dma_start_busy_seq)
  function new(string name = "dma_start_busy_seq"); super.new(name); endfunction
  task body();
    bit [31:0] r;
    cfg_read(DMA_REG_STATUS, r);
    cfg_write(DMA_REG_MEM_ADDR, 32'hDEAD_BEEF);
    cfg_write(DMA_REG_CTRL, 32'h1, 4'b0001);
    cfg_read(DMA_REG_MEM_ADDR, r);
    cfg_read(DMA_REG_STATUS, r);
  endtask
endclass
