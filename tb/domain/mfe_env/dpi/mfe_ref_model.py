"""Golden model do subsistema memory_front_end (memory_decoder + bus_arbiter + RAM 64 KB + MMIO).

Usado de duas formas:
  * via DPI-C (mfe_dpi_wrapper.c embute o interpretador e chama as funcoes abaixo);
  * standalone:  python3 mfe_ref_model.py   (autoteste de regressao do modelo).

Espelha exatamente:
  - memory_decoder.v : 0x0000_0000..0000_FFFF -> RAM (0)
                       0x1000_0000..1000_00FF -> COPROC_MMIO (1)
                       demais                 -> OUT_OF_MAP (2)
  - bus_arbiter.v    : core_ready_obs == 0 sse escrita simultanea Core+DMA na mesma palavra addr[15:2];
                       dma_ready_obs sempre == 1.
  - dual_port_ram.v  : 16384 palavras x 32 bits (64 KB), byte-enable por lane.
  - coproc MMIO      : 64 registradores x 32 bits (offsets 0x00..0xFC), byte-enable por lane.
"""

MASK32 = 0xFFFFFFFF
RAM_WORDS = 16384
MMIO_WORDS = 64

REG_RAM = 0
REG_COPROC_MMIO = 1
REG_OUT_OF_MAP = 2


def _apply_be(cur: int, wdata: int, be: int) -> int:
    out = cur & MASK32
    wdata &= MASK32
    for lane in range(4):
        if (be >> lane) & 1:
            mask = 0xFF << (8 * lane)
            out = (out & ~mask) | (wdata & mask)
    return out & MASK32


class MfeRefModel:
    def __init__(self):
        self.reset()

    def reset(self):
        self.ram = [0] * RAM_WORDS
        self.mmio = [0] * MMIO_WORDS
        return 0

    def decode_addr(self, addr: int) -> int:
        a = addr & MASK32
        if (a >> 16) == 0x0000:
            return REG_RAM
        if (a >> 8) == 0x100000:
            return REG_COPROC_MMIO
        return REG_OUT_OF_MAP

    def check_arbiter(
        self,
        core_req: int,
        core_we: int,
        core_addr: int,
        dma_req: int,
        dma_we: int,
        dma_addr: int,
        core_ready_obs: int,
        dma_ready_obs: int,
    ) -> int:
        """Retorna 0=OK, 1=dma_ready!=1, 2=core_ready incorreto (falha de prioridade/stall)."""
        if (dma_ready_obs & 1) != 1:
            return 1
        core_word = (core_addr >> 2) & (RAM_WORDS - 1)
        dma_word = (dma_addr >> 2) & (RAM_WORDS - 1)
        write_conflict = bool(core_req and core_we and dma_req and dma_we and (core_word == dma_word))
        exp_core_ready = 0 if write_conflict else 1
        if (core_ready_obs & 1) != exp_core_ready:
            return 2
        return 0

    def mem_write(self, port: int, addr: int, be: int, wdata: int) -> int:
        idx = (addr >> 2) & (RAM_WORDS - 1)
        self.ram[idx] = _apply_be(self.ram[idx], wdata, be)
        return 0

    def mem_read(self, port: int, addr: int, rdata_obs: int) -> int:
        idx = (addr >> 2) & (RAM_WORDS - 1)
        exp = self.ram[idx] & MASK32
        return 0 if (rdata_obs & MASK32) == exp else 1

    def mem_peek(self, addr: int) -> int:
        idx = (addr >> 2) & (RAM_WORDS - 1)
        v = self.ram[idx] & MASK32
        return v - (1 << 32) if (v & 0x80000000) else v

    def check_coproc_mmio(self, we: int, addr: int, be: int, wdata: int, rdata_obs: int) -> int:
        idx = (addr >> 2) & (MMIO_WORDS - 1)
        if we:
            self.mmio[idx] = _apply_be(self.mmio[idx], wdata, be)
            return 0
        exp = self.mmio[idx] & MASK32
        return 0 if (rdata_obs & MASK32) == exp else 1

    def mmio_peek(self, addr: int) -> int:
        idx = (addr >> 2) & (MMIO_WORDS - 1)
        v = self.mmio[idx] & MASK32
        return v - (1 << 32) if (v & 0x80000000) else v


_M = MfeRefModel()


def reset():
    return _M.reset()


def decode_addr(addr):
    return _M.decode_addr(addr)


def check_arbiter(core_req, core_we, core_addr, dma_req, dma_we, dma_addr, core_ready_obs, dma_ready_obs):
    return _M.check_arbiter(core_req, core_we, core_addr, dma_req, dma_we, dma_addr, core_ready_obs, dma_ready_obs)


def mem_write(port, addr, be, wdata):
    return _M.mem_write(port, addr, be, wdata)


def mem_read(port, addr, rdata_obs):
    return _M.mem_read(port, addr, rdata_obs)


def mem_peek(addr):
    return _M.mem_peek(addr)


def check_coproc_mmio(we, addr, be, wdata, rdata_obs):
    return _M.check_coproc_mmio(we, addr, be, wdata, rdata_obs)


def mmio_peek(addr):
    return _M.mmio_peek(addr)


if __name__ == "__main__":
    reset()
    # 1. Decoder boundaries
    assert decode_addr(0x00000000) == REG_RAM
    assert decode_addr(0x0000FFFC) == REG_RAM
    assert decode_addr(0x00010000) == REG_OUT_OF_MAP
    assert decode_addr(0x0FFFFFFC) == REG_OUT_OF_MAP
    assert decode_addr(0x10000000) == REG_COPROC_MMIO
    assert decode_addr(0x100000FC) == REG_COPROC_MMIO
    assert decode_addr(0x10000100) == REG_OUT_OF_MAP
    assert decode_addr(0xFFFFFFFC) == REG_OUT_OF_MAP

    # 2. Arbiter rules
    assert check_arbiter(1, 1, 0x0100, 1, 1, 0x0103, 0, 1) == 0  # same word -> stall core
    assert check_arbiter(1, 1, 0x0100, 1, 1, 0x0100, 1, 1) == 2  # missed stall -> error
    assert check_arbiter(1, 1, 0x0100, 1, 1, 0x0104, 1, 1) == 0  # diff word -> parallel
    assert check_arbiter(1, 0, 0x0100, 1, 1, 0x0100, 1, 1) == 0  # core RD + dma WR -> no arb stall
    assert check_arbiter(1, 1, 0x0100, 1, 0, 0x0100, 1, 1) == 0  # core WR + dma RD -> no arb stall
    assert check_arbiter(1, 0, 0x0100, 1, 0, 0x0100, 1, 1) == 0  # RD + RD -> no arb stall

    # 3. RAM byte-enable & DMA->Core precedence
    mem_write(1, 0x0200, 0xF, 0x11223344)
    assert mem_read(0, 0x0200, 0x11223344) == 0
    mem_write(0, 0x0200, 0x2, 0xAABBCCDD)
    assert mem_read(0, 0x0200, 0x1122CC44) == 0
    assert mem_read(0, 0x0200, 0x11223344) == 1

    # 4. Coproc MMIO mirror
    assert check_coproc_mmio(1, 0x10, 0xF, 0xCAFEBABE, 0) == 0
    assert check_coproc_mmio(1, 0x10, 0x3, 0x00001234, 0) == 0
    assert check_coproc_mmio(0, 0x10, 0xF, 0, 0xCAFE1234) == 0
    assert check_coproc_mmio(0, 0x10, 0xF, 0, 0xCAFEBABE) == 1
    print("mfe_ref_model.py: autoteste PASS")
