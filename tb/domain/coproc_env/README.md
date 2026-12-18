# `coproc_env` — Verificação TLM+UVM do Coprocessador de Matriz Sistólica

Ambiente UVM 1.2 (SystemVerilog + Golden Model Python via DPI-C) que verifica **isoladamente** o `systolic_coprocessor` (`coproc_regs`, `coproc_fsm`, `coproc_dma_ctrl`, `coproc_axi_slave`, buffers e `systolic_array` de `pe_mac`). Segue a especificação em [especifica_o_de_verifica_o_tlm_uvm_coprocessador_de_matriz_sist_lica.md](../../../docs/especificacao/verificacao/especifica_o_de_verifica_o_tlm_uvm_coprocessador_de_matriz_sist_lica.md).

Como o DUT é verificado sem o `dma_controller` real, o ambiente traz um **DMA emulado reativo** (`dma_emu_agent`). Ele responde aos registradores que o `coproc_dma_ctrl` programa, executa as transferências como mestre AXI4-Lite contra o escravo do coprocessador e guarda as matrizes A, B e C numa memória de palavras própria. Também é ele que injeta *wait states*, atrasos AXI, acessos inválidos e erros.

O pacote `coproc_env_pkg` cumpre o contrato de reuso de [`coproc_dma_env/CONTRACT.md`](../coproc_dma_env/CONTRACT.md): `coproc_cfg_agent` (ativo/passivo, `sqr`, `ap`), `coproc_cfg_seq_item` (com `c_addr_valid` e `c_word_align`), `irq_monitor`, `coproc_irq_seq_item` e `irq_ev_e`, com as mesmas chaves de `config_db`.

> Observação: o RTL do projeto é Verilog, mas um ambiente UVM é SystemVerilog por natureza (classes, `interface`, `covergroup`, `randomize`). Por isso os arquivos deste diretório são `.sv`/`.svh`.

## Estrutura de Arquivos

```text
tb/domain/coproc_env/
├── README.md
├── agents/
│   ├── coproc_cfg_agent/   # Mestre MMIO (seq_item, driver, monitor, agent, coproc_cfg_access_seq)
│   ├── irq_agent/          # coproc_irq_if, coproc_irq_seq_item (irq_ev_e) e irq_monitor (passivo)
│   └── dma_emu_agent/      # DMA emulado reativo: dma_emu_cfg_if, itens, knobs (dma_emu_cfg),
│                           # registradores + memória (dma_emu_state), responder de dma_cfg,
│                           # mestre AXI4-Lite, monitores e dma_emu_agent_pkg
├── dpi/
│   ├── coproc_ref_model.py     # Golden Model Python (MAC 64 bits, trunc/round, SHIFT_BITS) + autoteste
│   ├── coproc_dpi_wrapper.c    # Ponte DPI-C (interpretador Python embutido)
│   └── build_dpi.sh            # Compila dpi/libcoproc_dpi.so
├── env/
│   ├── coproc_types.svh        # Offsets (CP_R_*, CP_D_*), portas AXI, enums de fase/modo e coproc_cov_item
│   ├── coproc_env_ref_model.svh# Fachada do Golden Model (DPI-C ou nativo SV com +define+COPROC_NO_DPI)
│   ├── coproc_scoreboard.svh   # Scoreboard: MMIO, programação do DMA, AXI, C, IRQ e ponta-a-ponta
│   ├── coproc_cov_collect.svh  # uvm_subscriber: cg_coproc_cfg, cg_arith_signed, cg_axi_protocol, cg_irq_flow
│   ├── coproc_vseq_lib.svh     # coproc_vsqr, coproc_base_vseq e coproc_matrix_vseq (uma multiplicação)
│   ├── coproc_env.svh          # Ambiente (agentes, scoreboard, cobertura, vsqr e conexões TLM)
│   └── coproc_env_pkg.sv
├── tests/
│   ├── coproc_tests.svh        # coproc_base_test + os 8 testes da especificação
│   └── coproc_test_pkg.sv
├── tb/
│   └── coproc_uvm_tb.sv        # Top (clock/reset, DUT, 4 interfaces, config_db, run_test)
└── sim/
    ├── files_rtl.f / files_agents.f / files_env.f
    ├── run.sh                  # Um teste no Cadence Xcelium
    ├── regress.sh              # Regressão: 8 testes × 5 configurações × seeds
    ├── run_verilator.sh        # Mesmo fluxo no Verilator ≥ 5.054 (validação sem licença Cadence)
    └── shm.tcl
```

