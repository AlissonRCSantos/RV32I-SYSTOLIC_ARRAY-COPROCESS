// -----------------------------------------------------------------------------
// core_imem_seq_item - transacao UVM que modela uma instrucao RV32I + Zicsr + MRET.
// Os campos ISA sao randomizados com constraints validas e empacotados em instr_word.
// -----------------------------------------------------------------------------
typedef enum int {
  OP_ADD, OP_SUB, OP_SLL, OP_SLT, OP_SLTU, OP_XOR, OP_SRL, OP_SRA, OP_OR, OP_AND,
  OP_ADDI, OP_SLTI, OP_SLTIU, OP_XORI, OP_ORI, OP_ANDI, OP_SLLI, OP_SRLI, OP_SRAI,
  OP_LB, OP_LH, OP_LW, OP_LBU, OP_LHU,
  OP_SB, OP_SH, OP_SW,
  OP_BEQ, OP_BNE, OP_BLT, OP_BGE, OP_BLTU, OP_BGEU,
  OP_LUI, OP_AUIPC, OP_JAL, OP_JALR,
  OP_CSRRW, OP_CSRRS, OP_CSRRWI, OP_CSRRSI, OP_MRET,
  OP_NOP
} rv32i_kind_e;

typedef enum int {
  FMT_R, FMT_I, FMT_S, FMT_B, FMT_U, FMT_J, FMT_CSR, FMT_SYS, FMT_NOP
} rv32i_fmt_e;

