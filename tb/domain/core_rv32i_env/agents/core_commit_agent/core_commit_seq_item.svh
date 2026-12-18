// -----------------------------------------------------------------------------
// core_commit_seq_item - transacao capturada no estagio WB (ou evento de trap).
// -----------------------------------------------------------------------------
class core_commit_seq_item extends uvm_sequence_item;
  `uvm_object_utils(core_commit_seq_item)

  bit          valid;
  logic [31:0] pc;
  logic [31:0] instr;
  bit          rd_we;
  logic [4:0]  rd_addr;
  logic [31:0] rd_wdata;

  bit          is_mem;
  bit          mem_we;
  logic [31:0] mem_addr;
  logic [3:0]  mem_be;
  logic [31:0] mem_wdata;
  logic [31:0] mem_rdata;
  int unsigned mem_stalls;
  bit          had_load_use;

  bit          csr_we;
  logic [11:0] csr_addr;
  logic [31:0] csr_wdata;
  bit          mret_taken;
  bit          irq_sampled;
  logic [31:0] csr_mstatus_ex;
  logic [31:0] csr_mie_ex;

  bit          trap_taken;
  logic [31:0] trap_cause;
  logic [31:0] trap_epc;

  function new(string name = "core_commit_seq_item");
    super.new(name);
  endfunction

  function string convert2string();
    if (trap_taken)
      return $sformatf("TRAP mcause=0x%08h mepc=0x%08h", trap_cause, trap_epc);
    return $sformatf(
      "WB pc=0x%08h instr=0x%08h rd_we=%0b x%0d=0x%08h mem_we=%0b csr_we=%0b mret=%0b",
      pc, instr, rd_we, rd_addr, rd_wdata, mem_we, csr_we, mret_taken
    );
  endfunction
endclass
