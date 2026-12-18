# ==============================================================================
# prog_soc_top_matmul.S
# Teste ponta a ponta do soc_top (RV32I + Zicsr + MFE + DMA + Coprocessador 4x4)
# ==============================================================================

# --- Endereços Reservados do Testbench (Dual-Port RAM) ---
.equ TOHOST_ADDR,       0x0000FFF0
.equ AUX_ISR_CNT_ADDR,  0x0000FFF4
.equ AUX_SUBTEST_ADDR,  0x0000FFF8
.equ STACK_INIT,        0x0000FF00

# --- Endereços das Matrizes e Variáveis na Dual-Port RAM ---
.equ ADDR_A,            0x00000100
.equ ADDR_B,            0x00000200
.equ ADDR_C,            0x00000300
.equ ADDR_EXP,          0x00000400
.equ WORK_BUF_ADDR,     0x00000500
.equ FLAG_ISR_ADDR,     0x00000504

# --- Registradores MMIO do Coprocessador Sistólico ---
.equ COPROC_BASE,       0x10000000
.equ COPROC_CTRL,       0x00        # [0]=START, [1]=IRQ_EN, [2]=SOFT_RST
.equ COPROC_STATUS,     0x04        # [0]=BUSY,  [1]=DONE(W1C), [2]=ERR(W1C)
.equ COPROC_ADDR_A,     0x08
.equ COPROC_ADDR_B,     0x0C
.equ COPROC_ADDR_C,     0x10
.equ COPROC_DIM_M,      0x14

# --- Macros de Controle do Testbench ---
.macro TEST_PASS
    li   t0, TOHOST_ADDR
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b
.endm

.macro TEST_FAIL code
    li   gp, \code
    li   t0, TOHOST_ADDR
    li   t1, ((\code << 1) | 1)
    sw   t1, 0(t0)
1:  j    1b
.endm

.macro STORE_WORD base_reg, offset, imm_val
    li   t1, \imm_val
    sw   t1, \offset(\base_reg)
.endm

# ==============================================================================
# Seção de Código (u_imem, iniciando em 0x0000_0000)
# ==============================================================================
.section .text
.globl _start

_start:
    # 1. Inicialização da pilha e variáveis de controle na RAM
    li   sp, STACK_INIT
    li   t0, AUX_ISR_CNT_ADDR
    sw   zero, 0(t0)
    li   t0, AUX_SUBTEST_ADDR
    sw   zero, 0(t0)
    li   t0, FLAG_ISR_ADDR
    sw   zero, 0(t0)

    # 2. Confere se o hardware foi elaborado com ARRAY_SIZE == 4
    li   t0, COPROC_BASE
    lw   t1, COPROC_DIM_M(t0)
    li   t2, 4
    bne  t1, t2, fail_dim_mismatch

    # 3. Configura interrupção externa em Machine Mode (Zicsr)
    la   t0, isr_handler
    csrw mtvec, t0                  # mtvec = endereço da ISR
    li   t0, 0x800                  # bit[11] = MEIE (Machine External Interrupt Enable)
    csrs mie, t0
    csrsi mstatus, 8                # bit[3]  = MIE (habilita interrupções globais)

    # --------------------------------------------------------------------------
    # 4. Movimentação / Carga da Matriz A -> RAM (0x0000_0100)
    # --------------------------------------------------------------------------
    li   t0, ADDR_A
    # Linha 0: [1, 2, -1, 0]
    STORE_WORD t0,  0,  1
    STORE_WORD t0,  4,  2
    STORE_WORD t0,  8, -1
    STORE_WORD t0, 12,  0
    # Linha 1: [0, -3, 4, 2]
    STORE_WORD t0, 16,  0
    STORE_WORD t0, 20, -3
    STORE_WORD t0, 24,  4
    STORE_WORD t0, 28,  2
    # Linha 2: [5, 0, -2, 1]
    STORE_WORD t0, 32,  5
    STORE_WORD t0, 36,  0
    STORE_WORD t0, 40, -2
    STORE_WORD t0, 44,  1
    # Linha 3: [-1, 3, 2, -4]
    STORE_WORD t0, 48, -1
    STORE_WORD t0, 52,  3
    STORE_WORD t0, 56,  2
    STORE_WORD t0, 60, -4

    # --------------------------------------------------------------------------
    # 5. Movimentação / Carga da Matriz B -> RAM (0x0000_0200)
    # --------------------------------------------------------------------------
    li   t0, ADDR_B
    # Linha 0: [2, 0, -1, 3]
    STORE_WORD t0,  0,  2
    STORE_WORD t0,  4,  0
    STORE_WORD t0,  8, -1
    STORE_WORD t0, 12,  3
    # Linha 1: [-1, 4, 2, 0]
    STORE_WORD t0, 16, -1
    STORE_WORD t0, 20,  4
    STORE_WORD t0, 24,  2
    STORE_WORD t0, 28,  0
    # Linha 2: [3, -2, 1, -1]
    STORE_WORD t0, 32,  3
    STORE_WORD t0, 36, -2
    STORE_WORD t0, 40,  1
    STORE_WORD t0, 44, -1
    # Linha 3: [0, 1, -3, 2]
    STORE_WORD t0, 48,  0
    STORE_WORD t0, 52,  1
    STORE_WORD t0, 56, -3
    STORE_WORD t0, 60,  2

    # --------------------------------------------------------------------------
    # 6. Zera região destino C (0x0000_0300) e carrega Gabarito (0x0000_0400)
    # --------------------------------------------------------------------------
    li   t0, ADDR_C
    li   t1, 16
