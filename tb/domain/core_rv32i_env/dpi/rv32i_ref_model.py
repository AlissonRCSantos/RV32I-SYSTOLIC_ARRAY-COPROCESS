"""Golden model ISS RV32I + Zicsr + Machine Mode para o core_rv32i_env.

Usado de duas formas:
  * via DPI-C (rv32i_dpi_wrapper.c embute o interpretador e chama as funcoes abaixo);
  * standalone:  python3 rv32i_ref_model.py   (autoteste dos opcodes, CSRs, LSU e trap).

Espelha exatamente a microarquitetura RTL em rtl/core_rv32i/:
  - control_unit.v : RV32I + CSRRW/CSRRS/CSRRWI/CSRRSI + MRET (demais -> NOP)
  - lsu.v          : replicacao de wdata em SB/SH ({4{b}}, {2{h}}) e extracao de Load
  - csr_unit.v     : mascaras exatas em mstatus ([7]=MPIE,[3]=MIE), mie ([11]=MEIE),
                     mtvec/mepc (bits [1:0]=0), mcause (32b) e mip ([11]=irq RO).
"""

MASK32 = 0xFFFFFFFF


def u32(val: int) -> int:
    return val & MASK32


def s32(val: int) -> int:
    val &= MASK32
    return val - 0x100000000 if (val & 0x80000000) else val


def sext(val: int, bits: int) -> int:
    mask = (1 << bits) - 1
    sign = 1 << (bits - 1)
    val &= mask
    return (val ^ sign) - sign


