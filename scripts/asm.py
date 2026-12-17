#!/usr/bin/env python3
"""Mini-assembler RV32I + Zicsr (CSRRW/CSRRS/CSRRWI/CSRRSI) + MRET. Gera .hex (1 palavra/linha)."""
import re, sys
R={f"x{i}":i for i in range(32)}
ABI="zero ra sp gp tp t0 t1 t2 s0 s1 a0 a1 a2 a3 a4 a5 a6 a7 s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 t3 t4 t5 t6".split()
R.update({n:i for i,n in enumerate(ABI)}); R["fp"]=8
CSR={"mstatus":0x300,"mie":0x304,"mtvec":0x305,"mepc":0x341,"mcause":0x342,"mip":0x344}
def reg(s): return R[s.strip()]
def num(s,labels=None,pc=0,rel=False):
    s=s.strip()
    if labels and s in labels: return labels[s]-pc if rel else labels[s]
    return int(s,0)
RT={'add':(0,0),'sub':(0,0x20),'sll':(1,0),'slt':(2,0),'sltu':(3,0),'xor':(4,0),'srl':(5,0),'sra':(5,0x20),'or':(6,0),'and':(7,0)}
IT={'addi':0,'slti':2,'sltiu':3,'xori':4,'ori':6,'andi':7}
SH={'slli':(1,0),'srli':(5,0),'srai':(5,0x20)}
LD={'lb':0,'lh':1,'lw':2,'lbu':4,'lhu':5}
ST={'sb':0,'sh':1,'sw':2}
BR={'beq':0,'bne':1,'blt':4,'bge':5,'bltu':6,'bgeu':7}
CS={'csrrw':1,'csrrs':2,'csrrwi':5,'csrrsi':6}
def enc_i(op,rd,f3,rs1,imm): return ((imm&0xfff)<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op
def assemble(text):
    lines=[]
    for l in text.splitlines():
        l=l.split('#')[0].split('//')[0].strip()
        if not l: continue
        while ':' in l:
            lab,l=l.split(':',1); lines.append(('L',lab.strip())); l=l.strip()
        if l: lines.append(('I',l))
    labels={}; pc=0; ins=[]
    for k,v in lines:
        if k=='L': labels[v]=pc
        else:
            m=v.split(None,1); op=m[0].lower(); args=[a.strip() for a in m[1].split(',')] if len(m)>1 else []
            if op=='.word': ins.append((pc,op,args)); pc+=4; continue
            if op=='li':
                val=int(args[1],0)&0xffffffff
                sv=val-(1<<32) if val>>31 else val
                if -2048<=sv<2048: ins.append((pc,'addi',[args[0],'x0',str(sv)])); pc+=4
                else:
                    lo=((val&0xfff)^0x800)-0x800; hi=((val-lo)>>12)&0xfffff
                    ins.append((pc,'lui',[args[0],str(hi)])); pc+=4
                    ins.append((pc,'addi',[args[0],args[0],str(lo)])); pc+=4
                continue
            if op=='la': ins.append((pc,'la',args)); pc+=8; continue
            if op=='nop': op,args='addi',['x0','x0','0']
            elif op=='mv': op,args='addi',[args[0],args[1],'0']
            elif op=='j': op,args='jal',['x0',args[0]]
            elif op=='ret': op,args='jalr',['x0','x1','0']
            elif op=='csrw': op,args='csrrw',['x0',args[0],args[1]]
            elif op=='csrr': op,args='csrrs',[args[0],args[1],'x0']
            elif op=='csrwi': op,args='csrrwi',['x0',args[0],args[1]]
            ins.append((pc,op,args)); pc+=4
    out=[]
    for pc,op,a in ins:
        if op=='.word': out.append(int(a[0],0)&0xffffffff); continue
        if op=='la':
            off=labels[a[1]]-pc; hi=((off+0x800)>>12)&0xfffff; lo=off-(((off+0x800)>>12)<<12)
            out.append(((hi<<12)|(reg(a[0])<<7)|0x17)&0xffffffff)
            out.append(enc_i(0x13,reg(a[0]),0,reg(a[0]),lo)&0xffffffff); continue
        if op in RT: f3,f7=RT[op]; w=(f7<<25)|(reg(a[2])<<20)|(reg(a[1])<<15)|(f3<<12)|(reg(a[0])<<7)|0x33
        elif op in IT: w=enc_i(0x13,reg(a[0]),IT[op],reg(a[1]),num(a[2],labels))
        elif op in SH: f3,f7=SH[op]; w=enc_i(0x13,reg(a[0]),f3,reg(a[1]),(f7<<5)|(num(a[2])&31))
        elif op in LD:
            m=re.match(r'(.*)\((.*)\)',a[1]); w=enc_i(0x03,reg(a[0]),LD[op],reg(m.group(2)),num(m.group(1) or '0',labels))
        elif op in ST:
            m=re.match(r'(.*)\((.*)\)',a[1]); imm=num(m.group(1) or '0',labels)&0xfff
            w=((imm>>5)<<25)|(reg(a[0])<<20)|(reg(m.group(2))<<15)|(ST[op]<<12)|((imm&31)<<7)|0x23
        elif op in BR:
            o=num(a[2],labels,pc,True)&0x1fff
            w=((o>>12&1)<<31)|((o>>5&0x3f)<<25)|(reg(a[1])<<20)|(reg(a[0])<<15)|(BR[op]<<12)|((o>>1&0xf)<<8)|((o>>11&1)<<7)|0x63
        elif op=='jal':
            o=num(a[1],labels,pc,True)&0x1fffff
            w=((o>>20&1)<<31)|((o>>1&0x3ff)<<21)|((o>>11&1)<<20)|((o>>12&0xff)<<12)|(reg(a[0])<<7)|0x6f
        elif op=='jalr': w=enc_i(0x67,reg(a[0]),0,reg(a[1]),num(a[2],labels))
        elif op=='lui': w=((num(a[1])&0xfffff)<<12)|(reg(a[0])<<7)|0x37
        elif op=='auipc': w=((num(a[1])&0xfffff)<<12)|(reg(a[0])<<7)|0x17
        elif op in CS:
            c=CSR[a[1].lower()] if a[1].lower() in CSR else int(a[1],0)
            src=int(a[2],0) if op.endswith('i') else reg(a[2])
            w=enc_i(0x73,reg(a[0]),CS[op],src,c)
        elif op=='mret': w=0x30200073
        else: raise SystemExit(f"op desconhecida: {op}")
        out.append(w&0xffffffff)
    return out
if __name__=="__main__":
    ws=assemble(open(sys.argv[1]).read())
    open(sys.argv[2],'w').write('\n'.join(f"{w:08x}" for w in ws)+'\n')
