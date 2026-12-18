// -----------------------------------------------------------------------------
// coproc_cfg_seq_item - transacao MMIO na porta do coprocessador (0x00..0xFF).
// Campos compativeis com o contrato do coproc_env (we, addr, be, wdata, rdata, ready)
// mais cycle_id/stall_cycles para checagem no mfe_scoreboard.
// -----------------------------------------------------------------------------
class coproc_cfg_seq_item extends uvm_sequence_item;
  `uvm_object_utils(coproc_cfg_seq_item)

  rand logic        we;
  rand logic [7:0]  addr;
  rand logic [3:0]  be;
  rand logic [31:0] wdata;
  logic [31:0]      rdata;
  logic             ready;
  int unsigned      stall_cycles;
  longint unsigned  cycle_id;

  function new(string name = "coproc_cfg_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("COPROC_MMIO %s off=0x%02h be=%04b wdata=0x%08h rdata=0x%08h stall=%0d cyc=%0d",
                     we ? "WR" : "RD", addr, be, wdata, rdata, stall_cycles, cycle_id);
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    coproc_cfg_seq_item r;
    if (!$cast(r, rhs)) return 0;
    return (we === r.we) && (addr === r.addr) && (be === r.be) &&
           (we ? (wdata === r.wdata) : (rdata === r.rdata));
  endfunction
endclass
