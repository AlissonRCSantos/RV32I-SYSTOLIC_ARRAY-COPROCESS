// -----------------------------------------------------------------------------
// core_rv32i_ref_wrapper - fachada do ISS Golden Model do core_rv32i.
//   Padrao : DPI-C -> rv32i_dpi_wrapper.c -> rv32i_ref_model.py (Python)
//   +define+CORE_NO_DPI : ISS nativo em SystemVerilog (equivalente bit a bit).
// -----------------------------------------------------------------------------
`ifndef CORE_NO_DPI
import "DPI-C" function void dpi_rv32i_reset();
import "DPI-C" function void dpi_rv32i_step(
  input  int unsigned instr,
  input  int unsigned mem_rdata,
  input  int unsigned irq_level,
  output int unsigned exp_pc,
  output int unsigned next_pc,
  output int unsigned rd_we,
  output int unsigned rd_addr,
  output int unsigned rd_wdata,
  output int unsigned mem_we,
  output int unsigned mem_addr,
  output int unsigned mem_be,
  output int unsigned mem_wdata,
  output int unsigned csr_we,
  output int unsigned csr_addr,
  output int unsigned csr_wdata
);
import "DPI-C" function void dpi_rv32i_take_irq(
  input  int unsigned epc,
  output int unsigned next_pc,
  output int unsigned exp_mcause,
  output int unsigned exp_mepc
);
import "DPI-C" function int unsigned dpi_rv32i_get_csr(input int unsigned addr);
`endif

class core_rv32i_ref_wrapper;
`ifdef CORE_NO_DPI
  logic [31:0] pc;
  logic [31:0] regs [0:31];
  logic [31:0] mstatus, mie, mtvec, mepc, mcause, mip;
`endif

  function void reset();
`ifdef CORE_NO_DPI
    pc = 32'h0;
    foreach (regs[i]) regs[i] = 32'h0;
    mstatus = 32'h0; mie = 32'h0; mtvec = 32'h0;
    mepc    = 32'h0; mcause = 32'h0; mip = 32'h0;
`else
    dpi_rv32i_reset();
`endif
  endfunction

`ifdef CORE_NO_DPI
  static function logic signed [31:0] sext12(logic [11:0] v);
    return {{20{v[11]}}, v};
  endfunction

  function logic [31:0] exec_alu(logic [2:0] f3, bit alt, logic [31:0] a, logic [31:0] b);
    case (f3)
      3'h0: return alt ? (a - b) : (a + b);
      3'h1: return a << b[4:0];
      3'h2: return ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
      3'h3: return (a < b) ? 32'd1 : 32'd0;
      3'h4: return a ^ b;
      3'h5: return alt ? ($signed(a) >>> b[4:0]) : (a >> b[4:0]);
      3'h6: return a | b;
      default: return a & b;
    endcase
  endfunction