class core_imem_seq_item extends uvm_sequence_item;
  `uvm_object_utils(core_imem_seq_item)

  rand rv32i_kind_e        instr_kind;
  rand logic [4:0]         rd;
  rand logic [4:0]         rs1;
  rand logic [4:0]         rs2;
  rand logic signed [31:0] imm;
  rand logic [4:0]         shamt;
  rand logic [11:0]        csr_addr;

  // Campos derivados em post_randomize() ou preenchidos manualmente
  logic [6:0]              opcode;
  logic [2:0]              funct3;
  logic [6:0]              funct7;
  rv32i_fmt_e              fmt;
  logic [31:0]             instr_word;
  bit                      raw_override = 1'b0;

  // Campos observados pelo monitor
  logic [31:0]             pc_obs;
  bit                      is_isr_instr;

  constraint c_order {
    solve instr_kind before rd, rs1, rs2, imm, shamt, csr_addr;
  }

  constraint c_csr_valid {
    csr_addr inside {12'h300, 12'h304, 12'h305, 12'h341, 12'h342, 12'h344};
  }

  constraint c_imm_ranges {
    if (instr_kind inside {OP_BEQ, OP_BNE, OP_BLT, OP_BGE, OP_BLTU, OP_BGEU}) {
      imm[1:0] == 2'b00;
      imm inside {[8 : 32]};
    } else if (instr_kind == OP_JAL) {
      imm[1:0] == 2'b00;
      imm inside {[4 : 48]};
    } else if (instr_kind inside {OP_LW, OP_SW}) {
      imm[1:0] == 2'b00;
      imm inside {[0 : 1020]};
    } else if (instr_kind inside {OP_LH, OP_LHU, OP_SH}) {
      imm[0] == 1'b0;
      imm inside {[0 : 1022]};
    } else if (instr_kind inside {OP_LB, OP_LBU, OP_SB}) {
      imm inside {[0 : 1023]};
    } else if (instr_kind inside {OP_LUI, OP_AUIPC}) {
      imm[11:0] == 12'b0;
    } else {
      imm inside {[-2048 : 2047]};
    }
  }

  function new(string name = "core_imem_seq_item");
    super.new(name);
  endfunction

  function void pack_from_fields();
    funct7 = 7'h00;
    funct3 = 3'b000;
    case (instr_kind)
      OP_ADD:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h0; funct7 = 7'h00; end
      OP_SUB:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h0; funct7 = 7'h20; end
      OP_SLL:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h1; end
      OP_SLT:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h2; end
      OP_SLTU:   begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h3; end
      OP_XOR:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h4; end
      OP_SRL:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h5; funct7 = 7'h00; end
      OP_SRA:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h5; funct7 = 7'h20; end
      OP_OR:     begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h6; end
      OP_AND:    begin fmt = FMT_R; opcode = 7'h33; funct3 = 3'h7; end

      OP_ADDI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h0; end
      OP_SLTI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h2; end
      OP_SLTIU:  begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h3; end
      OP_XORI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h4; end
      OP_ORI:    begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h6; end
      OP_ANDI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h7; end
      OP_SLLI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h1; funct7 = 7'h00; end
      OP_SRLI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h5; funct7 = 7'h00; end
      OP_SRAI:   begin fmt = FMT_I; opcode = 7'h13; funct3 = 3'h5; funct7 = 7'h20; end

      OP_LB:     begin fmt = FMT_I; opcode = 7'h03; funct3 = 3'h0; end
      OP_LH:     begin fmt = FMT_I; opcode = 7'h03; funct3 = 3'h1; end
      OP_LW:     begin fmt = FMT_I; opcode = 7'h03; funct3 = 3'h2; end
      OP_LBU:    begin fmt = FMT_I; opcode = 7'h03; funct3 = 3'h4; end
      OP_LHU:    begin fmt = FMT_I; opcode = 7'h03; funct3 = 3'h5; end

      OP_SB:     begin fmt = FMT_S; opcode = 7'h23; funct3 = 3'h0; end
      OP_SH:     begin fmt = FMT_S; opcode = 7'h23; funct3 = 3'h1; end
      OP_SW:     begin fmt = FMT_S; opcode = 7'h23; funct3 = 3'h2; end

      OP_BEQ:    begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h0; end
      OP_BNE:    begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h1; end
      OP_BLT:    begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h4; end
      OP_BGE:    begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h5; end
      OP_BLTU:   begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h6; end
      OP_BGEU:   begin fmt = FMT_B; opcode = 7'h63; funct3 = 3'h7; end

      OP_LUI:    begin fmt = FMT_U; opcode = 7'h37; end
      OP_AUIPC:  begin fmt = FMT_U; opcode = 7'h17; end
      OP_JAL:    begin fmt = FMT_J; opcode = 7'h6F; end
      OP_JALR:   begin fmt = FMT_I; opcode = 7'h67; funct3 = 3'h0; end

      OP_CSRRW:  begin fmt = FMT_CSR; opcode = 7'h73; funct3 = 3'h1; end
      OP_CSRRS:  begin fmt = FMT_CSR; opcode = 7'h73; funct3 = 3'h2; end
      OP_CSRRWI: begin fmt = FMT_CSR; opcode = 7'h73; funct3 = 3'h5; end
      OP_CSRRSI: begin fmt = FMT_CSR; opcode = 7'h73; funct3 = 3'h6; end
      OP_MRET:   begin fmt = FMT_SYS; opcode = 7'h73; end
      default:   begin fmt = FMT_NOP; opcode = 7'h13; end
    endcase

    case (fmt)
      FMT_R:   instr_word = {funct7, rs2, rs1, funct3, rd, opcode};
      FMT_I:   instr_word = (instr_kind inside {OP_SLLI, OP_SRLI, OP_SRAI}) ?
                            {funct7, shamt, rs1, funct3, rd, opcode} :
                            {imm[11:0], rs1, funct3, rd, opcode};
      FMT_S:   instr_word = {imm[11:5], rs2, rs1, funct3, imm[4:0], opcode};
      FMT_B:   instr_word = {imm[12], imm[10:5], rs2, rs1, funct3, imm[4:1], imm[11], opcode};
      FMT_U:   instr_word = {imm[31:12], rd, opcode};
      FMT_J:   instr_word = {imm[20], imm[10:1], imm[11], imm[19:12], rd, opcode};
      FMT_CSR: instr_word = {csr_addr, rs1, funct3, rd, 7'h73};
      FMT_SYS: instr_word = 32'h3020_0073;
      default: instr_word = 32'h0000_0013;
    endcase
  endfunction

  function void post_randomize();
    if (!raw_override) pack_from_fields();
  endfunction

  function string convert2string();
    return $sformatf("%s pc=0x%08h word=0x%08h rd=x%0d rs1=x%0d rs2=x%0d",
                     instr_kind.name(), pc_obs, instr_word, rd, rs1, rs2);
  endfunction
endclass
