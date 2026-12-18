# `soc_top_env` — Verificação TLM+UVM do Top-Level `soc_top`

Ambiente UVM 1.2 (SystemVerilog + Golden Model Python via DPI-C) que verifica o **SoC completo (`soc_top`)** — integrando `core_rv32i`, `imem`, `memory_front_end` (`memory_decoder` + `bus_arbiter` + `dma_controller`), `dual_port_ram` e `systolic_coprocessor` (`2×2`, `4×4`, `8×8`).

Adota a **Alternativa A (Carga das memórias por backdoor) + Firmware Genérico (`firmware/soc_matmul.s`)** definida na especificação SD242: o driver mantém `rst_n_i = 0`, carrega o firmware em `u_imem` e escreve o bloco de parâmetros (`0x0080..0x0090`) e as matrizes $A$ e $B$ em `u_dmem`, liberando o reset para que a própria CPU RV32I configure o coprocessador (sem *force* nem escrita *backdoor* em registradores internos). Um monitor de barramento passivo (`soc_bus_agent`) confere a autonomia do DMA após o `START` e mede a latência real em ciclos.

## Estrutura de Arquivos

```text
tb/domain/soc_top_env/
├── README.md
├── agents/
│   ├── soc_mem_agent/           # Agente ativo: soc_op_item, cfg, sqr, drv, mon (passivo), seq_lib, if, pkg
│   └── soc_bus_agent/           # Agente passivo (bônus): monitor de barramento (autonomia DMA, addr_err, IRQ, latência)
├── dpi/
│   ├── soc_ref_model.py         # Golden Model em Python (C = A x B em INT32 + ROUND_MODE/SHIFT_BITS) + autoteste
│   ├── soc_dpi_wrapper.c        # Ponte DPI-C (interpretador Python embutido)
│   └── build_dpi.sh             # Compila dpi/libsoc_dpi.so
├── firmware/
│   ├── soc_matmul.s             # Firmware RV32I genérico (lê ADDR_A/B/C e USE_IRQ da RAM; suporta ISR e polling)
│   ├── soc_matmul.hex           # Binário montado via scripts/asm.py
│   └── build_fw.sh              # Regera soc_matmul.hex
├── env/
│   ├── soc_ref_model.svh        # Reference Model UVM separado via TLM (DPI-C ou SV nativo via +define+SOC_NO_DPI)
│   ├── soc_scoreboard.svh       # Scoreboard elemento-a-elemento C[i][j], sentinela, flags do firmware, autonomia DMA
│   ├── soc_coverage.svh         # uvm_subscriber com cg_soc_ops, cg_soc_data e cg_soc_bus
│   ├── soc_env.svh              # Ambiente UVM conectando agentes, ref_model, scoreboard e cobertura por TLM
│   └── soc_env_pkg.sv           # Pacote do ambiente
├── tests/
│   ├── soc_tests.svh            # soc_base_test + os 6 testes (dirigidos e constrained-random)
│   └── soc_test_pkg.sv          # Pacote de testes
├── tb/
│   └── soc_top_uvm_tb.sv        # Top-level não sintetizável parametrizável (ARRAY_SIZE=2,4,8) + injeção +SOC_INJECT_ERR
└── sim/
    ├── files_rtl.f              # RTL completo do soc_top
    ├── files_agents.f           # Interfaces e pacotes dos agentes
    ├── files_env.f              # Pacotes do env, testes e top-level
    ├── run.sh                   # Compila e executa um teste no Cadence Xcelium
    ├── regress.sh               # Regressão multi-teste, multi-seed e multi-ARRAY_SIZE (2, 4, 8)
    └── shm.tcl                  # Script de captura de waveform SHM (SimVision)
```

## Como Rodar no Cadence Xcelium

A partir de `tb/domain/soc_top_env/`:

