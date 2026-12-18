"""Golden model do soc_top (multiplicacao matricial C = A x B em INT32 com ROUND_MODE/SHIFT_BITS).

Usado de duas formas:
  * via DPI-C (soc_dpi_wrapper.c embute o interpretador e chama as funcoes abaixo);
  * standalone:  python3 soc_ref_model.py   (autoteste de regressao do modelo).

Espelha exatamente a aritmetica dos PEs (pe_mac.v):
  - Operandos A[i][k] e B[k][j] com sinal de 32 bits (INT32).
  - Acumulador com sinal (66 bits na malha sistolica).
  - Reducao:
      ROUND_MODE == 0 ou SHIFT_BITS == 0 -> (acc >> SHIFT_BITS) & 0xFFFFFFFF
      ROUND_MODE != 0 e  SHIFT_BITS > 0  -> ((acc >> SHIFT_BITS) + ((acc >> (SHIFT_BITS - 1)) & 1)) & 0xFFFFFFFF
"""

MASK32 = 0xFFFFFFFF
MAX_N = 8


def _to_s32(val: int) -> int:
    v = val & MASK32
    return v - (1 << 32) if (v & 0x80000000) else v


def _to_c_int32(u32: int) -> int:
    return _to_s32(u32)


class SocRefModel:
    def __init__(self):
        self.reset()

    def reset(self) -> int:
        self.mat_a = [0] * (MAX_N * MAX_N)
        self.mat_b = [0] * (MAX_N * MAX_N)
        self.mat_c = [0] * (MAX_N * MAX_N)
        return 0

    def set_a(self, idx: int, val: int) -> int:
        if 0 <= idx < MAX_N * MAX_N:
            self.mat_a[idx] = _to_s32(val)
        return 0

    def set_b(self, idx: int, val: int) -> int:
        if 0 <= idx < MAX_N * MAX_N:
            self.mat_b[idx] = _to_s32(val)
        return 0

    def compute(self, n: int, round_mode: int, shift_bits: int) -> int:
        if n < 1 or n > MAX_N:
            return 1
        self.mat_c = [0] * (MAX_N * MAX_N)
        for i in range(n):
            for j in range(n):
                acc = 0
                for k in range(n):
                    acc += self.mat_a[i * n + k] * self.mat_b[k * n + j]
                if round_mode != 0 and shift_bits > 0:
                    trunc = (acc >> shift_bits) & MASK32
                    half = (acc >> (shift_bits - 1)) & 1
                    res = (trunc + half) & MASK32
                else:
                    res = (acc >> shift_bits) & MASK32 if shift_bits > 0 else (acc & MASK32)
                self.mat_c[i * n + j] = res
        return 0

    def get_c(self, idx: int) -> int:
        if 0 <= idx < MAX_N * MAX_N:
            return _to_c_int32(self.mat_c[idx])
        return 0


_MODEL = SocRefModel()


def reset() -> int:
    return _MODEL.reset()


def set_a(idx: int, val: int) -> int:
    return _MODEL.set_a(idx, val)


def set_b(idx: int, val: int) -> int:
    return _MODEL.set_b(idx, val)


def compute(n: int, round_mode: int, shift_bits: int) -> int:
    return _MODEL.compute(n, round_mode, shift_bits)


def get_c(idx: int) -> int:
    return _MODEL.get_c(idx)


if __name__ == "__main__":
    # Autoteste rapido do modelo Python
    reset()
    # 2x2 identidade x [3, -5; 7, -11]
    for idx, v in enumerate([1, 0, 0, 1]):
        set_a(idx, v)
    for idx, v in enumerate([3, -5, 7, -11]):
        set_b(idx, v)
    assert compute(2, 0, 0) == 0
    assert [get_c(i) for i in range(4)] == [3, -5, 7, -11]

    # Teste extremo INT32 (-2^31 * 1)
    reset()
    set_a(0, -2147483648)
    set_b(0, 1)
    assert compute(2, 0, 0) == 0
    assert (get_c(0) & MASK32) == 0x80000000

    # Teste ROUND_MODE=1, SHIFT_BITS=1 (ex.: 3 * 1 = 3 -> (3>>1) + (3&1) = 1 + 1 = 2)
    reset()
    set_a(0, 3)
    set_b(0, 1)
    assert compute(2, 1, 1) == 0
    assert get_c(0) == 2

    print("PASS: soc_ref_model.py autoteste")
