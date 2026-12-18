// -----------------------------------------------------------------------------
// dma_emu_mem   - memoria comportamental (palavras de 32 bits, endereco em bytes).
// dma_emu_state - registradores do DMA emulado, compartilhados entre o responder
//                 (dma_cfg_*) e o mestre AXI. Mesmo mapa do dma_controller real:
//   0x00 CTRL     [0] START [1] DIR [2] AXI_INC [3] SOFT_RST
//   0x04 STATUS   [0] BUSY  [1] DONE (W1C) [2] ERR (W1C)
//   0x08 MEM_ADDR 0x0C AXI_ADDR 0x10 XFER_LEN 0x14 XFER_CNT (R/O)
// -----------------------------------------------------------------------------
class dma_emu_mem extends uvm_object;
  `uvm_object_utils(dma_emu_mem)
  protected bit [31:0] words [bit [29:0]];

  function new(string name = "dma_emu_mem");
    super.new(name);
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] data);
    words[addr[31:2]] = data;
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    if (words.exists(addr[31:2])) return words[addr[31:2]];
    return 32'h0;
  endfunction

  function void clear();
    words.delete();
  endfunction
endclass

class dma_emu_state extends uvm_object;
  `uvm_object_utils(dma_emu_state)

  bit          dir, axi_inc, busy, done, err;
  bit [31:0]   mem_addr, axi_addr;
  bit [15:0]   xfer_len, xfer_cnt;
  int unsigned starts;            // STARTs aceitos (para a injecao de erro por fase)

  mailbox #(int) start_mb = new();
  event          abort_ev;

  function new(string name = "dma_emu_state");
    super.new(name);
  endfunction

  function bit [31:0] read_reg(bit [7:0] off);
    case (off)
      8'h00:   return {29'd0, axi_inc, dir, 1'b0};
      8'h04:   return {29'd0, err, done, busy};
      8'h08:   return mem_addr;
      8'h0C:   return axi_addr;
      8'h10:   return {16'd0, xfer_len};
      8'h14:   return {16'd0, xfer_cnt};
      default: return 32'h0;
    endcase
  endfunction

  // Efeito de uma escrita aceita. Retorna 1 se disparou uma transferencia.
  function bit write_reg(bit [7:0] off, bit [31:0] wdata, bit [3:0] be);
    case (off)
      8'h00: begin
        if (be[0] && wdata[3]) begin               // SOFT_RST: aborta e limpa START/DONE/ERR
          busy = 0; done = 0; err = 0; xfer_cnt = 0;
          ->abort_ev;
          return 0;
        end
        if (be[0] && wdata[0]) begin
          if (busy) begin err = 1; return 0; end    // START com BUSY: ERR, como no RTL
          dir = wdata[1]; axi_inc = wdata[2];
          busy = 1; done = 0; xfer_cnt = 0;
          void'(start_mb.try_put(starts));
          starts++;
          return 1;
        end
        if (be[0] && !busy) begin dir = wdata[1]; axi_inc = wdata[2]; end
      end
      8'h04: begin
        if (be[0] && wdata[1]) done = 0;
        if (be[0] && wdata[2]) err  = 0;
      end
      8'h08: if (!busy) mem_addr = wdata;
      8'h0C: if (!busy) axi_addr = wdata;
      8'h10: if (!busy) xfer_len = wdata[15:0];
      default: ;
    endcase
    return 0;
  endfunction
endclass
