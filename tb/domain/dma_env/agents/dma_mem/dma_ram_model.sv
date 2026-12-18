class dma_ram_model extends uvm_object;
  bit [31:0] mem [DMA_RAM_WORDS];
  `uvm_object_utils(dma_ram_model)
  function new(string name = "dma_ram_model"); super.new(name); endfunction

  function void clear(bit [31:0] fill = 32'h0);
    for (int i = 0; i < DMA_RAM_WORDS; i++) mem[i] = fill;
  endfunction

  function bit [31:0] read(bit [31:0] addr);
    return mem[addr[15:2]];
  endfunction

  function void write(bit [31:0] addr, bit [31:0] data, bit [3:0] be = 4'hF);
    for (int lane = 0; lane < 4; lane++)
      if (be[lane]) mem[addr[15:2]][lane*8 +: 8] = data[lane*8 +: 8];
  endfunction
endclass
