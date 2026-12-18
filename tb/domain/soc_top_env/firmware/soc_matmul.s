# Firmware generico do soc_top_env: C = A x B no coprocessador sistolico.
# Le enderecos e modo de espera (IRQ vs Polling) do bloco de parametros em DMEM:
#   0x0080 : PARAM_MAGIC   (0xCAFE2026)
#   0x0084 : PARAM_ADDR_A  (endereco byte na RAM da matriz A)
#   0x0088 : PARAM_ADDR_B  (endereco byte na RAM da matriz B)
#   0x008C : PARAM_ADDR_C  (endereco byte na RAM da matriz C)
#   0x0090 : PARAM_USE_IRQ (1 = aguarda IRQ + ISR; 0 = polling STATUS.DONE + W1C)
#
# Flags gravados pelo firmware para o monitor/scoreboard:
#   0x0100 : FLAG_MODE_DONE (1 = polling concluiu, 2 = ISR executou)
#   0x0104 : OBS_STATUS     (leitura de STATUS apos limpar DONE; esperado 0)
#   0x0108 : FLAG_END       (0x600D = firmware concluiu)
#   0x010C : OBS_DIM        (DIM_M lido de 0x1000_0014; esperado ARRAY_SIZE)
#
# MMIO do coprocessador (base 0x1000_0000):
#   0x00 CTRL ([0]=START, [1]=IRQ_EN) | 0x04 STATUS ([1]=DONE W1C)
#   0x08 ADDR_A | 0x0C ADDR_B | 0x10 ADDR_C | 0x14 DIM_M

    lui    s0, 0x10000            # s0 = base MMIO (0x1000_0000)
    sw     x0, 0x100(x0)          # zera FLAG_MODE_DONE
    sw     x0, 0x104(x0)          # zera OBS_STATUS
    sw     x0, 0x108(x0)          # zera FLAG_END

    lw     t0, 0x14(s0)           # le DIM_M
    sw     t0, 0x10C(x0)          # registra OBS_DIM

    lw     t0, 0x84(x0)           # PARAM_ADDR_A
    sw     t0, 8(s0)              # ADDR_A
    lw     t0, 0x88(x0)           # PARAM_ADDR_B
    sw     t0, 12(s0)             # ADDR_B
    lw     t0, 0x8C(x0)           # PARAM_ADDR_C
    sw     t0, 16(s0)             # ADDR_C

    lw     t5, 0x90(x0)           # PARAM_USE_IRQ
    beq    t5, x0, mode_poll

    # --- Modo Interrupcao (IRQ_EN = 1) ---
    la     t0, isr
    csrw   mtvec, t0
    li     t0, 0x800              # mie.MEIE = 1
    csrrs  x0, mie, t0
    csrrsi x0, mstatus, 8         # mstatus.MIE = 1
    li     t0, 3                  # CTRL: START = 1, IRQ_EN = 1
    sw     t0, 0(s0)
wait_irq:
    lw     t1, 0x100(x0)
    beq    t1, x0, wait_irq
    j      done_common

    # --- Modo Polling (IRQ_EN = 0) ---
mode_poll:
    li     t0, 1                  # CTRL: START = 1, IRQ_EN = 0
    sw     t0, 0(s0)
wait_poll:
    lw     t1, 4(s0)              # le STATUS
    andi   t2, t1, 2              # bit [1] = DONE
    beq    t2, x0, wait_poll
    li     t4, 2
    sw     t4, 4(s0)              # STATUS W1C: limpa DONE
    li     t4, 1
    sw     t4, 0x100(x0)          # FLAG_MODE_DONE = 1 (polling)

done_common:
    lw     t2, 4(s0)              # STATUS apos limpeza (DONE=0, BUSY=0)
    sw     t2, 0x104(x0)
    li     t3, 0x600D
    sw     t3, 0x108(x0)          # FLAG_END = 0x600D
fim:
    j      fim

isr:
    li     t4, 2
    sw     t4, 4(s0)              # STATUS W1C: limpa DONE, irq_o desce
    li     t4, 2
    sw     t4, 0x100(x0)          # FLAG_MODE_DONE = 2 (ISR)
    mret
