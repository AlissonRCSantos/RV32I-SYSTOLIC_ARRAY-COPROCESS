# Síntese Lógica — Cadence Genus (`soc_top` / GPDK045 `gsclib045`)

Scripts parametrizados para sintetizar o `soc_top` (`core_rv32i` + `memory_front_end` + `dma_controller` + `systolic_coprocessor`) na tecnologia **Cadence GPDK045 (`gsclib045` — 45 nm)**, nas 3 configurações exigidas (`ARRAY_SIZE = 2, 4, 8`), com foco em **desempenho (100 MHz) e eficiência energética**.

## Estrutura

| Arquivo | Função |
| :--- | :--- |
| `rtl_files.f` | Lista ordenada de todos os 35 arquivos RTL sintetizáveis do `soc_top`. |
| `constraints.sdc` | Clock de **100 MHz** (`10.0 ns`), *uncertainty* (`0.30`/`0.10 ns`), *clock transition* (`0.10 ns`), *false path* em `rst_n_i` e DRCs calibradas para a tabela da `slow_vdd1v0_basicCells.lib` (`max_transition 0.25 ns`, `max_capacitance 0.20 pF`, `max_fanout 16`). |
| `genus_soc_top.tcl` | Script Cadence Genus (Common UI / Stylus) parametrizável: carrega `LIB/slow_vdd1v0_basicCells.lib` (padrão *worst-case* setup: `0.9 V`, `125 °C`), `LEF/gsclib045_tech.lef` **antes** de `LEF/gsclib045_macro.lef`, evita *dead-logic elimination*, preserva hierarquia e habilita **clock gating** (`TLATNCAX*`). |
| `run_genus.sh` | Script de automação para rodar uma configuração ou todas (`2×2`, `4×4`, `8×8`). |

## Onde colocar as bibliotecas do Drive (`gsclib045`)

Extraia a pasta `sintese` do Drive (contendo `LIB/` e `LEF/`) dentro de `libs/` na raiz do repositório:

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

*(A pasta `libs/` está no `.gitignore` para não subir os arquivos da PDK no GitHub. Se preferir manter em outro diretório, basta passar `LIB_DIR=/caminho/da/pasta/sintese`.)*

## Como executar (no servidor com Cadence Genus)

```bash
# Sintetizar todas as 3 configurações obrigatórias (2x2, 4x4 e 8x8) no corner slow (100 MHz):
./scripts/synth/run_genus.sh --all

# Ou uma configuração específica:
ARRAY_SIZE=4 ROUND_MODE=0 CORNER=slow CLK_PERIOD_NS=10.0 MEM_MODE=blackbox ./scripts/synth/run_genus.sh

# Apontando para outra pasta com LIB/ e LEF/:
LIB_DIR=/caminho/sintese ./scripts/synth/run_genus.sh --all
```

### Modos de memória (`MEM_MODE`)
- `blackbox` *(padrão recomendado)*: marca `imem` e `dual_port_ram` como *blackboxes* para que a comparação de área/potência/timing evidencie o impacto real de `ARRAY_SIZE = 2, 4, 8` sem sintetizar 524 mil flip-flops de RAM.
- `small`: sintetiza `imem` e `dual_port_ram` com `64` palavras (sem *blackboxes*).
- `full`: sintetiza os tamanhos completos (`IMEM_WORDS=4096`, `DMEM_WORDS=16384`).

## Relatórios gerados

Em `build/synth/N<N>_R<R>_<CORNER>_<MEM_MODE>/`:
- `reports/area.rpt` — área hierárquica (`soc_top`, `u_core`, `u_mem_fe`, `u_dma`, `u_coproc`, `u_array`)
- `reports/timing_setup.rpt` e `reports/qor.rpt` — slack de setup e caminho crítico ($F_{\text{max}} = \frac{1}{10\,\text{ns} - \text{slack}}$)
- `reports/power.rpt` e `reports/clock_gating.rpt` — potência dinâmica, estática (*leakage*) e eficiência do *clock gating* (`TLATNCAX*`)
- `reports/gates.rpt` — contagem e tipos de células
- `outputs/soc_top_N<N>_netlist.v`, `.sdc`, `.sdf` — netlist e arquivos pós-síntese (para simulação gate-level com `slow_vdd1v0_basicCells.v`)
