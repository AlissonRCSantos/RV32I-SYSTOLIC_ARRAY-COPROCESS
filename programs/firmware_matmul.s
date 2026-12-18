# Firmware do soc_top: C = A x B no coprocessador, com fim sinalizado por interrupção.
# Mapa (bytes): A = 0x1000, B = 0x2000, C = 0x3000 (row-major, INT32)
#               flags do firmware em 0x0100 (ISR executou), 0x0104 (STATUS após a ISR),
#               0x0108 (0x600D = firmware terminou)
# MMIO do coprocessador (base 0x1000_0000): CTRL 0x00, STATUS 0x04, ADDR_A/B/C 0x08/0x0C/0x10
    lui   s0, 0x10000            # s0 = base MMIO
    sw    x0, 0x100(x0)          # zera os flags
    sw    x0, 0x104(x0)
    sw    x0, 0x108(x0)
    la    t0, isr                # mtvec = rotina de interrupção
    csrw  mtvec, t0
    li    t0, 0x800              # mie.MEIE = 1
    csrrs x0, mie, t0
    csrrsi x0, mstatus, 8        # mstatus.MIE = 1
    li    t0, 0x1000
    sw    t0, 8(s0)              # ADDR_A
    li    t0, 0x2000
    sw    t0, 12(s0)             # ADDR_B
    li    t0, 0x3000
    sw    t0, 16(s0)             # ADDR_C
    li    t0, 3
    sw    t0, 0(s0)              # CTRL: START = 1, IRQ_EN = 1
wait:                            # a CPU só espera: o DMA e a malha fazem o resto
    lw    t1, 0x100(x0)
    beq   t1, x0, wait
    lw    t2, 4(s0)              # STATUS depois da ISR (DONE deve estar limpo)
    sw    t2, 0x104(x0)
    li    t3, 0x600D
    sw    t3, 0x108(x0)          # marca o fim
fim:
    j     fim
isr:                             # usa só t4: não estraga registradores do laço principal
    li    t4, 2
    sw    t4, 4(s0)              # STATUS: limpa DONE (W1C), irq_o desce
    li    t4, 1
    sw    t4, 0x100(x0)          # avisa o laço principal
    mret