class RV32IModel:
    CSR_MSTATUS = 0x300
    CSR_MIE     = 0x304
    CSR_MTVEC   = 0x305
    CSR_MEPC    = 0x341
    CSR_MCAUSE  = 0x342
    CSR_MIP     = 0x344

    def __init__(self):
        self.reset()

    def reset(self) -> int:
        self.pc = 0x00000000
        self.regs = [0] * 32
        self.csrs = {
            self.CSR_MSTATUS: 0x00000000,
            self.CSR_MIE:     0x00000000,
            self.CSR_MTVEC:   0x00000000,
            self.CSR_MEPC:    0x00000000,
            self.CSR_MCAUSE:  0x00000000,
            self.CSR_MIP:     0x00000000,
        }
        return 0

    def _set_reg(self, rd: int, val: int) -> None:
        if rd != 0:
            self.regs[rd] = u32(val)

    @staticmethod
    def _imm_i(ins: int) -> int:
        return sext((ins >> 20) & 0xFFF, 12)

    @staticmethod
    def _imm_s(ins: int) -> int:
        return sext(((ins >> 25) << 5) | ((ins >> 7) & 0x1F), 12)

    @staticmethod
    def _imm_b(ins: int) -> int:
        raw = (
            (((ins >> 31) & 0x1) << 12)
            | (((ins >> 7) & 0x1) << 11)
            | (((ins >> 25) & 0x3F) << 5)
            | (((ins >> 8) & 0xF) << 1)
        )
        return sext(raw, 13)

    @staticmethod
    def _imm_u(ins: int) -> int:
        return u32(ins & 0xFFFFF000)

    @staticmethod
    def _imm_j(ins: int) -> int:
        raw = (
            (((ins >> 31) & 0x1) << 20)
            | (((ins >> 12) & 0xFF) << 12)
            | (((ins >> 20) & 0x1) << 11)
            | (((ins >> 21) & 0x3FF) << 1)
        )
        return sext(raw, 21)

    @staticmethod
    def _exec_alu(funct3: int, alt: bool, a: int, b: int) -> int:
        a_u, b_u = u32(a), u32(b)
        if funct3 == 0:
            return u32(a_u - b_u) if alt else u32(a_u + b_u)
        if funct3 == 1:
            return u32(a_u << (b_u & 31))
        if funct3 == 2:
            return 1 if s32(a_u) < s32(b_u) else 0
        if funct3 == 3:
            return 1 if a_u < b_u else 0
        if funct3 == 4:
            return u32(a_u ^ b_u)
        if funct3 == 5:
            return u32(s32(a_u) >> (b_u & 31)) if alt else u32(a_u >> (b_u & 31))
        if funct3 == 6:
            return u32(a_u | b_u)
        return u32(a_u & b_u)

    def _mask_csr_write(self, csr_addr: int, wval: int) -> int:
        w = u32(wval)
        if csr_addr == self.CSR_MSTATUS:
            return w & 0x00000088  # [7]=MPIE, [3]=MIE
        if csr_addr == self.CSR_MIE:
            return w & 0x00000800  # [11]=MEIE
        if csr_addr in (self.CSR_MTVEC, self.CSR_MEPC):
            return w & 0xFFFFFFFC
        if csr_addr == self.CSR_MCAUSE:
            return w
        return 0

    def take_irq(self, epc: int) -> tuple:
        self.csrs[self.CSR_MEPC] = u32(epc) & 0xFFFFFFFC
        self.csrs[self.CSR_MCAUSE] = 0x8000000B
        mstatus = self.csrs[self.CSR_MSTATUS]
        old_mie = (mstatus >> 3) & 1
        mstatus = (mstatus & ~((1 << 7) | (1 << 3))) | (old_mie << 7)
        self.csrs[self.CSR_MSTATUS] = u32(mstatus)
        self.pc = u32(self.csrs[self.CSR_MTVEC] & 0xFFFFFFFC)
        return (self.pc, self.csrs[self.CSR_MCAUSE], self.csrs[self.CSR_MEPC])

    def step(self, instr: int, mem_rdata: int, irq_level: int) -> tuple:
        """Executa 1 instrucao aposentada em WB e retorna tupla escalar (12 ints)."""
        instr = u32(instr)
        mem_rdata = u32(mem_rdata)
        if irq_level & 1:
            self.csrs[self.CSR_MIP] |= (1 << 11)
        else:
            self.csrs[self.CSR_MIP] &= ~(1 << 11)

        opcode = instr & 0x7F
        rd     = (instr >> 7) & 0x1F
        funct3 = (instr >> 12) & 0x7
        rs1    = (instr >> 15) & 0x1F
        rs2    = (instr >> 20) & 0x1F
        funct7 = (instr >> 25) & 0x7F

        v1, v2 = self.regs[rs1], self.regs[rs2]
        cur_pc = self.pc
        next_pc = u32(cur_pc + 4)

        rd_we, rd_wdata = 0, 0
        mem_we, mem_addr, mem_be, mem_wdata = 0, 0, 0, 0
        csr_we, csr_addr_out, csr_wdata = 0, 0, 0

        if opcode == 0x33:  # R-type
            res = self._exec_alu(funct3, funct7 == 0x20, v1, v2)
            self._set_reg(rd, res)
            rd_we, rd_wdata = 1, res

        elif opcode == 0x13:  # I-type ALU
            immi = u32(self._imm_i(instr))
            alt = (funct7 == 0x20) and (funct3 == 5)
            res = self._exec_alu(funct3, alt, v1, immi)
            self._set_reg(rd, res)
            rd_we, rd_wdata = 1, res

        elif opcode == 0x03:  # LOAD (espelha lsu.v)
            addr = u32(v1 + self._imm_i(instr))
            off = addr & 0x3
            b = (mem_rdata >> (8 * off)) & 0xFF
            h = (mem_rdata >> 16) & 0xFFFF if (off & 2) else (mem_rdata & 0xFFFF)
            if funct3 == 0:    res = u32(sext(b, 8))
            elif funct3 == 1:  res = u32(sext(h, 16))
            elif funct3 == 4:  res = b
            elif funct3 == 5:  res = h
            else:              res = mem_rdata
            self._set_reg(rd, res)
            rd_we, rd_wdata, mem_addr = 1, res, addr

        elif opcode == 0x23:  # STORE (espelha lsu.v)
            addr = u32(v1 + self._imm_s(instr))
            off = addr & 0x3
            f2 = funct3 & 0x3
            if f2 == 0:  # SB
                be = 1 << off
                byte_v = v2 & 0xFF
                wd = (byte_v << 24) | (byte_v << 16) | (byte_v << 8) | byte_v
            elif f2 == 1:  # SH
                be = 0xC if (off & 2) else 0x3
                half_v = v2 & 0xFFFF
                wd = (half_v << 16) | half_v
            else:  # SW
                be = 0xF
                wd = v2
            mem_we, mem_addr, mem_be, mem_wdata = 1, addr, be, u32(wd)

        elif opcode == 0x63:  # BRANCH
            take = {
                0: v1 == v2,
                1: v1 != v2,
                4: s32(v1) < s32(v2),
                5: s32(v1) >= s32(v2),
                6: v1 < v2,
                7: v1 >= v2,
            }.get(funct3, False)
            if take:
                next_pc = u32(cur_pc + self._imm_b(instr))

        elif opcode == 0x37:  # LUI
            res = self._imm_u(instr)
            self._set_reg(rd, res)
            rd_we, rd_wdata = 1, res

        elif opcode == 0x17:  # AUIPC
            res = u32(cur_pc + self._imm_u(instr))
            self._set_reg(rd, res)
            rd_we, rd_wdata = 1, res

        elif opcode == 0x6F:  # JAL
            self._set_reg(rd, next_pc)
            rd_we, rd_wdata = 1, next_pc
            next_pc = u32(cur_pc + self._imm_j(instr))

        elif opcode == 0x67:  # JALR
            ret_pc = next_pc
            next_pc = u32(v1 + self._imm_i(instr)) & 0xFFFFFFFE
            self._set_reg(rd, ret_pc)
            rd_we, rd_wdata = 1, ret_pc

        elif opcode == 0x73:  # SYSTEM (Zicsr / MRET)
            if funct3 == 0:
                if (instr >> 20) == 0x302:  # MRET
                    mstatus = self.csrs[self.CSR_MSTATUS]
                    mpie = (mstatus >> 7) & 1
                    mstatus = (mstatus & ~(1 << 3)) | (mpie << 3) | (1 << 7)
                    self.csrs[self.CSR_MSTATUS] = u32(mstatus)
                    next_pc = self.csrs[self.CSR_MEPC]
            elif funct3 in (1, 2, 5, 6):
                csr_addr = (instr >> 20) & 0xFFF
                src = rs1 if (funct3 & 0x4) else v1
                old_val = self.csrs.get(csr_addr, 0)
                if (funct3 & 0x3) == 1:
                    new_val = src
                    do_write = True
                else:
                    new_val = old_val | src
                    do_write = (rs1 != 0)
                if do_write and csr_addr in self.csrs and csr_addr != self.CSR_MIP:
                    masked = self._mask_csr_write(csr_addr, new_val)
                    self.csrs[csr_addr] = masked
                    csr_we, csr_addr_out, csr_wdata = 1, csr_addr, masked
                self._set_reg(rd, old_val)
                rd_we, rd_wdata = 1, old_val

        self.pc = next_pc
        return (
            cur_pc, next_pc, rd_we, rd, rd_wdata,
            mem_we, mem_addr, mem_be, mem_wdata,
            csr_we, csr_addr_out, csr_wdata,
        )