`endif

  function void step(
    input  int unsigned instr,
    input  int unsigned mem_rdata,
    input  int unsigned irq_level,
    output int unsigned exp_pc,
    output int unsigned next_pc,
    output int unsigned rd_we,
    output int unsigned rd_addr,
    output int unsigned rd_wdata,
    output int unsigned mem_we,
    output int unsigned mem_addr,
    output int unsigned mem_be,
    output int unsigned mem_wdata,
    output int unsigned csr_we,
    output int unsigned csr_addr_out,
    output int unsigned csr_wdata
  );
`ifdef CORE_NO_DPI
    logic [6:0]  opcode = instr[6:0];
    logic [4:0]  rd     = instr[11:7];
    logic [2:0]  f3     = instr[14:12];
    logic [4:0]  rs1    = instr[19:15];
    logic [4:0]  rs2    = instr[24:20];
    logic [6:0]  f7     = instr[31:25];
    logic [31:0] v1     = regs[rs1];
    logic [31:0] v2     = regs[rs2];
    logic [31:0] npc    = pc + 32'd4;
    logic [31:0] addr, res, imm_b, imm_j, old_csr, src, nw;
    logic [1:0]  off;
    bit          do_wr;

    if (irq_level[0]) mip[11] = 1'b1; else mip[11] = 1'b0;
    exp_pc = pc;
    rd_we = 0; rd_addr = rd; rd_wdata = 0;
    mem_we = 0; mem_addr = 0; mem_be = 0; mem_wdata = 0;
    csr_we = 0; csr_addr_out = 0; csr_wdata = 0;

    case (opcode)
      7'h33: begin
        res = exec_alu(f3, (f7 == 7'h20), v1, v2);
        if (rd != 0) regs[rd] = res;
        rd_we = 1; rd_wdata = res;
      end
      7'h13: begin
        res = exec_alu(f3, (f7 == 7'h20 && f3 == 3'h5), v1, sext12(instr[31:20]));
        if (rd != 0) regs[rd] = res;
        rd_we = 1; rd_wdata = res;
      end
      7'h03: begin
        addr = v1 + sext12(instr[31:20]);
        off  = addr[1:0];
        case (f3)
          3'h0: res = {{24{mem_rdata[off*8 + 7]}}, mem_rdata[off*8 +: 8]};
          3'h1: res = {{16{mem_rdata[(off[1]*16) + 15]}}, mem_rdata[off[1]*16 +: 16]};
          3'h4: res = {24'b0, mem_rdata[off*8 +: 8]};
          3'h5: res = {16'b0, mem_rdata[off[1]*16 +: 16]};
          default: res = mem_rdata;
        endcase
        if (rd != 0) regs[rd] = res;
        rd_we = 1; rd_wdata = res; mem_addr = addr;
      end
      7'h23: begin
        addr = v1 + sext12({instr[31:25], instr[11:7]});
        off  = addr[1:0];
        mem_we = 1; mem_addr = addr;
        case (f3[1:0])
          2'b00: begin mem_be = 4'b0001 << off;             mem_wdata = {4{v2[7:0]}};  end
          2'b01: begin mem_be = off[1] ? 4'b1100 : 4'b0011; mem_wdata = {2{v2[15:0]}}; end
          default: begin mem_be = 4'b1111;                  mem_wdata = v2;            end
        endcase
      end
      7'h63: begin
        imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
        case (f3)
          3'h0: if (v1 == v2) npc = pc + imm_b;
          3'h1: if (v1 != v2) npc = pc + imm_b;
          3'h4: if ($signed(v1) <  $signed(v2)) npc = pc + imm_b;
          3'h5: if ($signed(v1) >= $signed(v2)) npc = pc + imm_b;
          3'h6: if (v1 <  v2) npc = pc + imm_b;
          3'h7: if (v1 >= v2) npc = pc + imm_b;
          default: ;
        endcase
      end
      7'h37: begin
        res = {instr[31:12], 12'b0};
        if (rd != 0) regs[rd] = res;
        rd_we = 1; rd_wdata = res;
      end
      7'h17: begin
        res = pc + {instr[31:12], 12'b0};
        if (rd != 0) regs[rd] = res;
        rd_we = 1; rd_wdata = res;
      end
      7'h6F: begin
        imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};
        if (rd != 0) regs[rd] = npc;
        rd_we = 1; rd_wdata = npc;
        npc = pc + imm_j;
      end
      7'h67: begin
        res = (v1 + sext12(instr[31:20])) & 32'hFFFF_FFFE;
        if (rd != 0) regs[rd] = npc;
        rd_we = 1; rd_wdata = npc;
        npc = res;
      end
      7'h73: begin
        if (f3 == 3'h0 && instr[31:20] == 12'h302) begin
          logic mpie_b = mstatus[7];
          mstatus[3] = mpie_b;
          mstatus[7] = 1'b1;
          npc = mepc;
        end else if (f3 inside {3'h1, 3'h2, 3'h5, 3'h6}) begin
          logic [11:0] ca = instr[31:20];
          src = f3[2] ? {27'b0, rs1} : v1;
          case (ca)
            12'h300: old_csr = mstatus;
            12'h304: old_csr = mie;
            12'h305: old_csr = mtvec;
            12'h341: old_csr = mepc;
            12'h342: old_csr = mcause;
            12'h344: old_csr = mip;
            default: old_csr = 32'h0;
          endcase
          if (f3[1:0] == 2'b01) begin
            nw = src; do_wr = 1'b1;
          end else begin
            nw = old_csr | src; do_wr = (rs1 != 0);
          end
          if (do_wr) begin
            case (ca)
              12'h300: begin mstatus = nw & 32'h0000_0088; csr_we = 1; csr_addr_out = ca; csr_wdata = mstatus; end
              12'h304: begin mie     = nw & 32'h0000_0800; csr_we = 1; csr_addr_out = ca; csr_wdata = mie;     end
              12'h305: begin mtvec   = nw & 32'hFFFF_FFFC; csr_we = 1; csr_addr_out = ca; csr_wdata = mtvec;   end
              12'h341: begin mepc    = nw & 32'hFFFF_FFFC; csr_we = 1; csr_addr_out = ca; csr_wdata = mepc;    end
              12'h342: begin mcause  = nw;                 csr_we = 1; csr_addr_out = ca; csr_wdata = mcause;  end
              default: ;
            endcase
          end
          if (rd != 0) regs[rd] = old_csr;
          rd_we = 1; rd_wdata = old_csr;
        end
      end
      default: ;
    endcase

    pc = npc;
    next_pc = npc;
`else
    dpi_rv32i_step(
      instr, mem_rdata, irq_level,
      exp_pc, next_pc, rd_we, rd_addr, rd_wdata,
      mem_we, mem_addr, mem_be, mem_wdata,
      csr_we, csr_addr_out, csr_wdata
    );
`endif
  endfunction

  function void take_irq(
    input  int unsigned epc,
    output int unsigned next_pc,
    output int unsigned exp_mcause,
    output int unsigned exp_mepc
  );
`ifdef CORE_NO_DPI
    logic old_mie = mstatus[3];
    mepc       = epc & 32'hFFFF_FFFC;
    mcause     = 32'h8000_000B;
    mstatus[7] = old_mie;
    mstatus[3] = 1'b0;
    pc         = mtvec & 32'hFFFF_FFFC;
    next_pc    = pc;
    exp_mcause = mcause;
    exp_mepc   = mepc;
`else
    dpi_rv32i_take_irq(epc, next_pc, exp_mcause, exp_mepc);
`endif
  endfunction
endclass