clear_c_loop:
    sw   zero, 0(t0)
    addi t0, t0, 4
    addi t1, t1, -1
    bnez t1, clear_c_loop

    li   t0, ADDR_EXP
    # Linha 0 esperada: [-3, 10, 2, 4]
    STORE_WORD t0,  0,  -3
    STORE_WORD t0,  4,  10
    STORE_WORD t0,  8,   2
    STORE_WORD t0, 12,   4
    # Linha 1 esperada: [15, -18, -8, 0]
    STORE_WORD t0, 16,  15
    STORE_WORD t0, 20, -18
    STORE_WORD t0, 24,  -8
    STORE_WORD t0, 28,   0
    # Linha 2 esperada: [4, 5, -10, 19]
    STORE_WORD t0, 32,   4
    STORE_WORD t0, 36,   5
    STORE_WORD t0, 40, -10
    STORE_WORD t0, 44,  19
    # Linha 3 esperada: [1, 4, 21, -13]
    STORE_WORD t0, 48,   1
    STORE_WORD t0, 52,   4
    STORE_WORD t0, 56,  21
    STORE_WORD t0, 60, -13

    # --------------------------------------------------------------------------
    # 7. Programa MMIO do Coprocessador e dispara C = A x B (com IRQ_EN = 1)
    # --------------------------------------------------------------------------
    li   t0, COPROC_BASE
    li   t1, ADDR_A
    sw   t1, COPROC_ADDR_A(t0)
    li   t1, ADDR_B
    sw   t1, COPROC_ADDR_B(t0)
    li   t1, ADDR_C
    sw   t1, COPROC_ADDR_C(t0)
    li   t1, 0x3                    # bit[1]=IRQ_EN(1), bit[0]=START(1)
    sw   t1, COPROC_CTRL(t0)

    # --------------------------------------------------------------------------
    # 8. Trabalho concorrente na CPU enquanto DMA + Malha Sistólica operam
    #    (Exercita Dual-Port RAM: Core na Porta A, DMA na Porta B)
    # --------------------------------------------------------------------------
    li   s2, FLAG_ISR_ADDR
    li   s3, WORK_BUF_ADDR
    li   s4, 0
wait_isr_loop:
    addi s4, s4, 1
    sw   s4, 0(s3)                  # escrita contínua na Porta A
    lw   t0, 0(s2)                  # aguarda sinalização da ISR
    beqz t0, wait_isr_loop

    # --------------------------------------------------------------------------
    # 9. Verifica quantidade de interrupções e todos os 16 elementos de C
    # --------------------------------------------------------------------------
    li   t0, AUX_ISR_CNT_ADDR
    lw   t1, 0(t0)
    li   t2, 1
    bne  t1, t2, fail_isr_count

    li   t0, ADDR_C
    li   t1, ADDR_EXP
    li   t2, 0                      # índice do elemento (0..15)
    li   t3, 16
verify_c_loop:
    lw   s0, 0(t0)                  # valor gravado pelo DMA em ADDR_C
    lw   s1, 0(t1)                  # valor esperado em ADDR_EXP
    bne  s0, s1, fail_c_mismatch
    addi t0, t0, 4
    addi t1, t1, 4
    addi t2, t2, 1
    bne  t2, t3, verify_c_loop

    # Todos os 16 elementos e o fluxo de interrupção conferiram!
    TEST_PASS

# ==============================================================================
# Rotina de Tratamento de Interrupção (ISR em mtvec — alinhada em 4 bytes)
# ==============================================================================
.align 2
isr_handler:
    # Salva contexto na pilha
    addi sp, sp, -16
    sw   t0,  0(sp)
    sw   t1,  4(sp)
    sw   t2,  8(sp)

    # Valida mcause == 0x8000_000B (Machine External Interrupt)
    csrr t0, mcause
    li   t1, 0x8000000B
    bne  t0, t1, fail_bad_mcause

    # Valida STATUS do coprocessador (DONE == 1 e ERR == 0)
    li   t0, COPROC_BASE
    lw   t1, COPROC_STATUS(t0)
    andi t2, t1, 0x4                # bit[2] = ERR
    bnez t2, fail_coproc_err
    andi t2, t1, 0x2                # bit[1] = DONE
    beqz t2, fail_coproc_not_done

    # Limpa STATUS.DONE via W1C (deve derrubar irq_w no ciclo seguinte)
    li   t2, 0x2
    sw   t2, COPROC_STATUS(t0)

    # Incrementa contador de ISRs e libera laço principal
    li   t0, AUX_ISR_CNT_ADDR
    lw   t1, 0(t0)
    addi t1, t1, 1
    sw   t1, 0(t0)

    li   t0, FLAG_ISR_ADDR
    li   t1, 1
    sw   t1, 0(t0)

    # Restaura contexto e retorna ao PC salvo em mepc
    lw   t0,  0(sp)
    lw   t1,  4(sp)
    lw   t2,  8(sp)
    addi sp, sp, 16
    mret

# ==============================================================================
# Rótulos de Falha (gravam código de erro em gp e TOHOST_ADDR)
# ==============================================================================
fail_dim_mismatch:
    TEST_FAIL 1
fail_bad_mcause:
    TEST_FAIL 2
fail_coproc_err:
    TEST_FAIL 3
fail_coproc_not_done:
    TEST_FAIL 4
fail_isr_count:
    TEST_FAIL 5
fail_c_mismatch:
    li   t0, AUX_SUBTEST_ADDR
    sw   t2, 0(t0)                  # registra qual índice (0..15) divergiu
    TEST_FAIL 6