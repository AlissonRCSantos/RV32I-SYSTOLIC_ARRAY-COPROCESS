// -----------------------------------------------------------------------------
// Itens do dma_emu_agent. Mesmos campos de dma_cfg_seq_item e dma_axi_seq_item da
// especificacao do dma_env (secao 4.2 da spec do coproc_env). Ficam no pacote
// dma_emu_agent_pkg para nao colidir com o dma_env_pkg quando os dois ambientes
// forem compilados juntos.
// -----------------------------------------------------------------------------
class dma_cfg_seq_item extends uvm_sequence_item;
  `uvm_object_utils(dma_cfg_seq_item)

  logic            we;
  logic [7:0]      addr;
  logic [3:0]      be;
  logic [31:0]     wdata;
  logic [31:0]     rdata;
  logic            ready;
  int unsigned     stall_cycles;   // observado: ciclos com req=1 e ready=0 antes do aceite
  longint unsigned cyc;            // observado: ciclo do aceite

  function new(string name = "dma_cfg_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s off=0x%02h wdata=0x%08h rdata=0x%08h stall=%0d cyc=%0d",
                     we ? "WR" : "RD", addr, wdata, rdata, stall_cycles, cyc);
  endfunction
endclass

class dma_axi_seq_item extends uvm_sequence_item;
  `uvm_object_utils(dma_axi_seq_item)

  logic            is_write;
  logic [31:0]     addr;
  logic [31:0]     wdata;
  logic [3:0]      wstrb;
  logic [31:0]     rdata;
  logic [1:0]      resp;           // bresp (escrita) ou rresp (leitura)
  int unsigned     aw_delay, w_delay, b_delay, ar_delay, r_delay;
  int unsigned     gap;            // observado: ciclos ociosos desde a transacao anterior
  longint unsigned start_cyc, end_cyc;

  function new(string name = "dma_axi_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return is_write ?
      $sformatf("AXI WR addr=0x%08h wdata=0x%08h wstrb=%b bresp=%0d gap=%0d cyc=%0d..%0d",
                addr, wdata, wstrb, resp, gap, start_cyc, end_cyc) :
      $sformatf("AXI RD addr=0x%08h rdata=0x%08h rresp=%0d gap=%0d cyc=%0d..%0d",
                addr, rdata, resp, gap, start_cyc, end_cyc);
  endfunction
endclass
