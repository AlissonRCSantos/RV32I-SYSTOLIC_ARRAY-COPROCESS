# `mfe_env` — Verificação TLM+UVM do Subsistema Memory Front-End

Ambiente UVM 1.2 (SystemVerilog + Golden Model Python via DPI-C) que verifica de forma integrada e isolada do processador o subsistema **`memory_front_end`**, o qual encapsula `memory_decoder`, `ram_read_latency_adapter`, `bus_arbiter` e `dma_controller`. Segue integralmente a especificação em [especifica_o_de_verifica_o_tlm_uvm_memory_front_end.md](../../../docs/especificacao/verificacao/especifica_o_de_verifica_o_tlm_uvm_memory_front_end.md).

A memória compartilhada é modelada pelo **Agente Reativo Dual-Port (`ram_dp_agent`)** de 64 KB (`16384 × 32 bits`, comportamento síncrono *READ-FIRST*, Opção A da especificação). Todos os 5 agentes suportam `UVM_ACTIVE` (uso isolado no `mfe_env`) e `UVM_PASSIVE` (reuso no `soc_top_env`).

## Estrutura de Arquivos

```text
tb/domain/mfe_env/
├── README.md
├── agents/
│   ├── core_dmem_agent/         # Mestre Core (core_dmem_if, seq_item, cfg, drv, mon, agt, seq_lib, pkg)
│   ├── ram_dp_agent/            # Escravo Reativo Dual-Port 64 KB (ram_porta_if, ram_portb_if, drv, mon, agt, pkg)
│   ├── coproc_cfg_slave_agent/  # Escravo Reativo MMIO 0x1000_0000..00FF com wait states configuráveis
│   ├── dma_cfg_agent/           # Mestre de configuração do dma_controller (dma_cfg_*)
│   └── dma_axi_slave_agent/     # Escravo Reativo AMBA AXI4-Lite (backpressure por canal + injeção de BRESP/RRESP)
├── dpi/
│   ├── mfe_ref_model.py         # Golden Model em Python (decoder + arbiter + RAM 64 KB + MMIO) + autoteste
│   ├── mfe_dpi_wrapper.c        # Ponte DPI-C (interpretador Python embutido)
│   └── build_dpi.sh             # Compila dpi/libmfe_dpi.so
├── env/
│   ├── mfe_types.svh            # Enums de regiões, concorrência, byte-enable e offsets de registradores
│   ├── mfe_cov_item.svh         # Evento consolidado publicado pelo scoreboard para a cobertura
│   ├── mfe_ref_wrapper.svh      # Fachada do Golden Model (DPI-C ou nativo SV via +define+MFE_NO_DPI)
│   ├── mfe_probe.svh            # Sonda TLM para sincronizar Core e DMA sem acessar sinais internos do RTL
│   ├── mfe_scoreboard.svh       # Scoreboard ciclo-a-ciclo (decoder, arbiter, RAM READ-FIRST, MMIO, E2E DMA)
│   ├── mfe_coverage.svh         # uvm_subscriber com cg_decoder, cg_arbiter e cg_mfe_dma
│   ├── mfe_vseq_lib.svh         # mfe_vsqr, mfe_arbiter_conflict_vseq, mfe_parallel_vseq, mfe_random_stress_vseq
│   ├── mfe_env.svh              # Ambiente UVM (instancia os 5 agentes, sb, cov, probe, vsqr e conecta TLM)
│   └── mfe_env_pkg.sv           # Pacote do ambiente
├── tests/
│   ├── mfe_tests.svh            # mfe_base_test + os 6 testes da especificação
│   └── mfe_test_pkg.sv          # Pacote de testes
├── tb/
│   └── mfe_uvm_tb.sv            # Top-level não sintetizável (clock/reset, DUT, 6 interfaces, config_db, run_test)
└── sim/
    ├── files_rtl.f              # RTL do memory_front_end e submódulos
    ├── files_agents.f           # Interfaces e pacotes dos 5 agentes
    ├── files_env.f              # Pacotes do env, testes e top-level
    ├── run.sh                   # Compila e executa um teste no Cadence Xcelium
    ├── regress.sh               # Regressão completa (6 testes × seeds)
    └── shm.tcl                  # Script de captura de waveform SHM (SimVision)
```

## Como Rodar no Cadence Xcelium

A partir de `tb/domain/mfe_env/`:

```bash
# 1. Compilar e rodar um teste dirigido (com Golden Model Python/DPI-C)
./sim/run.sh -t mfe_decoder_sanity_test -S 1

# 2. Rodar um teste com cobertura funcional e waveform SHM (SimVision)
./sim/run.sh -t mfe_arbiter_conflict_test -S 1 -c -w

# 3. Rodar o teste aleatório com seed escolhida na hora e verbosidade detalhada
./sim/run.sh -t mfe_random_stress_test -S 42 -c -v UVM_HIGH

# 4. Rodar sem Python/DPI-C (usando o modelo nativo equivalente em SystemVerilog)
./sim/run.sh -t mfe_random_stress_test -S 1 -d

# 5. Demonstrar detecção de falha pelo scoreboard (injeta erro na RAM -> TEST FAIL)
./sim/run.sh -t mfe_decoder_sanity_test -S 1 -e

# 6. Rodar a regressão completa com coleta de cobertura (6 testes × 3 seeds)
./sim/regress.sh -c 1 2 3

# 7. Abrir waveform no SimVision / relatório no Cadence IMC
simvision sim/out/mfe_arbiter_conflict_test_s1/waves.shm &
imc -load sim/out/*/cov_work/scope/*
```

