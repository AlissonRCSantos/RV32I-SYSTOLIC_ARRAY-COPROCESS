# coproc_dma_env — Verificação TLM+UVM da integração Coprocessador + DMA

Ambiente UVM que verifica `systolic_coprocessor` + `dma_controller` **ligados diretamente** (sem `core_rv32i`
nem `bus_arbiter`), conforme a especificação `coproc_dma_env`. A RAM é o `dma_mem_agent` ativo (64 KB).
Os ambientes `dma_env` e `coproc_env` são **reutilizados** (feitos por outras pessoas): ver `CONTRACT.md`.

```
coproc_dma_env/
├── CONTRACT.md              o que este ambiente espera de dma_env / coproc_env (LEIA PRIMEIRO)
├── contract_stubs/          esqueletos só para compilar enquanto os ambientes reais não chegam
├── env/                     pacote coproc_dma_env_pkg
│   ├── coproc_dma_types.svh        enums, mapa de endereços
│   ├── coproc_dma_op_item.svh      transação de operação (alimenta a cobertura)
│   ├── coproc_ref_wrapper.svh      Golden Model: DPI-C/Python (ou nativo com +define+COPROC_NO_DPI)
│   ├── coproc_dma_scoreboard.svh   checagem E2E, protocolo, IRQ, SOFT_RST
│   ├── coproc_dma_coverage.svh     covergroups (plano da seção 6)
│   ├── coproc_dma_probe.svh        sincronismo das sequences por TLM (IRQ, contagem de acessos à RAM)
│   ├── coproc_dma_vseq_lib.svh     rw_seq, virtual sequencer, vseq, softrst_vseq
│   └── coproc_dma_env.svh          env + 3 métodos adaptadores do dma_mem_agent
├── tests/                   pacote coproc_dma_test_pkg: 7 testes
├── tb/coproc_dma_uvm_tb.sv  top: clock/reset, 2 DUTs, interfaces, config_db, run_test()
├── dpi/                     coproc_ref_model.py, coproc_dpi_wrapper.c, build_dpi.sh
└── sim/                     run.sh, regress.sh, files_*.f, shm.tcl
```

## Rodar (Xcelium)

```sh
export REPO=/caminho/do/repo/RV32I-SYSTOLIC_ARRAY-COPROCESS   # raiz do RTL (rtl/dma, rtl/coprocessor)
# 1) editar sim/files_reuse.f com os arquivos reais do dma_env e coproc_env
sim/run.sh -t coproc_dma_sanity_test -n 4 -S 1            # um teste, ARRAY_SIZE=4, seed 1
sim/run.sh -t coproc_dma_random_test -n 8 -r 1 -s 7 -S 42 -c -w   # N=8, ROUND_MODE=1, SHIFT=7, cobertura, waveform
sim/run.sh -d ...                                          # modelo nativo SV (sem Python/DPI)
sim/regress.sh -c 1 2 3                                    # 7 testes x 5 configs x seeds, com cobertura
```
Veredito no log: `TEST PASS` / `TEST FAIL (UVM_ERROR=.. UVM_FATAL=..)`. Verbosidade: `-v UVM_HIGH` mostra o trace dos
monitores internos. `+NUM_OPS=<n>` ajusta o `random_test`; `+COV_DISABLE` desliga a amostragem.
ROUND_MODE/SHIFT_BITS são parâmetros de **síntese** do DUT: a cobertura de `ROUND_MODE=0/1` fecha mesclando
as configs da regressão (IMC).

## Testes

| Teste | O que exercita |
|---|---|
| `coproc_dma_sanity_test` | A=identidade (C deve ser B) e caso pequeno, IRQ_EN=1, sem stalls, leitura de DIM_M/N/K |
| `coproc_dma_inplace_test` | `ADDR_C==ADDR_A` e `ADDR_C==ADDR_B`, com IRQ e polling |
| `coproc_dma_mem_stall_test` | stalls em `mem_ready_i` em A, B e C; layouts disjunto/adjacente/in-place |
| `coproc_dma_back_to_back_test` | 10 operações sem reset global, IRQ_EN alternando, endereços variados |
| `coproc_dma_soft_rst_test` | SOFT_RST em IDLE, DMA-A, DMA-B, COMPUTE, DMA-C (com e sem stalls) + recuperação |
| `coproc_dma_signed_and_round_test` | MAX_POS, MIN_NEG, zero, mistura de sinais, bit de guarda do arredondamento |
| `coproc_dma_random_test` | layouts nos limites da RAM + operações aleatórias, stalls e SOFT_RST ocasional |

## O que o scoreboard checa (IDs de erro)

| ID | Checagem |
|---|---|
| `E2E_C` | cada palavra de C **escrita pelo DMA na RAM** == Golden Model (alimentado só com o que o DMA leu da RAM) |
| `WINDOW`, `DMA_ADDR`, `DMA_EXTRA`, `DMA_ORDER` | escrita fora de `[ADDR_C, ADDR_C+4N²-4]`; endereços sequenciais de A, B, C; leituras/escritas extras; C escrita antes de A e B lidos |
| `XPORT` / `COPROC_C` | isola a falha: dado diferente entre RAM e AXI = **DMA** corrompeu; C errado já na AXI = **coprocessador** (cálculo/skew/drenagem) |
| `AXI_*`, `PROTO` | endereços `0x2000_0000/4/8`, `wstrb=F`, `mem_be=F`, BRESP/RRESP = OKAY |
| `DMA_PROG`, `DMA_ORDER` | programação do DMA pelo `coproc_dma_ctrl` (MEM/AXI_ADDR, XFER_LEN=N², CTRL, W1C=0x6) e fase anterior concluída |
| `IRQ_EARLY`, `IRQ_TIMING`, `IRQ_MASK`, `IRQ_FALL`, `IRQ_SPUR` | `irq_o` sobe **estritamente após** a última escrita de C (e em ≤64 ciclos), nunca com IRQ_EN=0, cai ≤3 ciclos após W1C/SOFT_RST |
| `DONE_EARLY`, `STATUS`, `REGS` | `STATUS.DONE` não pode aparecer antes das N² escritas; BUSY/DONE/ERR coerentes; ADDR_*/CTRL/DIM |
| `DMA_IDLE`, `DMA_RST` | atividade do DMA sem operação (fora da janela pós-SOFT_RST); SOFT_RST do coprocessador propaga ao DMA |
| `TIMEOUT`, `PENDING` | operação que não conclui; operação pendente no `check_phase` |

## Validação feita 

* **Compilação**: pacotes, testes e top compilam sem erro/aviso no slang contra UVM (IEEE 1800.2-2020) e o RTL real.
* **Golden Model**: autoteste Python (N=2/4/8, 4 combinações ROUND/SHIFT), wrapper DPI testado com um `main` em C.
* **Premissas de timing do scoreboard foram medidas no RTL** com um testbench Verilog (iverilog) sem UVM: N=2/4/8,
  in-place A e B, limites da RAM (início 0x0, fim 0xFFFC), stalls, SOFT_RST nas várias fases — C correto em todos;
  `irq_o` sobe 7 ciclos após a última escrita de C (janela adotada: 64); recuperação após SOFT_RST OK.
