// -----------------------------------------------------------------------------
// core_rv32i_coverage - modelo de cobertura funcional do core_rv32i_env
// (Spec secao 7: ISA groups, operand corners, hazards/stalls e Zicsr/IRQ).
// -----------------------------------------------------------------------------
class core_rv32i_coverage extends uvm_subscriber #(core_commit_seq_item);
  `uvm_component_utils(core_rv32i_coverage)

  bit          cov_en = 1'b1;

  // Variaveis amostradas
  logic [6:0]  s_opcode;
  logic [2:0]  s_funct3;
  logic [6:0]  s_funct7;
  logic [11:0] s_csr_addr;
  logic [4:0]  s_rd;
  logic [31:0] s_rd_wdata;
  logic [1:0]  s_mem_off;
  bit          s_mret;
  bit          s_branch_taken;
  logic [31:0] prev_pc = 32'h0;
  bit          has_prev = 1'b0;

  bit          s_load_use;
  int unsigned s_mem_stalls;
  bit          s_is_mem;
  bit          s_trap_taken;
  bit          s_irq_sampled;
  bit          s_mie;
  bit          s_meie;

  covergroup cg_isa_groups;
    option.per_instance = 1;
    cp_opcode: coverpoint s_opcode {
      bins op_r      = {7'h33};
      bins op_i      = {7'h13};
      bins op_load   = {7'h03};
      bins op_store  = {7'h23};
      bins op_branch = {7'h63};
      bins op_lui    = {7'h37};
      bins op_auipc  = {7'h17};
      bins op_jal    = {7'h6F};
      bins op_jalr   = {7'h67};
      bins op_sys    = {7'h73};
    }
    cp_r_ops: coverpoint {s_funct3, s_funct7} iff (s_opcode == 7'h33) {
      bins r_add  = {10'b000_0000000};
      bins r_sub  = {10'b000_0100000};
      bins r_sll  = {10'b001_0000000};
      bins r_slt  = {10'b010_0000000};
      bins r_sltu = {10'b011_0000000};
      bins r_xor  = {10'b100_0000000};
      bins r_srl  = {10'b101_0000000};
      bins r_sra  = {10'b101_0100000};
      bins r_or   = {10'b110_0000000};
      bins r_and  = {10'b111_0000000};
    }
    cp_i_alu: coverpoint s_funct3 iff (s_opcode == 7'h13) {
      bins i_addi  = {3'h0};
      bins i_slli  = {3'h1};
      bins i_slti  = {3'h2};
      bins i_sltiu = {3'h3};
      bins i_xori  = {3'h4};
      bins i_srx   = {3'h5};
      bins i_ori   = {3'h6};
      bins i_andi  = {3'h7};
    }
    cp_mem_ops: coverpoint {s_opcode, s_funct3} iff (s_opcode inside {7'h03, 7'h23}) {
      bins ld_b  = {10'b0000011_000};
      bins ld_h  = {10'b0000011_001};
      bins ld_w  = {10'b0000011_010};
      bins ld_bu = {10'b0000011_100};
      bins ld_hu = {10'b0000011_101};
      bins st_b  = {10'b0100011_000};
      bins st_h  = {10'b0100011_001};
      bins st_w  = {10'b0100011_010};
    }
    cp_mem_off: coverpoint s_mem_off iff (s_opcode inside {7'h03, 7'h23}) {
      bins off0 = {2'd0};
      bins off1 = {2'd1};
      bins off2 = {2'd2};
      bins off3 = {2'd3};
    }
    cp_branch_ops: coverpoint s_funct3 iff (s_opcode == 7'h63) {
      bins b_beq  = {3'h0};
      bins b_bne  = {3'h1};
      bins b_blt  = {3'h4};
      bins b_bge  = {3'h5};
      bins b_bltu = {3'h6};
      bins b_bgeu = {3'h7};
    }
    cp_csr_ops: coverpoint s_funct3 iff (s_opcode == 7'h73 && !s_mret) {
      bins csrrw  = {3'h1};
      bins csrrs  = {3'h2};
      bins csrrwi = {3'h5};
      bins csrrsi = {3'h6};
    }
    cp_csr_addr: coverpoint s_csr_addr iff (s_opcode == 7'h73 && !s_mret && s_funct3 != 0) {
      bins mstatus = {12'h300};
      bins mie     = {12'h304};
      bins mtvec   = {12'h305};
      bins mepc    = {12'h341};
      bins mcause  = {12'h342};
      bins mip     = {12'h344};
    }
  endgroup

  covergroup cg_operands;
    option.per_instance = 1;
    cp_rd_zero: coverpoint (s_rd == 5'd0) {
      bins zero_reg = {1'b1};
      bins gpr_reg  = {1'b0};
    }
    cp_val_corners: coverpoint s_rd_wdata {
      bins val_zero = {32'h0000_0000};
      bins val_one  = {32'h0000_0001};
      bins val_m1   = {32'hFFFF_FFFF};
      bins val_min  = {32'h8000_0000};
      bins val_max  = {32'h7FFF_FFFF};
      bins val_misc = default;
    }
  endgroup

  covergroup cg_hazards;
    option.per_instance = 1;
    cp_load_use: coverpoint s_load_use {
      bins no_stall = {1'b0};
      bins stalled  = {1'b1};
    }
    cp_dmem_stall: coverpoint s_mem_stalls iff (s_is_mem) {
      bins zero_ws  = {0};
      bins some_ws  = {[1 : 10]};
    }
  endgroup

  covergroup cg_irq_zicsr;
    option.per_instance = 1;
    cp_trap: coverpoint s_trap_taken {
      bins retired  = {1'b0};
      bins irq_trap = {1'b1};
    }
    cp_mret: coverpoint s_mret {
      bins normal_op = {1'b0};
      bins mret_op   = {1'b1};
    }
    cp_irq_mask: coverpoint {s_irq_sampled, s_mie, s_meie} iff (!s_trap_taken) {
      bins no_irq      = {3'b000, 3'b001, 3'b010, 3'b011};
      bins masked_mie0 = {3'b100, 3'b101};
      bins masked_en0  = {3'b110};
      bins pending_en  = {3'b111};
    }
  endgroup

  function new(string name = "core_rv32i_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_isa_groups = new();
    cg_operands   = new();
    cg_hazards    = new();
    cg_irq_zicsr  = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if ($test$plusargs("COV_DISABLE")) cov_en = 1'b0;
  endfunction

  function void write(core_commit_seq_item t);
    if (!cov_en) return;
    s_trap_taken = t.trap_taken;
    if (t.trap_taken) begin
      cg_irq_zicsr.sample();
      return;
    end
    if (!t.valid) return;

    s_opcode      = t.instr[6:0];
    s_rd          = t.instr[11:7];
    s_funct3      = t.instr[14:12];
    s_funct7      = t.instr[31:25];
    s_csr_addr    = t.instr[31:20];
    s_rd_wdata    = t.rd_wdata;
    s_mem_off     = t.mem_addr[1:0];
    s_mret        = t.mret_taken;
    s_load_use    = t.had_load_use;
    s_mem_stalls  = t.mem_stalls;
    s_is_mem      = t.is_mem;
    s_irq_sampled = t.irq_sampled;
    s_mie         = t.csr_mstatus_ex[3];
    s_meie        = t.csr_mie_ex[11];

    if (has_prev && (t.pc != prev_pc + 32'd4)) s_branch_taken = 1'b1;
    else s_branch_taken = 1'b0;
    prev_pc  = t.pc;
    has_prev = 1'b1;

    cg_isa_groups.sample();
    cg_operands.sample();
    cg_hazards.sample();
    cg_irq_zicsr.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (cov_en) begin
      `uvm_info("CORE_COV", $sformatf(
        "Cobertura Funcional: isa=%.1f%% op=%.1f%% haz=%.1f%% irq=%.1f%%",
        cg_isa_groups.get_inst_coverage(),
        cg_operands.get_inst_coverage(),
        cg_hazards.get_inst_coverage(),
        cg_irq_zicsr.get_inst_coverage()), UVM_LOW)
    end
  endfunction
endclass
