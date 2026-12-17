# Teste de CSR + interrupcao externa (rodar com +IRQ_AT=<n> +IRQ_GAP=100 +IRQ_N=3 [+STALL=pct])
# Falhas escrevem codigo != 1 em 0x1000_0008. Sucesso escreve 1.
    lui  x29, 0x10000            # base MMIO
    addi x31, x0, 256            # base de dados
    # ---- 1. leitura/escrita de CSRs
    li   x1, 0x400
    csrw mtvec, x1
    csrr x2, mtvec
    bne  x2, x1, f10
    li   x1, 0x1237              # mepc: bits [1:0] sao descartados
    csrw mepc, x1
    csrr x2, mepc
    li   x3, 0x1234
    bne  x2, x3, f11
    li   x4, 0x55
    csrrw x5, mcause, x4         # rd = valor antigo (0)
    bne  x5, x0, f12
    csrr x5, mcause
    bne  x5, x4, f13
    csrrs x5, mcause, x0         # rs1=x0: nao escreve
    csrr  x6, mcause
    bne  x6, x4, f14
    csrrwi x0, mcause, 21
    csrr x5, mcause
    li   x6, 21
    bne  x5, x6, f15
    csrrsi x0, mcause, 10        # 21 | 10 = 31
    csrr x5, mcause
    li   x6, 31
    bne  x5, x6, f16
    csrr x5, 0x7c0               # CSR inexistente le 0
    bne  x5, x0, f17
    # ---- 2. interrupcao presente (IRQ_AT cedo) mas desabilitada: nao pode ser tomada
    la   x1, handler
    csrw mtvec, x1
    csrr x5, mip                 # MEIP deve espelhar irq_i (pode ser 0 ou 0x800)
    addi x20, x0, 0
    nop
    nop
    nop
    bne  x20, x0, f20
    csrrsi x0, mstatus, 8        # MIE=1, mas mie.MEIE=0 -> ainda nao pode disparar
    nop
    nop
    nop
    nop
    bne  x20, x0, f21
    # ---- 3. habilita MEIE e roda laco longo que precisa ser transparente a interrupcoes
    li   x1, 0x800
    csrrs x0, mie, x1
    addi x5, x0, 1
    addi x7, x0, 0
    addi x10, x0, 0
    li   x8, 301
    sw   x0, 16(x31)
loop:
    sw   x7, 0(x31)
    lw   x9, 0(x31)
    add  x7, x9, x5              # load-use
    addi x5, x5, 1
    addi x10, x10, 2
    lw   x11, 16(x31)
    addi x11, x11, 3
    sw   x11, 16(x31)
    sb   x5, 8(x31)
    bne  x5, x8, loop
    csrr x12, mstatus            # apos os MRET: MIE=1 e MPIE=1 -> 0x88
    li   x13, 0x88
    csrw mstatus, x0             # desabilita
    bne  x12, x13, f30
    li   x13, 45150              # soma 1..300
    bne  x7, x13, f31
    li   x13, 600
    bne  x10, x13, f32
    lw   x11, 16(x31)
    li   x13, 900
    bne  x11, x13, f33
    li   x13, 3
    bne  x20, x13, f34           # exatamente 3 interrupcoes tratadas
    addi x30, x0, 1
    j    report
f10: addi x30, x0, 10
     j report
f11: addi x30, x0, 11
     j report
f12: addi x30, x0, 12
     j report
f13: addi x30, x0, 13
     j report
f14: addi x30, x0, 14
     j report
f15: addi x30, x0, 15
     j report
f16: addi x30, x0, 16
     j report
f17: addi x30, x0, 17
     j report
f20: addi x30, x0, 20
     j report
f21: addi x30, x0, 21
     j report
f30: addi x30, x0, 30
     j report
f31: addi x30, x0, 31
     j report
f32: addi x30, x0, 32
     j report
f33: addi x30, x0, 33
     j report
f34: addi x30, x0, 34
     j report
f40: addi x30, x0, 40
     j report
f41: addi x30, x0, 41
     j report
report:
    sw   x30, 8(x29)
end: j end
# ---------------------------------------------------------------- ISR
handler:
    csrr x28, mcause
    li   x27, 0x8000000B
    bne  x28, x27, f40
    csrr x28, mstatus            # na ISR: MIE=0, MPIE=1 -> 0x80
    li   x27, 0x80
    bne  x28, x27, f41
    sw   x0, 4(x29)              # limpa a interrupcao no periferico
    addi x20, x20, 1
    mret
