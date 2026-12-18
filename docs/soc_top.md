# soc_top

Topo do SoC, conforme `docs/especificacao/especifica_o_de_microarquitetura_top_level_do_soc.md`. É puramente estrutural: só instancia e liga os blocos, sem lógica própria. Os únicos pinos externos são `clk_i` e `rst_n_i`.

```mermaid
flowchart LR
    IMEM[u_imem<br/>imem] -->|imem_*_w| CORE[u_core<br/>core_rv32i]
    CORE -->|core_dmem_*_w| MFE[u_mem_fe<br/>memory_front_end]
    MFE -->|ram_porta_*_w| RAM[(u_dmem<br/>dual_port_ram)]
    MFE -->|ram_portb_*_w| RAM
    MFE -->|coproc_cfg_*_w| COP[u_coproc<br/>systolic_coprocessor]
    COP -->|dma_cfg_*_w| MFE
    MFE <-->|axi_*_w AXI4-Lite| COP
    COP -->|irq_w| CORE
```

## Arquivos

| Arquivo | Conteúdo |
|---|---|
| `rtl/soc/soc_top.v` | Topo |
| `rtl/soc/imem.v` | Memória de instruções (novo) |
| `programs/firmware_matmul.s` | Firmware que configura o coprocessador e trata a interrupção |
| `scripts/gen_soc_data.py` | Gera A e B na memória de dados e o C esperado (modelo de referência) |
| `tb/tb_soc_top.v` | Teste autoverificável do SoC completo |
| `scripts/sim_soc_top.sh` | Monta o firmware e simula as malhas 2×2, 4×4 e 8×8 |

## Parâmetros

| Parâmetro | Padrão | Uso |
|---|---|---|
| `ARRAY_SIZE` | 4 | Tamanho da malha (2, 4 ou 8) |
| `ROUND_MODE` | 0 | Truncamento (0) ou arredondamento (1) |
| `SHIFT_BITS` | 0 | Deslocamento na saída da malha |
| `DATA_WIDTH`, `ADDR_WIDTH` | 32 | Larguras do sistema |
| `IMEM_WORDS` | 4096 | Palavras da `imem` (16 KB) |
| `DMEM_WORDS` | 16384 | Palavras da `dual_port_ram` (64 KB) |
| `IMEM_INIT_FILE`, `DMEM_INIT_FILE` | `""` | Arquivos `.hex` para `$readmemh` (só simulação) |

O mapa do `memory_decoder` é fixo em 64 KB. Reduzir `DMEM_WORDS` só serve para encolher a síntese: os endereços passam a se repetir dentro da RAM menor.

## imem

Memória de instruções somente leitura, com leitura combinacional: a instrução sai no mesmo ciclo do endereço. Por isso o core é instanciado com `IMEM_SYNC = 0`. Em simulação, começa cheia de NOP e é carregada por `$readmemh`; na síntese, o bloco `initial` fica fora por `` `ifndef SYNTHESIS ``.

**Por que não leitura síncrona:** com `IMEM_SYNC = 1`, o core põe `next_pc` (4) no endereço da `imem` já durante o reset. A primeira instrução lida é a do endereço 4, e a do endereço 0 nunca é executada. Até o core ser corrigido, a `imem` precisa ser combinacional.

## Firmware

1. Habilita a interrupção externa (`mtvec`, `mie.MEIE`, `mstatus.MIE`).
2. Grava `ADDR_A = 0x1000`, `ADDR_B = 0x2000`, `ADDR_C = 0x3000` e `CTRL = START | IRQ_EN`.
3. Fica esperando um flag em `0x0100`.
4. A rotina de interrupção limpa `STATUS.DONE` (W1C), o que baixa `irq_o`, liga o flag e retorna com `mret`.
5. O programa grava o `STATUS` final em `0x0104` e `0x600D` em `0x0108`.

As matrizes são INT32 em ordem *row-major*.

## Verificação

```bash
scripts/sim_soc_top.sh
```

Para cada malha, o teste confere os N² elementos de C contra o modelo de referência, incluindo o extremo −2³¹. Também confere que houve uma única interrupção, já baixada pela ISR, que `STATUS` ficou limpo, que o DMA não escreveu depois de C e que o core não acessou endereços fora do mapa.

| Malha | Ciclos do `START` até a interrupção |
|---|---|
| 2×2 | 119 |
| 4×4 | 367 |
| 8×8 | 1343 |

Os ciclos incluem as transferências do DMA. As waveforms ficam em `build/tb_soc_top_N*.vcd`.

## Pendências fora do topo

- **Síntese do core:** em `rtl/core_rv32i/pipe_regs.v`, o *flush* (`clr_i`) está no mesmo `if` do reset assíncrono (`if (!rst_n_i || clr_i)` em um bloco `negedge rst_n_i`). O Yosys recusa esse padrão, e o Genus pode recusar ou gerar algo diferente do simulado. O *flush* deve ir para um `else if` síncrono.
- **`IMEM_SYNC = 1`:** ver a seção da `imem`.
- **`sim/filelist.f`:** aponta para `rtl/memory_front_end/`, pasta que não existe mais.
