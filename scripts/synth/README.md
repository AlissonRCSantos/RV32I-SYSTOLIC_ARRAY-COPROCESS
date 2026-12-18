# Síntese Lógica — Cadence Genus (`soc_top` / GPDK045 `gsclib045`)

Scripts parametrizados para sintetizar o `soc_top` (`core_rv32i` + `memory_front_end` + `dma_controller` + `systolic_coprocessor`) na tecnologia **Cadence GPDK045 (`gsclib045` — 45 nm)**, nas 3 configurações exigidas (`ARRAY_SIZE = 2, 4, 8`), com foco em **desempenho (100 MHz) e eficiência energética**.

## Estrutura

| Arquivo | Função |
| :--- | :--- |
| `gen_filelist.sh` | Varre dinamicamente os diretórios em `rtl/` (excluindo `rtl/integração_parcial/`) e gera `rtl_files.f` em ordem bottom-up. |
| `rtl_files.f` | Lista ordenada de todos os 35 arquivos RTL sintetizáveis do `soc_top` (atualizada automaticamente por `gen_filelist.sh`). |
| `constraints.sdc` | Clock de **100 MHz** (`10.0 ns`), *uncertainty* (`0.30`/`0.10 ns`), *clock transition* (`0.10 ns`), *false path* em `rst_n_i` e DRCs calibradas para a tabela da `slow_vdd1v0_basicCells.lib` (`max_transition 0.25 ns`, `max_capacitance 0.20 pF`, `max_fanout 16`). |
| `genus_soc_top.tcl` | Script Cadence Genus compatível com **Common UI / Stylus (16.x–23.x+)** e **Legacy UI**, com detecção de versão (`version.rpt`), leitura da filelist, parametrização do `soc_top`, carregamento de `slow_vdd1v0_basicCells.lib` + `gsclib045_tech.lef` antes de `gsclib045_macro.lef`, prevenção de *dead-logic elimination*, preservação hierárquica e **clock gating** (`TLATNCAX*`). |
| `run_genus.sh` | Executa a síntese de uma configuração (ou `--all` para `2, 4, 8`), aceitando parâmetros por variáveis de ambiente ou flags CLI e regenerando `rtl_files.f`. |
| `run_genus_all.sh` | Executa a síntese completa nos 3 tamanhos (`ARRAY_SIZE = 2, 4, 8`) e consolida o resumo de QoR/PPA em `build/synth/ppa_summary.txt`. |

## Onde colocar as bibliotecas (`gsclib045`)

Extraia a pasta `sintese` contendo `LIB/` e `LEF/` dentro de `libs/` na raiz do repositório:

```text
libs/
├── LEF/
│   ├── gsclib045_tech.lef
│   └── gsclib045_macro.lef
└── LIB/
    ├── slow_vdd1v0_basicCells.lib
    ├── fast_vdd1v0_basicCells.lib
    ├── slow_vdd1v0_basicCells.v
    └── fast_vdd1v0_basicCells.v
```

*(A pasta `libs/` está no `.gitignore` para não subir os arquivos da PDK no GitHub. Se preferir manter em outro diretório, basta passar `LIB_DIR=/caminho/da/pasta/sintese` ou `-l /caminho/da/pasta/sintese`.)*

## Como executar (no servidor com Cadence Genus)

```bash
# 1. (Opcional) Apenas regenerar a filelist lendo rtl/
./scripts/synth/gen_filelist.sh

# 2. Sintetizar os 3 tamanhos (2x2, 4x4 e 8x8) e gerar ppa_summary.txt:
./scripts/synth/run_genus_all.sh

# 3. Ou via variáveis de ambiente (como no fluxo original):
ARRAY_SIZE=8 ROUND_MODE=1 CLK_PERIOD_NS=10.0 CORNER=slow MEM_MODE=blackbox ./scripts/synth/run_genus.sh

# 4. Ou via flags CLI:
./scripts/synth/run_genus.sh -n 8 -r 1 -c 10.0 -m blackbox -l /caminho/sintese
```

### Modos de memória (`MEM_MODE`)
- `blackbox` *(padrão recomendado)*: marca `imem` e `dual_port_ram` como *blackboxes* para que a comparação de área/potência/timing evidencie o impacto real de `ARRAY_SIZE = 2, 4, 8` sem sintetizar 524 mil flip-flops de RAM.
- `small`: sintetiza `imem` e `dual_port_ram` com `64` palavras (sem *blackboxes*).
- `full`: sintetiza os tamanhos completos (`IMEM_WORDS=4096`, `DMEM_WORDS=16384`).

## Relatórios gerados

Em `build/synth/N<N>_R<R>_<CORNER>_<MEM_MODE>/`:
- `reports/version.rpt` — versão detectada do Genus e parâmetros utilizados
- `reports/area.rpt` — área hierárquica (`soc_top`, `u_core`, `u_mem_fe`, `u_dma`, `u_coproc`, `u_array`)
- `reports/timing_setup.rpt` e `reports/timing_summary.rpt` — slack de setup e caminho crítico
- `reports/qor.rpt` — resumo de QoR ($F_{\text{max}}$, área total, contagem de instâncias)
- `reports/power.rpt` e `reports/clock_gating.rpt` — potência dinâmica/estática e inserção de *clock gating* (`TLATNCAX*`)
- `reports/gates.rpt` — contagem e tipos de células
- `outputs/soc_top_N<N>_netlist.v`, `.sdc`, `.sdf` — netlist e arquivos pós-síntese
