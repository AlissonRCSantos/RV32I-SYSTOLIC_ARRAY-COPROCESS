// -----------------------------------------------------------------------------
// core_dmem_seq_item - um acesso Load/Store emitido pelo estagio MEM do core_rv32i.
//   Campos rand  : estimulo (regiao, we, addr, be, wdata, ciclos ociosos antes do req)
//   Campos obs.  : preenchidos pelo MONITOR a partir dos pinos (rdata, stall, addr_err,
//                  ciclo de inicio e de aceite). O driver tambem devolve rdata no item.
// -----------------------------------------------------------------------------
class core_dmem_seq_item extends uvm_sequence_item;
  `uvm_object_utils(core_dmem_seq_item)

  rand addr_region_e  region;
  rand bit            we;
  rand bit [31:0]     addr;
  rand bit [3:0]      be;
  rand bit [31:0]     wdata;
  rand int unsigned   idle_cycles;     // ciclos com req=0 antes do acesso (0 = back-to-back)

  // observados
  bit [31:0]          rdata;
  int unsigned        stall_cycles;    // ciclos com req=1 e ready=0 nesta transacao
  bit                 addr_err;        // addr_err_o no ciclo de aceite
  longint unsigned    start_cycle;     // primeiro ciclo com req=1
  longint unsigned    accept_cycle;    // ciclo em que req=1 e ready=1 (cycle_id da transacao)

  // ---------------------------------------------------------------- constraints
  constraint c_region_addr {
    (region == REG_RAM)         -> addr inside {[32'h0000_0000 : 32'h0000_FFFF]};
    (region == REG_COPROC_MMIO) -> addr inside {[32'h1000_0000 : 32'h1000_00FF]};
    (region == REG_OUT_OF_MAP)  -> !(addr inside {[32'h0000_0000 : 32'h0000_FFFF],
                                                  [32'h1000_0000 : 32'h1000_00FF]});
  }
  constraint c_valid_be { be inside {4'b1111, 4'b0011, 4'b1100, 4'b0001, 4'b0010, 4'b0100, 4'b1000}; }
  // offset de byte coerente com a mascara (como a LSU do RV32I gera SB/SH/SW)
  constraint c_be_align {
    (be == 4'b1111) -> addr[1:0] == 2'd0;
    (be == 4'b0011) -> addr[1:0] == 2'd0;
    (be == 4'b1100) -> addr[1:0] == 2'd2;
    (be == 4'b0001) -> addr[1:0] == 2'd0;
    (be == 4'b0010) -> addr[1:0] == 2'd1;
    (be == 4'b0100) -> addr[1:0] == 2'd2;
    (be == 4'b1000) -> addr[1:0] == 2'd3;
  }
  constraint c_region_dist { region dist {REG_RAM := 6, REG_COPROC_MMIO := 2, REG_OUT_OF_MAP := 2}; }
  constraint c_idle        { idle_cycles dist {0 := 6, [1:3] := 3, [4:8] := 1}; }

  function new(string name = "core_dmem_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s %s addr=0x%08h be=%04b wdata=0x%08h rdata=0x%08h stall=%0d err=%0b cyc=[%0d..%0d]",
                     we ? "ST" : "LD", region.name(), addr, be, wdata, rdata, stall_cycles, addr_err,
                     start_cycle, accept_cycle);
  endfunction

  function void do_copy(uvm_object rhs);
    core_dmem_seq_item r;
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel")
    super.do_copy(rhs);
    region = r.region; we = r.we; addr = r.addr; be = r.be; wdata = r.wdata;
    idle_cycles = r.idle_cycles; rdata = r.rdata; stall_cycles = r.stall_cycles;
    addr_err = r.addr_err; start_cycle = r.start_cycle; accept_cycle = r.accept_cycle;
  endfunction

  // compara o ACESSO (endereco, direcao, mascara, dado relevante); nao compara temporizacao
  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    core_dmem_seq_item r;
    if (!$cast(r, rhs)) return 0;
    if (we != r.we || addr != r.addr || be != r.be) return 0;
    return we ? (wdata == r.wdata) : (rdata == r.rdata);
  endfunction
endclass
