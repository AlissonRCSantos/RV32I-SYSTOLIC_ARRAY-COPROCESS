// -----------------------------------------------------------------------------
// core_imem_seq_lib - sequences dirigidas e aleatorias de instrucoes RV32I.
// Todas geram itens via start_item / randomize (ou campos dirigidos) / finish_item.
// -----------------------------------------------------------------------------
class core_imem_base_seq extends uvm_sequence #(core_imem_seq_item);
  `uvm_object_utils(core_imem_base_seq)

  function new(string name = "core_imem_base_seq");
    super.new(name);
  endfunction

  task emit_item(
    input rv32i_kind_e kind,
    input logic [4:0]  rd_v = 5'd0,
    input logic [4:0]  rs1_v = 5'd0,
    input logic [4:0]  rs2_v = 5'd0,
    input int signed   imm_v = 0,
    input logic [4:0]  shamt_v = 5'd0,
    input logic [11:0] csr_v = 12'h300
  );
    core_imem_seq_item req = core_imem_seq_item::type_id::create("req");
    start_item(req);
    req.raw_override = 1'b1;
    req.instr_kind   = kind;
    req.rd           = rd_v;
    req.rs1          = rs1_v;
    req.rs2          = rs2_v;
    req.imm          = imm_v;
    req.shamt        = shamt_v;
    req.csr_addr     = csr_v;
    req.pack_from_fields();
    finish_item(req);
  endtask

  task emit_nops(int unsigned count = 6);
    for (int unsigned k = 0; k < count; k++) emit_item(OP_NOP);
  endtask
endclass

// 1. Sanidade: inicializa registradores, soma, grava na RAM e le de volta
class core_imem_sanity_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_sanity_seq)
  function new(string name = "core_imem_sanity_seq");
    super.new(name);
  endfunction
  task body();
    emit_item(OP_ADDI, 5'd1, 5'd0, 5'd0, 15);
    emit_item(OP_ADDI, 5'd2, 5'd0, 5'd0, 27);
    emit_item(OP_ADD,  5'd3, 5'd1, 5'd2);       // EX->EX e MEM->EX fwd
    emit_item(OP_SW,   5'd0, 5'd0, 5'd3, 16);   // RAM[0x10] = 42
    emit_item(OP_LW,   5'd4, 5'd0, 5'd0, 16);   // Load
    emit_item(OP_ADDI, 5'd5, 5'd4, 5'd0, 8);    // Load-use stall
    emit_nops(6);
  endtask
endclass

// 2. Varredura ISA dirigida + extremos aritmeticos + alinhamentos LB/LH/SB/SH
class core_imem_isa_directed_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_isa_directed_seq)
  function new(string name = "core_imem_isa_directed_seq");
    super.new(name);
  endfunction
  task body();
    // Cantos em x1..x5: 0, 1, -1, MIN_NEG (0x80000000), MAX_POS (0x7FFFFFFF)
    emit_item(OP_ADDI, 5'd1, 5'd0, 5'd0, 0);
    emit_item(OP_ADDI, 5'd2, 5'd0, 5'd0, 1);
    emit_item(OP_ADDI, 5'd3, 5'd0, 5'd0, -1);
    emit_item(OP_LUI,  5'd4, 5'd0, 5'd0, 32'sh8000_0000);
    emit_item(OP_ADDI, 5'd5, 5'd4, 5'd0, -1);   // 0x7FFF_FFFF
    emit_item(OP_ADDI, 5'd6, 5'd0, 5'd0, 31);   // shamt=31

    // Tipo R completo (todos os 10)
    emit_item(OP_ADD,  5'd7,  5'd4, 5'd2);
    emit_item(OP_SUB,  5'd8,  5'd5, 5'd4);
    emit_item(OP_SLL,  5'd9,  5'd2, 5'd6);
    emit_item(OP_SLT,  5'd10, 5'd4, 5'd5);
    emit_item(OP_SLTU, 5'd11, 5'd4, 5'd5);
    emit_item(OP_XOR,  5'd12, 5'd3, 5'd4);
    emit_item(OP_SRL,  5'd13, 5'd4, 5'd6);
    emit_item(OP_SRA,  5'd14, 5'd4, 5'd6);
    emit_item(OP_OR,   5'd15, 5'd2, 5'd4);
    emit_item(OP_AND,  5'd16, 5'd3, 5'd5);

    // Tipo I completo (inclui shamt 0, 1, 15, 31)
    emit_item(OP_SLTI,  5'd17, 5'd4, 5'd0, 0);
    emit_item(OP_SLTIU, 5'd18, 5'd4, 5'd0, -1);
    emit_item(OP_XORI,  5'd19, 5'd5, 5'd0, -1);
    emit_item(OP_ORI,   5'd20, 5'd1, 5'd0, 16'h05A5);
    emit_item(OP_ANDI,  5'd21, 5'd3, 5'd0, 16'h00FF);
    emit_item(OP_SLLI,  5'd22, 5'd2, 5'd0, 0, 5'd15);
    emit_item(OP_SRLI,  5'd23, 5'd4, 5'd0, 0, 5'd1);
    emit_item(OP_SRAI,  5'd24, 5'd4, 5'd0, 0, 5'd15);
    emit_item(OP_SLLI,  5'd25, 5'd2, 5'd0, 0, 5'd0);
    emit_item(OP_AUIPC, 5'd26, 5'd0, 5'd0, 32'h0001_2000);

    // Escrita em x0 (deve manter x0 == 0)
    emit_item(OP_ADDI, 5'd0, 5'd3, 5'd0, 123);

    // Stores & Loads nos 4 offsets de byte e 2 offsets de halfword
    emit_item(OP_LUI, 5'd27, 5'd0, 5'd0, 32'h89AB_C000);
    emit_item(OP_ORI, 5'd27, 5'd27, 5'd0, 32'shFFFF_FDEF); // 0x89AB_CDEF (sign-ext -12bit? ok masked)
    emit_item(OP_SW,  5'd0, 5'd0, 5'd27, 32);
    emit_item(OP_SB,  5'd0, 5'd0, 5'd3,  36);
    emit_item(OP_SB,  5'd0, 5'd0, 5'd2,  37);
    emit_item(OP_SB,  5'd0, 5'd0, 5'd3,  38);
    emit_item(OP_SB,  5'd0, 5'd0, 5'd2,  39);
    emit_item(OP_SH,  5'd0, 5'd0, 5'd27, 40);
    emit_item(OP_SH,  5'd0, 5'd0, 5'd3,  42);

    emit_item(OP_LB,  5'd28, 5'd0, 5'd0, 36);
    emit_item(OP_LBU, 5'd29, 5'd0, 5'd0, 36);
    emit_item(OP_LB,  5'd30, 5'd0, 5'd0, 37);
    emit_item(OP_LBU, 5'd31, 5'd0, 5'd0, 38);
    emit_item(OP_LB,  5'd1,  5'd0, 5'd0, 39);
    emit_item(OP_LH,  5'd2,  5'd0, 5'd0, 40);
    emit_item(OP_LHU, 5'd3,  5'd0, 5'd0, 40);
    emit_item(OP_LH,  5'd4,  5'd0, 5'd0, 42);
    emit_item(OP_LHU, 5'd5,  5'd0, 5'd0, 42);
    emit_item(OP_LW,  5'd6,  5'd0, 5'd0, 32);
    emit_nops(6);
  endtask
endclass

// 3. Desvios (taken + not_taken para todos os 6), JAL e JALR com bit 0 impar
class core_imem_branch_jump_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_branch_jump_seq)
  function new(string name = "core_imem_branch_jump_seq");
    super.new(name);
  endfunction
  task body();
    emit_item(OP_ADDI, 5'd1, 5'd0, 5'd0, -5);
    emit_item(OP_ADDI, 5'd2, 5'd0, 5'd0, 5);
    // Branches NOT TAKEN
    emit_item(OP_BEQ,  5'd0, 5'd1, 5'd2, 12);
    emit_item(OP_BNE,  5'd0, 5'd1, 5'd1, 12);
    emit_item(OP_BLT,  5'd0, 5'd2, 5'd1, 12);
    emit_item(OP_BGE,  5'd0, 5'd1, 5'd2, 12);
    emit_item(OP_BLTU, 5'd0, 5'd1, 5'd2, 12); // -5 (unsigned huge) > 5
    emit_item(OP_BGEU, 5'd0, 5'd2, 5'd1, 12);
    // Branches TAKEN (pula 8 bytes, isto e, pula a instrucao seguinte que deve ser flusheada!)
    emit_item(OP_BEQ,  5'd0, 5'd1, 5'd1, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    emit_item(OP_BNE,  5'd0, 5'd1, 5'd2, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    emit_item(OP_BLT,  5'd0, 5'd1, 5'd2, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    emit_item(OP_BGE,  5'd0, 5'd2, 5'd1, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    emit_item(OP_BLTU, 5'd0, 5'd2, 5'd1, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    emit_item(OP_BGEU, 5'd0, 5'd1, 5'd2, 12); emit_item(OP_ADDI, 5'd28, 5'd0, 5'd0, 99); emit_item(OP_NOP);
    // JAL
    emit_item(OP_JAL,  5'd10, 5'd0, 5'd0, 12); emit_item(OP_ADDI, 5'd29, 5'd0, 5'd0, 77); emit_item(OP_NOP);
    // JALR com bit 0 impar: target = (x10 + 9) & ~1 = x10 + 8
    emit_item(OP_ADDI, 5'd11, 5'd10, 5'd0, 12); // x11 = pc apos JAL + 12 (2 instrucoes depois do ADDI atual? calcula exato via AUIPC!)
    emit_item(OP_AUIPC, 5'd12, 5'd0, 5'd0, 0);  // x12 = PC atual (X)
    emit_item(OP_JALR, 5'd13, 5'd12, 5'd0, 17); // alvo = (X + 17) & ~1 = X + 16 (pula 2 slots -> aterriza apos 2 ADDI)
    emit_item(OP_ADDI, 5'd30, 5'd0, 5'd0, 88);  // PC = X+8  (deve ser flusheado)
    emit_item(OP_ADDI, 5'd31, 5'd0, 5'd0, 88);  // PC = X+12 (deve ser flusheado)
    emit_item(OP_ADDI, 5'd14, 5'd13, 5'd0, 1);  // PC = X+16 (chegada exata do JALR)
    emit_nops(6);
  endtask
endclass

// 4. Hazards intensivos: RAW EX->EX, MEM->EX e Load-Use consecutivos
class core_imem_hazard_fwd_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_hazard_fwd_seq)
  function new(string name = "core_imem_hazard_fwd_seq");
    super.new(name);
  endfunction
  task body();
    emit_item(OP_ADDI, 5'd1, 5'd0, 5'd0, 10);
    emit_item(OP_SW,   5'd0, 5'd0, 5'd1, 64);   // RAM[64] = 10
    // Cadeia EX->EX (distancia 1) em rs1 e rs2
    emit_item(OP_ADDI, 5'd2, 5'd1, 5'd0, 5);
    emit_item(OP_ADD,  5'd3, 5'd2, 5'd1);
    emit_item(OP_SUB,  5'd4, 5'd3, 5'd2);
    // Load-use hazard em rs1, depois rs2, depois SW
    emit_item(OP_LW,   5'd5, 5'd0, 5'd0, 64);
    emit_item(OP_ADD,  5'd6, 5'd5, 5'd4);       // load-use stall em rs1
    emit_item(OP_LW,   5'd7, 5'd0, 5'd0, 64);
    emit_item(OP_SUB,  5'd8, 5'd6, 5'd7);       // load-use stall em rs2
    emit_item(OP_LW,   5'd9, 5'd0, 5'd0, 64);
    emit_item(OP_SW,   5'd0, 5'd0, 5'd9, 68);   // load-use store data
    emit_nops(6);
  endtask
endclass

// 5. Zicsr dirigido (todos os 6 CSRs + escrita com rs1=x0 + mip RO)
class core_imem_zicsr_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_zicsr_seq)
  function new(string name = "core_imem_zicsr_seq");
    super.new(name);
  endfunction
  task body();
    emit_item(OP_LUI,    5'd1, 5'd0, 5'd0, 32'h0000_1000);
    emit_item(OP_ADDI,   5'd1, 5'd1, 5'd0, 32'sh403);     // 0x1403 (bits [1:0] = 3)
    emit_item(OP_CSRRW,  5'd2, 5'd1, 5'd0, 0, 0, 12'h305); // mtvec = 0x1400
    emit_item(OP_CSRRS,  5'd3, 5'd0, 5'd0, 0, 0, 12'h305); // rs1=x0: apenas le mtvec
    emit_item(OP_CSRRWI, 5'd4, 5'd8, 5'd0, 0, 0, 12'h300); // mstatus.MIE = 1
    emit_item(OP_CSRRSI, 5'd5, 5'd0, 5'd0, 0, 0, 12'h300); // uimm=0: apenas le mstatus
    emit_item(OP_LUI,    5'd6, 5'd0, 5'd0, 32'h0000_1000);
    emit_item(OP_ADDI,   5'd6, 5'd6, 5'd0, -2048);         // 0x800 (MEIE)
    emit_item(OP_CSRRS,  5'd7, 5'd6, 5'd0, 0, 0, 12'h304); // mie.MEIE = 1
    emit_item(OP_CSRRW,  5'd8, 5'd1, 5'd0, 0, 0, 12'h341); // mepc = 0x1400
    emit_item(OP_CSRRW,  5'd9, 5'd1, 5'd0, 0, 0, 12'h342); // mcause = 0x1403
    emit_item(OP_CSRRW,  5'd10,5'd1, 5'd0, 0, 0, 12'h344); // mip (RO: escrita ignorada)
    emit_item(OP_CSRRS,  5'd11,5'd0, 5'd0, 0, 0, 12'h344); // le mip
    emit_nops(6);
  endtask
endclass

// 6. Programa base para teste de interrupcoes (habilita mtvec=0x400, MEIE=1, MIE=1)
class core_imem_irq_prog_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_irq_prog_seq)
  function new(string name = "core_imem_irq_prog_seq");
    super.new(name);
  endfunction
  task body();
    // 1. Janela mascarada (MIE=0, MEIE=0)
    emit_item(OP_ADDI, 5'd1, 5'd0, 5'd0, 32'h400);
    emit_item(OP_CSRRW, 5'd0, 5'd1, 5'd0, 0, 0, 12'h305); // mtvec = 0x400
    for (int i = 0; i < 12; i++) emit_item(OP_ADDI, 5'd2, 5'd2, 5'd0, 1);
    // 2. Habilita MEIE=1 (ainda com MIE=0)
    emit_item(OP_ADDI, 5'd3, 5'd0, 5'd0, 2047);
    emit_item(OP_ADDI, 5'd3, 5'd3, 5'd0, 1);              // 0x800
    emit_item(OP_CSRRS, 5'd0, 5'd3, 5'd0, 0, 0, 12'h304); // mie.MEIE = 1
    for (int i = 0; i < 10; i++) emit_item(OP_ADDI, 5'd2, 5'd2, 5'd0, 1);
    // 3. Habilita MIE=1 e executa ALU + LW/SW + JAL durante janela de IRQ
    emit_item(OP_CSRRSI, 5'd0, 5'd8, 5'd0, 0, 0, 12'h300); // mstatus.MIE = 1
    for (int i = 0; i < 40; i++) begin
      emit_item(OP_ADDI, 5'd4, 5'd4, 5'd0, 1);
      emit_item(OP_SW,   5'd0, 5'd0, 5'd4, 80);
      emit_item(OP_LW,   5'd5, 5'd0, 5'd0, 80);
    end
    emit_nops(8);
  endtask
endclass

// 7. Sequence aleatoria com vies de hazards e garantia contra loop infinito/desalinhamento
class core_imem_random_seq extends core_imem_base_seq;
  `uvm_object_utils(core_imem_random_seq)

  int unsigned num_instrs = 120;

  function new(string name = "core_imem_random_seq");
    super.new(name);
  endfunction

  task body();
    logic [4:0] prev_rd1 = 5'd1;
    logic [4:0] prev_rd2 = 5'd2;
    core_imem_seq_item req;

    // Preambulo: carrega cantos em x1..x4 + configura mtvec=0x400, MEIE=1, MIE=1
    emit_item(OP_ADDI,   5'd1, 5'd0, 5'd0, 32'h400);
    emit_item(OP_CSRRW,  5'd0, 5'd1, 5'd0, 0, 0, 12'h305);
    emit_item(OP_LUI,    5'd2, 5'd0, 5'd0, 32'sh8000_0000);
    emit_item(OP_ADDI,   5'd3, 5'd0, 5'd0, -1);
    emit_item(OP_ADDI,   5'd4, 5'd0, 5'd0, 2047);
    emit_item(OP_ADDI,   5'd4, 5'd4, 5'd0, 1);
    emit_item(OP_CSRRS,  5'd0, 5'd4, 5'd0, 0, 0, 12'h304);
    emit_item(OP_CSRRSI, 5'd0, 5'd8, 5'd0, 0, 0, 12'h300);

    for (int unsigned k = 0; k < num_instrs; k++) begin
      req = core_imem_seq_item::type_id::create($sformatf("rnd_ins_%0d", k));
      start_item(req);
      if (!req.randomize() with {
        // Evita OP_JALR aleatorio para nao saltar para endereco invalido
        !(instr_kind inside {OP_JALR, OP_MRET});
        instr_kind dist {
          [OP_ADD:OP_AND]   := 35,
          [OP_ADDI:OP_SRAI] := 25,
          [OP_LB:OP_LHU]    := 12,
          [OP_SB:OP_SW]     := 12,
          [OP_BEQ:OP_BGEU]  := 8,
          OP_LUI            := 3,
          OP_AUIPC          := 2,
          OP_JAL            := 2,
          [OP_CSRRW:OP_CSRRSI] := 4
        };
        // Load/Store sempre usa base x0 + imm valido/alinhado na RAM [0..1020]
        if (instr_kind inside {[OP_LB:OP_SW]}) {
          rs1 == 5'd0;
        } else if (instr_kind inside {[OP_ADD:OP_AND], [OP_BEQ:OP_BGEU]}) {
          // Vies forte de RAW hazard (EX->EX e MEM->EX)
          rs1 dist {prev_rd1 := 5, prev_rd2 := 3, [0:31] := 2};
          rs2 dist {prev_rd1 := 4, prev_rd2 := 3, [0:31] := 3};
        } else if (instr_kind inside {[OP_ADDI:OP_SRAI]}) {
          rs1 dist {prev_rd1 := 5, prev_rd2 := 3, [0:31] := 2};
        }
        // Em CSRs aleatorios evita sobrescrever mtvec/mie para nao quebrar ISR
        if (instr_kind inside {[OP_CSRRW:OP_CSRRSI]}) {
          csr_addr inside {12'h300, 12'h341, 12'h342, 12'h344};
        }
      }) begin
        `uvm_fatal("CORE_RND_SEQ", "Falha ao randomizar instrucao RV32I")
      end
      if (req.rd != 5'd0 && !(req.instr_kind inside {[OP_SB:OP_BGEU]})) begin
        prev_rd2 = prev_rd1;
        prev_rd1 = req.rd;
      end
      finish_item(req);
    end
    emit_nops(6);
  endtask
endclass
