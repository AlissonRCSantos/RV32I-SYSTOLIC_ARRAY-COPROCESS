"""Golden model do dma_controller (fluxo palavra a palavra)."""
MASK32 = 0xFFFFFFFF


class DmaRef:
    def __init__(self):
        self.reset()

    def reset(self):
        self.active = False
        self.mem0 = self.axi0 = self.length = 0
        self.dir = self.inc = 0
        self.idx = 0
        self.pending = None
        self.err = False
        self.stopped = False
        self.msg = ""

    def configure(self, mem, axi, length, direction, inc):
        self.reset()
        self.active = True
        self.mem0 = mem & MASK32
        self.axi0 = axi & MASK32
        self.length = length & 0xFFFF
        self.dir = 1 if direction else 0
        self.inc = 1 if inc else 0

    def _mem_addr(self):
        return (self.mem0 + 4 * self.idx) & MASK32

    def _axi_addr(self):
        return (self.axi0 + (4 * self.idx if self.inc else 0)) & MASK32

    def _fail(self, code, text):
        self.msg = text
        return code

    def _guard(self, what, want_dir, want_pending):
        if not self.active:
            return self._fail(3, "%s sem operacao configurada" % what)
        if self.stopped:
            return self._fail(3, "%s apos erro AXI/fim da transferencia" % what)
        if self.dir != want_dir:
            return self._fail(3, "%s com DIR=%d" % (what, self.dir))
        if self.idx >= self.length:
            return self._fail(4, "%s alem de XFER_LEN=%d" % (what, self.length))
        if want_pending and self.pending is None:
            return self._fail(3, "%s sem leitura previa da palavra %d" % (what, self.idx))
        if (not want_pending) and self.pending is not None:
            return self._fail(3, "%s antes de concluir a palavra %d" % (what, self.idx))
        return 0

    def mem_read(self, addr, data):
        r = self._guard("leitura da RAM", 0, False)
        if r: return r
        if (addr & MASK32) != self._mem_addr():
            return self._fail(1, "leitura RAM palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._mem_addr()))
        self.pending = data & MASK32
        return 0

    def axi_write(self, addr, data):
        r = self._guard("escrita AXI", 0, True)
        if r: return r
        if (addr & MASK32) != self._axi_addr():
            return self._fail(1, "escrita AXI palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._axi_addr()))
        if (data & MASK32) != self.pending:
            return self._fail(2, "escrita AXI palavra %d: dado=0x%08x esperado(RAM)=0x%08x" % (self.idx, data & MASK32, self.pending))
        self._finish_word()
        return 0

    def axi_read(self, addr, data):
        r = self._guard("leitura AXI", 1, False)
        if r: return r
        if (addr & MASK32) != self._axi_addr():
            return self._fail(1, "leitura AXI palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._axi_addr()))
        if self.stopped:
            return 0
        self.pending = data & MASK32
        return 0

    def mem_write(self, addr, data):
        r = self._guard("escrita na RAM", 1, True)
        if r: return r
        if (addr & MASK32) != self._mem_addr():
            return self._fail(1, "escrita RAM palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._mem_addr()))
        if (data & MASK32) != self.pending:
            return self._fail(2, "escrita RAM palavra %d: dado=0x%08x esperado(AXI)=0x%08x" % (self.idx, data & MASK32, self.pending))
        self._finish_word()
        return 0

    def _finish_word(self):
        self.idx += 1
        self.pending = None
        if self.idx >= self.length:
            self.stopped = True

    def axi_error(self):
        self.err = True
        self.stopped = True

    def axi_write_checked(self, addr, data):
        if self.err and self.active:
            if self.dir != 0: return self._fail(3, "escrita AXI com DIR=1")
            if self.pending is None: return self._fail(3, "escrita AXI sem leitura previa")
            if (addr & MASK32) != self._axi_addr():
                return self._fail(1, "escrita AXI (erro) palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._axi_addr()))
            if (data & MASK32) != self.pending:
                return self._fail(2, "escrita AXI (erro) palavra %d: dado=0x%08x esperado(RAM)=0x%08x" % (self.idx, data & MASK32, self.pending))
            return 0
        return self.axi_write(addr, data)

    def axi_read_checked(self, addr, data):
        if self.err and self.active:
            if self.dir != 1: return self._fail(3, "leitura AXI com DIR=0")
            if (addr & MASK32) != self._axi_addr():
                return self._fail(1, "leitura AXI (erro) palavra %d: addr=0x%08x esperado=0x%08x" % (self.idx, addr & MASK32, self._axi_addr()))
            return 0
        return self.axi_read(addr, data)

    def is_complete(self):
        if not self.active:
            return 0
        return 0 if (self.stopped and (self.err or self.idx >= self.length)) or self.length == 0 else 5

    def count(self):
        return self.idx

    def check_status(self, status, cnt):
        exp = (0b100 if self.err else 0) | 0b010
        if (status & 0b111) != exp:
            return self._fail(6, "STATUS=0x%x esperado=0x%x" % (status & 7, exp))
        if (cnt & MASK32) != self.idx:
            return self._fail(7, "XFER_CNT=%d esperado=%d" % (cnt & MASK32, self.idx))
        return 0


_M = DmaRef()

def reset():                    _M.reset()
def configure(m, a, l, d, i):   _M.configure(m, a, l, d, i)
def step_mem_read(a, d):        return _M.mem_read(a, d)
def step_axi_write(a, d):       return _M.axi_write_checked(a, d)
def step_axi_read(a, d):        return _M.axi_read_checked(a, d)
def step_mem_write(a, d):       return _M.mem_write(a, d)
def axi_error():                _M.axi_error()
def is_complete():              return _M.is_complete()
def count():                    return _M.count()
def check_status(s, c):         return _M.check_status(s, c)
def describe():                 return _M.msg
