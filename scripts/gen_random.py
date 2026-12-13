#!/usr/bin/env python3
"""Gera programa aleatorio RV32I (sem CSR). Uso: gen_random.py seed N saida.s"""
import random, sys
seed=int(sys.argv[1]); N=int(sys.argv[2]); rnd=random.Random(seed)
RR=['add','sub','sll','slt','sltu','xor','srl','sra','or','and']
RI=['addi','slti','sltiu','xori','ori','andi']
BR=['beq','bne','blt','bge','bltu','bgeu']
def r(lo=0): return f"x{rnd.randint(lo,15)}"
def rd(): return f"x{rnd.randint(1,15)}" if rnd.random()<.93 else "x0"
L=[]; lab=[0]
L.append("addi x31, x0, 256")
for i in range(1,16): L.append(f"li x{i}, {rnd.choice([0,1,-1,0x7fffffff,-0x80000000,rnd.randint(-2**31,2**31-1),rnd.randint(-100,100)])}")
def simple():
    t=rnd.random()
    if t<.5: return f"{rnd.choice(RR)} {rd()}, {r()}, {r()}"
    if t<.8: return f"{rnd.choice(RI)} {rd()}, {r()}, {rnd.randint(-2048,2047)}"
    if t<.9: return f"{rnd.choice(['slli','srli','srai'])} {rd()}, {r()}, {rnd.randint(0,31)}"
    return f"{rnd.choice(['lui','auipc'])} {rd()}, {rnd.randint(0,0xfffff)}"
for _ in range(N):
    t=rnd.random()
    if t<.45: L.append(simple())
    elif t<.60:
        k=rnd.choice(['lb','lbu','lh','lhu','lw']); o=rnd.randrange(0,256,{'lb':1,'lbu':1,'lh':2,'lhu':2,'lw':4}[k])
        L.append(f"{k} {rd()}, {o}(x31)")
    elif t<.75:
        k=rnd.choice(['sb','sh','sw']); o=rnd.randrange(0,256,{'sb':1,'sh':2,'sw':4}[k])
        L.append(f"{k} {r()}, {o}(x31)")
    elif t<.90:
        lab[0]+=1; l=f"L{lab[0]}"; L.append(f"{rnd.choice(BR)} {r()}, {r()}, {l}")
        for _ in range(rnd.randint(1,3)): L.append(simple())
        L.append(f"{l}:")
    elif t<.95:
        lab[0]+=1; l=f"L{lab[0]}"; L.append(f"jal {rd()}, {l}")
        for _ in range(rnd.randint(1,2)): L.append(simple())
        L.append(f"{l}:")
    else:  # auipc + jalr saltando 1 instrucao
        L.append("auipc x30, 0"); L.append(f"jalr {rd()}, x30, 12"); L.append(simple()); L.append("nop")
L += ["addi x30, x0, 1","lui x29, 0x10000","sw x30, 8(x29)","done: j done"]
open(sys.argv[3],'w').write("\n".join(L)+"\n")