```bash
# 1. Compilar e rodar um teste dirigido (ARRAY_SIZE=4, Golden Model Python/DPI-C)
./sim/run.sh -t soc_sanity_identity_test -N 4 -S 1

# 2. Rodar teste aleatório com seed escolhida na hora, cobertura e waveform SHM
./sim/run.sh -t soc_random_stress_test -N 4 -S 42 -c -w -v UVM_MEDIUM

# 3. Rodar para ARRAY_SIZE=8 sem Python/DPI-C (modelo nativo SV equivalente)
./sim/run.sh -t soc_inplace_overlap_test -N 8 -S 1 -d

# 4. Demonstrar detecção de falha pelo scoreboard (corrompe C[0][0] -> TEST FAIL)
./sim/run.sh -t soc_sanity_identity_test -N 4 -S 1 -e

# 5. Rodar regressão completa nos 3 tamanhos (2, 4 e 8) com cobertura
./sim/regress.sh -c 1 2

# 6. Abrir waveform no SimVision / relatório no Cadence IMC
simvision sim/out/soc_random_stress_test_N4_s42/waves.shm &
imc -load sim/out/*/cov_work/scope/*
```

O veredito explícito aparece ao final de `sim/out/<teste>_N<n>_s<seed>/run.log`:
`TEST PASS [<teste>] (ARRAY_SIZE=<n> UVM_ERROR=0 UVM_FATAL=0)` ou `TEST FAIL [...]`, acompanhado do resumo do scoreboard (`SOC_SB_SUMMARY`) e da cobertura funcional (`SOC_COV`).

## Lista de Testes

| Teste | O que verifica | Resultado esperado |
| :--- | :--- | :---: |
| `soc_sanity_identity_test` | Matriz identidade ($I \times B$) e aleatório simples nos modos **IRQ + ISR** (`use_irq=1`) e **Polling + W1C** (`use_irq=0`) | `TEST PASS` |
| `soc_corner_cases_test` | Zeros, todos `-1`, extremos INT32 ($-2^{31}$ e $+2^{31}-1$) com sinais alternados | `TEST PASS` |
| `soc_inplace_overlap_test` | Operações *in-place* ($C$ sobrescreve $A$ e $C$ sobrescreve $B$) nos modos IRQ e Polling | `TEST PASS` |
| `soc_addr_sweep_test` | Posicionamento nas faixas baixa e alta da RAM 64 KB (`0x0200..0xF800`) | `TEST PASS` |
| `soc_back_to_back_test` | Execução sequencial de múltiplas operações (sanidade + extremos + *in-place*) na mesma simulação | `TEST PASS` |
| `soc_random_stress_test` | Tráfego *constrained-random* (matrizes, endereços, *in-place* e IRQ/Polling via `+NUM_OPS=<n>` e `-svseed`) | `TEST PASS` |

## Checagens do Scoreboard (`soc_scoreboard`)

| ID de Erro | Regra Verificada |
| :--- | :--- |
| `SOC_SB_DATA` | Comparação elemento a elemento de $C_{\text{obs}}[i][j]$ vs. $C_{\text{exp}}[i][j]$ (Golden Model Python/DPI-C), exibindo linha, coluna, esperado e obtido |
| `SOC_SB_FW`, `SOC_SB_DIM`, `SOC_SB_STAT`, `SOC_SB_MODE` | Término do firmware (`0x600D`), leitura de `DIM_M == ARRAY_SIZE`, limpeza `STATUS == 0` e modo executado (Polling vs. ISR) |
| `SOC_SB_IRQ`, `SOC_SB_AERR`, `SOC_SB_SENT` | Contagem exata de bordas em `irq_o`, ausência de acessos fora do mapa e preservação da sentinela `0xDEADBEEF` pós-$C$ |
| `SOC_SB_DMA_AUT`, `SOC_SB_BUS_ERR` | Monitor passivo de barramento confirma que nenhuma escrita na região de $C$ partiu da CPU após `START` |
| `SOC_SB_PEND`, `SOC_SB_EMPTY` | Ausência de transações pendentes no `check_phase` |
