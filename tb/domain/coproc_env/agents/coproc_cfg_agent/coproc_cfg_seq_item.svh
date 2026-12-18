// -----------------------------------------------------------------------------
// coproc_cfg_seq_item - um acesso MMIO aos registradores do coprocessador
// (0x1000_0000..0x1000_001C, offset de 8 bits). Contrato: o DRIVER devolve rdata e
// ready no proprio item (mesmo handle) ao concluir a leitura.
// -----------------------------------------------------------------------------
class coproc_cfg_seq_item extends uvm_sequence_item;
  `uvm_object_utils(coproc_cfg_seq_item)

  rand logic        we;
  rand logic [7:0]  addr;
  rand logic [3:0]  be;
  rand logic [31:0] wdata;
  logic [31:0]      rdata;          // observado: dado lido
  logic             ready;          // observado: coproc_cfg_ready_o no aceite
  rand int unsigned idle_cycles;    // ciclos ociosos antes de dirigir o acesso
  longint unsigned  cyc;            // observado: ciclo do aceite (req && ready)

  constraint c_addr_valid { addr inside {8'h00, 8'h04, 8'h08, 8'h0C, 8'h10, 8'h14, 8'h18, 8'h1C}; }
  constraint c_word_align { addr[1:0] == 2'b00; }
  constraint c_be_default { soft be == 4'b1111; }
  constraint c_idle       { idle_cycles inside {[0:3]}; }

  function new(string name = "coproc_cfg_seq_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    coproc_cfg_seq_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    we = r.we; addr = r.addr; be = r.be; wdata = r.wdata; rdata = r.rdata;
    ready = r.ready; idle_cycles = r.idle_cycles; cyc = r.cyc;
  endfunction

  function string convert2string();
    return $sformatf("%s off=0x%02h be=%b wdata=0x%08h rdata=0x%08h cyc=%0d",
                     we ? "WR" : "RD", addr, be, wdata, rdata, cyc);
  endfunction
endclass