**Interfaces compartilhadas.** `coproc_cfg_if` e `dma_axi_if` são as mesmas do `mfe_env` (o `files_agents.f` aponta para `../mfe_env/agents/...`), para não haver duas declarações globais com o mesmo nome quando os ambientes forem compilados juntos. Para o barramento `dma_cfg_*` foi criada a `dma_emu_cfg_if`. Aqui é o DUT quem dirige `req/we/be/addr/wdata`, e o `dma_cfg_if` do `mfe_env` tem um `clocking` que dirige esses mesmos sinais, o que causaria múltiplos drivers.

**Nomes internos com prefixo.** Constantes e enums internos usam o prefixo `CP_` / `coproc_env_`, para não colidirem com os do `coproc_dma_env` quando os dois pacotes são importados juntos. O `coproc_dma_env` compila com este pacote no lugar do esqueleto de contrato.

## Como Rodar no Cadence Xcelium

A partir de `tb/domain/coproc_env/`:

```bash
# 1. Teste dirigido (Golden Model Python/DPI-C), configuração padrão N=4, trunc, SHIFT_BITS=0
./sim/run.sh -t coproc_sanity_test -S 1

# 2. Arredondamento: SHIFT_BITS=4 com ROUND_MODE=0 e 1
./sim/run.sh -t coproc_round_vs_trunc_test -s 4 -r 0 -S 1
./sim/run.sh -t coproc_round_vs_trunc_test -s 4 -r 1 -S 1

# 3. Outros tamanhos de array, cobertura e waveform
./sim/run.sh -t coproc_axi_stress_test -n 8 -S 3 -c -w

# 4. Aleatório com mais operações e verbosidade alta
./sim/run.sh -t coproc_random_test -S 42 -v UVM_HIGH +NUM_OPS=40

# 5. Sem Python/DPI-C (modelo nativo SV equivalente)
./sim/run.sh -t coproc_random_test -S 1 -d

# 6. Regressão completa com cobertura (8 testes × 5 configurações × 3 seeds)
./sim/regress.sh -c 1 2 3

# 7. SimVision / IMC
simvision sim/out/coproc_axi_stress_test_N8_r0_s0_s3/waves.shm &
imc -load sim/out/*/cov_work/scope/*
```

As configurações da regressão são `N:ROUND_MODE:SHIFT_BITS` = `2:0:0`, `4:0:0`, `8:0:0`, `4:0:4` e `4:1:4`. O veredito aparece no fim de `sim/out/<teste>_N<n>_r<rm>_s<sb>_s<seed>/run.log`:
`TEST PASS [<teste>] (UVM_ERROR=0 UVM_FATAL=0)` ou `TEST FAIL [...]`, junto com `COPROC_SB_SUMMARY` (operações, elementos de C verificados, IRQs) e `COPROC_COV` (bins atingidos e os que faltam).

### Sem Xcelium (Verilator)

```bash
export VERILATOR=<verilator 5.054+> UVM_HOME=<chipsalliance/uvm-verilator, branch uvm-2020-3.2-vlt>/src REPO=<raiz do repo>
./sim/run_verilator.sh -t coproc_sanity_test -n 4 -S 1
./sim/regress.sh -q 1 2          # mesma regressão usando o Verilator
```

O Verilator ignora `covergroup`. Por isso o script define `COPROC_NO_CG`, e a cobertura é medida pelo contador de bins próprio do `coproc_cov_collect`, que usa os mesmos nomes de bins e também roda no Xcelium.

## Lista de Testes

| Teste | O que verifica | Esperado |
| :--- | :--- | :---: |
| `coproc_sanity_test` | Identidade e valores pequenos, `IRQ_EN=1`, leitura de `DIM_M/N/K` e do mapa MMIO | `TEST PASS` |
| `coproc_signed_corners_test` | Negativos, sinais alternados, matriz nula, `+1/-1`, `MAX_POS`, `MIN_NEG` (cruzamento de sinais de A×B) | `TEST PASS` |
| `coproc_round_vs_trunc_test` | Bit de guarda = 1 com `SHIFT_BITS>0`; rodar com `ROUND_MODE=0` e `1` | `TEST PASS` |
| `coproc_irq_timing_test` | `irq_o` sobe só após o fim do DMA de C, fica alto até o W1C e cai; com `IRQ_EN=0` nunca sobe (polling) | `TEST PASS` |
| `coproc_back_to_back_test` | Multiplicações seguidas sem reset (acumuladores e ponteiros limpos) | `TEST PASS` |
| `coproc_axi_stress_test` | *Wait states* em `dma_cfg_ready`, intervalos, atraso AW/W, `bready`/`rready` lentos, acessos AXI inválidos (`SLVERR`) | `TEST PASS` |
| `coproc_error_and_rst_test` | `START` com `BUSY` (`ERR`), erro do DMA em A, B e C, `SOFT_RST` em cada fase, e recuperação | `TEST PASS` |
| `coproc_random_test` | *Constrained-random*: modos de matriz, `IRQ_EN`, knobs do DMA, `SOFT_RST`, `START` com `BUSY` e erros (`+NUM_OPS=<n>`) | `TEST PASS` |

