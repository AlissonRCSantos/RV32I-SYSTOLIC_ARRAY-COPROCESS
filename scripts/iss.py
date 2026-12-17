#!/usr/bin/env python3
"""Modelo de referencia (golden) RV32I em Python. Executa ate um SW em 0x1000_0008 (fim de teste).
Uso: iss.py prog.hex saida.txt   -> mesmo formato do dump do testbench (x0..x31, m0..m511)"""
import sys
M32=0xffffffff
def sx(v,b): return v-(1<<b) if v>>(b-1)&1 else v
def run(words, maxi=200000):
    imem=words; ram={}; x=[0]*32; pc=0
    def rd(a):
        return ram.get((a&0xffff)>>2,0)
    def wr(a,v,be):
        i=(a&0xffff)>>2; w=ram.get(i,0)
        for b in range(4):
            if be>>b&1: w=(w&~(0xff<<8*b))|(v&(0xff<<8*b))
        ram[i]=w
    for _ in range(maxi):
        ins=imem[pc>>2] if (pc>>2)<len(imem) else 0x13
        op=ins&0x7f; rdn=ins>>7&31; f3=ins>>12&7; r1=ins>>15&31; r2=ins>>20&31; f7=ins>>25
        a=x[r1]; b=x[r2]; npc=(pc+4)&M32; res=None
        immi=sx(ins>>20,12); imms=sx((ins>>25<<5)|(ins>>7&31),12)
        immb=sx((ins>>31<<12)|((ins>>7&1)<<11)|((ins>>25&0x3f)<<5)|((ins>>8&0xf)<<1),13)
        immu=ins&0xfffff000
        immj=sx((ins>>31<<20)|((ins>>12&0xff)<<12)|((ins>>20&1)<<11)|((ins>>21&0x3ff)<<1),21)
        def alu(f3,a,b,alt):
            if f3==0: return (a-b if alt else a+b)&M32
            if f3==1: return (a<<(b&31))&M32
            if f3==2: return int(sx(a,32)<sx(b,32))
            if f3==3: return int(a<b)
            if f3==4: return a^b
            if f3==5: return (sx(a,32)>>(b&31))&M32 if alt else a>>(b&31)
            if f3==6: return a|b
            return a&b
        if op==0x33: res=alu(f3,a,b,f7==0x20)
        elif op==0x13: res=alu(f3,a,immi&M32,(f7==0x20) and f3==5)
        elif op==0x37: res=immu
        elif op==0x17: res=(pc+immu)&M32
        elif op==0x6f: res=npc; npc=(pc+immj)&M32
        elif op==0x67: res=npc; npc=((a+immi)&M32)&~1
        elif op==0x63:
            t={0:a==b,1:a!=b,4:sx(a,32)<sx(b,32),5:sx(a,32)>=sx(b,32),6:a<b,7:a>=b}[f3]
            if t: npc=(pc+immb)&M32
        elif op==0x03:
            ad=(a+immi)&M32; w=rd(ad); o=ad&3
            if f3==0: v=w>>(8*o)&0xff; res=sx(v,8)&M32
            elif f3==1: v=w>>(8*(o&2))&0xffff; res=sx(v,16)&M32
            elif f3==2: res=w
            elif f3==4: res=w>>(8*o)&0xff
            else: res=w>>(8*(o&2))&0xffff
        elif op==0x23:
            ad=(a+imms)&M32
            if ad==0x10000008: break
            if ad>>16==0:
                if f3==0: wr(ad,(b&0xff)<<(8*(ad&3)),1<<(ad&3))
                elif f3==1: wr(ad,(b&0xffff)<<(8*(ad&2)),3<<(ad&2))
                else: wr(ad,b,15)
        if res is not None and rdn!=0: x[rdn]=res&M32
        pc=npc
    return x,ram
if __name__=="__main__":
    words=[int(l,16) for l in open(sys.argv[1]).read().split()]
    x,ram=run(words)
    with open(sys.argv[2],'w') as f:
        for i in range(32): f.write(f"x{i} {x[i]:08x}\n")
        for i in range(512): f.write(f"m{i} {ram.get(i,0):08x}\n")