O veredito explícito aparece ao final de `sim/out/<teste>_s<seed>/run.log`:
`TEST PASS [<teste>] (UVM_ERROR=0 UVM_FATAL=0)` ou `TEST FAIL [<teste>] (UVM_ERROR=.. UVM_FATAL=..)`, acompanhado do resumo do scoreboard (`MFE_SB_SUMMARY`) e da cobertura funcional (`MFE_COV`).

## Lista de Testes

| Teste | O que verifica | Resultado esperado |
| :--- | :--- | :---: |
| `mfe_decoder_sanity_test` | Fronteiras da RAM (`0x0000`, `0x00FC`, meio, `0xFF00`, `0xFFFC`), offsets MMIO (`0x1000_0000..001C`, `0xFC`) com e sem wait states, isolamento entre RAM e MMIO | `TEST PASS` |
| `mfe_out_of_map_test` | Leituras e escritas (`SW`/`SH`/`SB`) em endereços inválidos (`0x0001_0000`, `0x0FFF_FFFC`, `0x1000_0100`, `0x2000_0000`, `0xFFFF_FFFC`): `ready=1`, `addr_err=1`, `rdata=0`, zero efeitos colaterais | `TEST PASS` |
| `mfe_arbiter_conflict_test` | `mfe_arbiter_conflict_vseq`: colisões sincronizadas `Write-Write @ mesmo addr[15:2]` com `SW`/`SH`/`SB` (prioridade ao DMA, stall de 1 ciclo no Core, escrita concluída em `T+1` sem perda), mais `Core RD + DMA WR`, `Core WR + DMA RD`, `Read-Read` e endereços distintos sem stall de árbitro | `TEST PASS` |
| `mfe_dual_port_parallel_test` | Transferências DMA contínuas (`DIR=0` e `DIR=1`) em paralelo com acessos do Core à RAM distinta e ao MMIO (`0` conflitos no árbitro), mais propagação de erro AXI (`SLVERR`) para `STATUS` sem corromper a RAM | `TEST PASS` |
| `mfe_byte_enable_test` | Todas as 7 máscaras válidas (`SW`, `SH`, `SB`) do Core combinadas com escritas e leituras `SW` do DMA sobre as mesmas palavras de 32 bits | `TEST PASS` |
| `mfe_random_stress_test` | Tráfego *constrained-random* intenso concorrente (Core + DMA + backpressure AXI + wait states MMIO + janela quente da RAM), visando 100% de cobertura funcional (`+NUM_ROUNDS=<n>`) | `TEST PASS` |

## Checagens do Scoreboard (`mfe_scoreboard`)

| ID de Erro | Regra Verificada |
| :--- | :--- |
| `DEC_ROUTE`, `DEC_ERR`, `DEC_RAM_ST`, `DEC_RAM_LD`, `DEC_MMIO_*` | Roteamento exclusivo do `memory_decoder` entre Porta A da RAM (`0x0000_0000..FFFF`) e `coproc_cfg` (`0x1000_0000..00FF`), sem vazamentos |
| `OOM_RAM`, `OOM_MMIO`, `OOM_STALL`, `OOM_ERR`, `OOM_RDATA` | Acessos fora do mapa respondem `ready=1` imediato, `addr_err=1`, `rdata=0` e zero atividade em RAM/MMIO |
| `ARB_COLLISION`, `ARB_RULE`, `ARB_BLOCK`, `ARB_LD_STALL` | Proibição absoluta de escrita simultânea nas Portas A e B no mesmo `addr[15:2]`; stall no Core **se e somente se** houver conflito `Write-Write` |
| `RAM_A_RDATA`, `RAM_B_RDATA`, `CORE_LD_RDATA`, `MMIO_REF` | Integridade de dados da RAM 64 KB (*READ-FIRST*, byte-enable) e dos registradores MMIO contra o Golden Model Python/DPI-C |
| `DMA_XPORT`, `DMA_BE`, `AXI_STRB`, `PENDING` | Integridade ponta-a-ponta das transferências do DMA (`RAM <-> AXI4-Lite`) e ausência de transações pendentes no `check_phase` |

## Validação Local Realizada

* **Compilação SystemVerilog / UVM (slang + IEEE 1800.2 `uvm-core`)**: 0 erros e 0 avisos contra o RTL real, tanto no modo DPI-C padrão quanto no modo nativo (`+define+MFE_NO_DPI`).
* **Golden Model Python + Wrapper DPI-C**: autoteste Python (`python3 dpi/mfe_ref_model.py`) e teste C linkado contra `dpi/libmfe_dpi.so` passando integralmente.
* **RTL e Temporização (Icarus Verilog)**: `scripts/sim_memory_front_end.sh` passando (`PASS: tb_memory_decoder` e `PASS: tb_memory_front_end`), e latências reais medidas no RTL (`AXI_RD -> RAM_B WR = +2 ciclos`, `AXI_WR -> RAM_B RD = +3 ciclos`, `Core RAM LOAD = 2 ciclos` via `ram_read_latency_adapter`).