## Checagens do Scoreboard (`coproc_scoreboard`)

| ID de Erro | Regra Verificada |
| :--- | :--- |
| `REGS` | Leitura MMIO igual ao modelo de registradores (`CTRL`, `STATUS` com W1C, `ADDR_*` ignorados com BUSY, `DIM_*`) |
| `DMA_PROG`, `DMA_ORDER`, `DMA_W1C`, `DMA_IDLE`, `DMA_RST` | `coproc_dma_ctrl` programa `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN` e `CTRL` na ordem certa, com os endereços de A, B e C, faz polling e W1C do `STATUS`, fica parado fora de operação e envia `SOFT_RST` ao DMA |
| `AXI_RESP`, `AXI_COUNT` | `OKAY` só em `IN_A`/`IN_B` (escrita) e `OUT_C` (leitura), `SLVERR` no resto; exatamente N² palavras por fase |
| `COPROC_AB`, `COPROC_C`, `E2E_C` | Ordem dos operandos A/B na AXI; cada palavra de C contra o Golden Model; C gravado na memória do DMA emulado ao fim da operação |
| `IRQ_EARLY`, `IRQ_MASK`, `IRQ_TIMING`, `IRQ_MISSING`, `IRQ_FALL`, `IRQ_SPUR` | `irq_o = DONE & IRQ_EN`: nunca antes do DMA de C, nunca com `IRQ_EN=0`, sobe na janela esperada (medido: 3 ciclos após o W1C do DMA de C), cai no W1C, sem pulsos espúrios |
| `PENDING` | Nenhuma operação ou IRQ pendente no `check_phase` |

## Cobertura Funcional

| Covergroup | Bins |
| :--- | :--- |
| `cg_coproc_cfg` | `IRQ_EN` 0/1, `SOFT_RST` em cada fase (A, B, COMPUTE, C), `START_WHILE_BUSY` |
| `cg_arith_signed` | Sinal de A × sinal de B (cruzamento 3×3), valores de canto (`0`, `±1`, `MAX_POS`, `MIN_NEG`), bit de guarda (com `SHIFT_BITS>0`) |
| `cg_axi_protocol` | `IN_A`, `IN_B`, `OUT_C`, `INVALID`; intervalo entre transações 0, 1, 2–5 ciclos |
| `cg_irq_flow` | Sobe após C, mantido alto, limpo por W1C; operações *back-to-back* |

Na regressão (N=4, seed 1) a união dos 8 testes atinge todos os bins exigidos.

## Validação Local Realizada

Sem Xcelium disponível, o ambiente foi validado com **Verilator 5.054 + `uvm-verilator` (IEEE 1800.2-2020)**, usando o mesmo código, o Golden Model Python via DPI-C e o RTL real:

* **Golden Model**: `python3 dpi/coproc_ref_model.py` → autoteste OK.
* **Regressão**: 8 testes × 5 configurações × 2 seeds, todos `TEST PASS` (ver `sim/out/regress_summary.txt`).
* **Integração**: o `coproc_dma_env` compila (slang) com este `coproc_env_pkg` no lugar do esqueleto de contrato.
* **Injeção de defeitos no RTL** (cada um numa cópia do RTL; todos detectados):

| Defeito injetado | Teste | IDs que dispararam |
| :--- | :--- | :--- |
| PE multiplica sem sinal | `signed_corners` (`SHIFT_BITS=4`) | `COPROC_C`, `E2E_C` |
| `irq_o` ignora `IRQ_EN` | `irq_timing` | `IRQ_MASK` |
| `DONE` sobe antes do DMA de C | `sanity` | `IRQ_EARLY`, `E2E_C` |
| `XFER_LEN = N²−1` | `sanity` | `DMA_PROG`, `AXI_COUNT`, `COPROC_AB` |
| Endereço AXI inválido responde `OKAY` | `axi_stress` | `AXI_RESP` |
| W1C não limpa `DONE` | `sanity` | `REGS`, `IRQ_FALL` |
| Skew de B transposto | `sanity` | `COPROC_C`, `E2E_C` |
| `SOFT_RST` não chega ao DMA | `error_and_rst` | `DMA_RST` |
| `START` com `BUSY` não seta `ERR` | `error_and_rst` | `REGS` |
| Fase B usa `ADDR_A` | `sanity` | `DMA_PROG` |

Com `SHIFT_BITS=0` o defeito "multiplica sem sinal" passa despercebido. Isso é esperado, não é falha do ambiente: a saída é `acc[31:0]`, e os 32 bits baixos de um produto são iguais com ou sem sinal.
