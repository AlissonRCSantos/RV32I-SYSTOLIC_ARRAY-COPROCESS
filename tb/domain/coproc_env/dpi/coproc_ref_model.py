"""Golden model do systolic_coprocessor (C = A x B, INT32, ARRAY_SIZE x ARRAY_SIZE).

Usado de duas formas:
  * via DPI-C (coproc_dpi_wrapper.c embute o interpretador e chama as funcoes abaixo);
  * standalone:  python3 coproc_ref_model.py   (autoteste)

Reducao do acumulador (identica a pe_mac.v):
  ROUND_MODE = 0 : acc >> SHIFT_BITS, truncado em 32 bits (complemento de 2)
  ROUND_MODE = 1 : idem + bit acc[SHIFT_BITS-1] (round-half-up), somente com SHIFT_BITS > 0
"""

MASK32 = 0xFFFFFFFF


def _s32(v):
    v &= MASK32
    return v - (1 << 32) if v & 0x80000000 else v


class CoprocRef:
    def __init__(self):
        self.n = 4
        self.round_mode = 0
        self.shift_bits = 0
        self.reset_op()

    def init(self, array_size, round_mode, shift_bits):
        self.n = int(array_size)
        self.round_mode = int(round_mode)
        self.shift_bits = int(shift_bits)
        self.reset_op()

    def reset_op(self):
        d = self.n * self.n
        self.a = [0] * d
        self.b = [0] * d
        self.c = [0] * d
        self.got_a = [False] * d
        self.got_b = [False] * d
        self.computed = False

    def push_a(self, idx, val):
        self.a[idx] = _s32(val)
        self.got_a[idx] = True

    def push_b(self, idx, val):
        self.b[idx] = _s32(val)
        self.got_b[idx] = True

    def reduce(self, acc):
        sh = self.shift_bits
        res = (acc >> sh) & MASK32          # >> aritmetico em int Python
        if self.round_mode != 0 and sh > 0:
            res = (res + ((acc >> (sh - 1)) & 1)) & MASK32
        return res

    def compute(self):
        """Retorna 0 se OK, 1 se faltaram palavras de A/B."""
        n = self.n
        missing = (not all(self.got_a)) or (not all(self.got_b))
        for i in range(n):
            for j in range(n):
                acc = 0
                for k in range(n):
                    acc += self.a[i * n + k] * self.b[k * n + j]
                self.c[i * n + j] = self.reduce(acc)
        self.computed = True
        return 1 if missing else 0

    def expected(self, idx):
        return _s32(self.c[idx])

    def check_c(self, idx, obs):
        """0 = igual; 1 = divergente; 2 = nao computado / indice invalido."""
        if (not self.computed) or idx < 0 or idx >= self.n * self.n:
            return 2
        return 0 if (obs & MASK32) == self.c[idx] else 1

    def describe(self, idx, obs):
        n = self.n
        return "C[%d][%d] esperado=0x%08x observado=0x%08x" % (
            idx // n, idx % n, self.c[idx], obs & MASK32)


_M = CoprocRef()

# ---- API de modulo (chamada pelo wrapper C) ----
def init(n, rm, sb):      _M.init(n, rm, sb)
def reset_op():           _M.reset_op()
def push_a(i, v):         _M.push_a(i, v)
def push_b(i, v):         _M.push_b(i, v)
def compute():            return _M.compute()
def expected(i):          return _M.expected(i)
def check_c(i, v):        return _M.check_c(i, v)
def describe(i, v):       return _M.describe(i, v)


if __name__ == "__main__":
    import random
    for n in (2, 4, 8):
        for rm, sb in ((0, 0), (0, 5), (1, 5), (1, 0)):
            init(n, rm, sb)
            A = [random.randint(-2**31, 2**31 - 1) for _ in range(n * n)]
            B = [random.randint(-2**31, 2**31 - 1) for _ in range(n * n)]
            for i in range(n * n):
                push_a(i, A[i]); push_b(i, B[i])
            assert compute() == 0
            for i in range(n):
                for j in range(n):
                    acc = sum(A[i*n+k] * B[k*n+j] for k in range(n))
                    r = (acc >> sb) & MASK32
                    if rm and sb:
                        r = (r + ((acc >> (sb - 1)) & 1)) & MASK32
                    assert check_c(i*n+j, r) == 0
                    assert check_c(i*n+j, r ^ 1) == 1
    print("coproc_ref_model: autoteste OK")
