# `core_rv32i_env` — Verificação TLM+UVM do Processador `core_rv32i`

Ambiente UVM 1.2 (SystemVerilog + ISS Golden Model em Python via DPI-C) que verifica de forma isolada o processador **`core_rv32i`** (pipeline de 5 estágios `IF/ID/EX/MEM/WB`, *forwarding*, *hazard control*, `Zicsr` e interrupção externa `irq_i`), conforme a especificação em [especifica_o_de_verifica_o_tlm_uvm_core_rv32i.md](../../../docs/especificacao/verificacao/especifica_o_de_verifica_o_tlm_uvm_core_rv32i.md).

A validação ocorre em **lockstep no estágio `WB`**: a interface `core_commit_if` é acoplada via `bind` (`ifndef SYNTHESIS`) sem alterar o RTL do núcleo, filtrando bolhas e *flushes*, enquanto o `core_rv32i_scoreboard` compara cada instrução aposentada contra o simulador de instruções Python (`rv32i_ref_model.py`).

## Estrutura de Arquivos

```text
tb/domain/core_rv32i_env/
├── README.md
├── agents/
│   ├── core_imem_agent/        # Escravo reativo ao PC (cache de desvios + ISR em mtvec + UVM_ACTIVE/PASSIVE)
│   ├── core_dmem_slave_agent/  # Escravo reativo DMEM 64 KB com byte-enable e stalls aleatórios (dmem_ready_i)
│   ├── core_irq_agent/         # Mestre de estímulo assíncrono em irq_i
│   └── core_commit_agent/      # Monitor passivo acoplado via bind ao estágio WB e CSRs
├── dpi/
│   ├── rv32i_ref_model.py      # Golden Model ISS Python (RV32I + CSRRW/CSRRS/CSRRWI/CSRRSI + MRET) + autoteste
│   ├── rv32i_dpi_wrapper.c     # Ponte DPI-C (interpretador Python embutido)
│   └── build_dpi.sh            # Compila dpi/libcore_dpi.so
├── env/
│   ├── core_rv32i_ref_wrapper.svh # Fachada DPI-C ou ISS nativo em SV (+define+CORE_NO_DPI)
│   ├── core_rv32i_scoreboard.svh  # Scoreboard lockstep WB vs ISS + cruzamento de Stores e traps
│   ├── core_rv32i_coverage.svh    # Covergroups cg_isa_groups, cg_operands, cg_hazards e cg_irq_zicsr
│   ├── core_rv32i_vseq_lib.svh    # Virtual sequencer e virtual sequences (IMEM + IRQ)
│   ├── core_rv32i_env.svh         # Ambiente UVM
│   └── core_rv32i_env_pkg.sv
├── tests/
│   ├── core_rv32i_tests.svh    # core_rv32i_base_test + 7 testes da especificação
│   └── core_rv32i_test_pkg.sv
├── tb/
│   └── core_rv32i_uvm_tb.sv    # Top-level não sintetizável (clk/rst, DUT, bind e +CORE_INJECT_ERR)
└── sim/
    ├── files_rtl.f             # RTL do core_rv32i e submódulos
    ├── files_agents.f          # Interfaces e pacotes dos 4 agentes
    ├── files_env.f             # Pacotes do ambiente, testes e top-level
    ├── run.sh                  # Compila e executa um teste no Cadence Xcelium
    ├── regress.sh              # Regressão completa (7 testes × seeds)
    └── shm.tcl                 # Script SimVision
```

## Como Rodar no Cadence Xcelium

A partir de `tb/domain/core_rv32i_env/`:

```bash
# 1. Teste dirigido de sanidade (com ISS Python/DPI-C)
./sim/run.sh -t core_rv32i_sanity_test -S 1

# 2. Teste aleatório com cobertura funcional, waveform SHM e seed escolhida
./sim/run.sh -t core_rv32i_random_test -S 42 -p 30 -n 200 -c -w

# 3. Rodar sem Python/DPI-C (ISS nativo em SystemVerilog)
./sim/run.sh -t core_rv32i_irq_test -S 1 -d

# 4. Demonstrar detecção de falha lockstep (+CORE_INJECT_ERR -> TEST FAIL)
./sim/run.sh -t core_rv32i_sanity_test -S 1 -e

# 5. Regressão completa dos 7 testes (seeds 1, 2 e 3) com cobertura
./sim/regress.sh -c 1 2 3

# 6. Abrir waveform no SimVision / cobertura no Cadence IMC
simvision sim/out/core_rv32i_random_test_s42/waves.shm &
imc -load sim/out/*/cov_work/scope/*
```

O veredito explícito aparece ao final de `sim/out/<teste>_s<seed>/run.log`:
`TEST PASS [<teste>] (UVM_ERROR=0 UVM_FATAL=0)` ou `TEST FAIL [...]`, seguido por `CORE_SB_SUMMARY` e `CORE_COV`.

## Lista de Testes

| Teste | O que verifica | Resultado esperado |
| :--- | :--- | :---: |
| `core_rv32i_sanity_test` | Inicialização, soma, *forwarding*, `SW`/`LW` e *load-use* em lockstep | `TEST PASS` |
| `core_rv32i_isa_directed_test` | Todos os opcodes R/I/S/U, cantos `INT32` e offsets de `LB/LH/LW/SB/SH/SW` | `TEST PASS` |
| `core_rv32i_branch_jump_test` | Todos os 6 desvios (*taken* / *not taken*), `JAL`, `JALR` ímpar e *flushes* | `TEST PASS` |
| `core_rv32i_hazard_fwd_test` | Cadeias RAW densas (`EX->EX`, `MEM->EX`), *load-use* e *stalls* de DMEM (35%) | `TEST PASS` |
| `core_rv32i_zicsr_test` | `CSRRW/CSRRS/CSRRWI/CSRRSI` nos CSRs de máquina, `rs1=x0` e `mip` R/O | `TEST PASS` |
| `core_rv32i_irq_test` | IRQ mascarada (`MIE=0`/`MEIE=0`) vs. atendida (`mcause`, `mepc`, ISR, `MRET`) | `TEST PASS` |
| `core_rv32i_random_test` | Fluxo *constrained-random* com viés de *hazards*, *stalls* e IRQs | `TEST PASS` |
