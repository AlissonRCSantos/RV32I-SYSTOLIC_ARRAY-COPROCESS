#!/usr/bin/env python3
"""Gera a memória de dados inicial do soc_top e o resultado esperado (modelo de referência).
Uso: gen_soc_data.py <ARRAY_SIZE> <seed> <dmem.hex> <golden.hex>
A em 0x1000, B em 0x2000 (row-major, INT32). Em 0x3000 fica uma sentinela logo depois de C,
para o teste ver se o DMA escreveu fora da matriz."""
import random, sys
n, seed, dmem, gold = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], sys.argv[4]
rnd = random.Random(seed)
A = [[rnd.randint(-1000, 1000) for _ in range(n)] for _ in range(n)]
B = [[rnd.randint(-1000, 1000) for _ in range(n)] for _ in range(n)]
A[0][0], B[0][0] = -2**31, 1          # extremo de INT32
C = [[sum(A[i][k] * B[k][j] for k in range(n)) & 0xFFFFFFFF for j in range(n)] for i in range(n)]
mem = {}
for i in range(n):
    for j in range(n):
        mem[0x1000 // 4 + i * n + j] = A[i][j] & 0xFFFFFFFF
        mem[0x2000 // 4 + i * n + j] = B[i][j] & 0xFFFFFFFF
mem[0x3000 // 4 + n * n] = 0xDEADBEEF
with open(dmem, "w") as f:
    for a in sorted(mem):
        f.write(f"@{a:x}\n{mem[a]:08x}\n")
with open(gold, "w") as f:
    f.write("".join(f"{C[i][j]:08x}\n" for i in range(n) for j in range(n)))