_MODEL = RV32IModel()


def reset() -> int:
    return _MODEL.reset()


def step(instr: int, mem_rdata: int, irq_level: int) -> tuple:
    return _MODEL.step(instr, mem_rdata, irq_level)


def take_irq(epc: int) -> tuple:
    return _MODEL.take_irq(epc)


def get_csr(addr: int) -> int:
    return _MODEL.csrs.get(addr & 0xFFF, 0)


if __name__ == "__main__":
    reset()
    # ADDI x1, x0, -5
    r = step(0xFFB00093, 0, 0)
    assert r[:5] == (0, 4, 1, 1, 0xFFFFFFFB)
    # SRAI x2, x1, 1 -> -3 (0xFFFFFFFD)
    r = step(0x4010D113, 0, 0)
    assert r[:5] == (4, 8, 1, 2, 0xFFFFFFFD)
    # SB x1, 1(x0) -> off=1, be=2, wd=0xFBFBFBFB
    r = step(0x001000A3, 0, 0)
    assert r[5:9] == (1, 1, 2, 0xFBFBFBFB)
    # CSRRWI x0, mtvec(0x305), 4 -> mtvec=4; depois trap + MRET
    r = step(0x30525073, 0, 0)
    assert r[9:12] == (1, 0x305, 4)
    assert take_irq(0x00000010) == (4, 0x8000000B, 0x00000010)
    assert step(0x30200073, 0, 0)[1] == 0x00000010
    print("PASS: rv32i_ref_model.py autoteste")
