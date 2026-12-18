# Guia de Uso — Scripts de Síntese (`soc_top` / Cadence Genus)

Este guia descreve como utilizar os scripts de síntese lógica do `soc_top` localizados em `scripts/synth/`, com suporte à parametrização via terminal, seleção de bibliotecas `.lib`, geração automática de `filelist.f` e limpeza do diretório `build/`.

---

## 1. Estrutura de Diretórios

```text
<raiz_do_projeto>/
├── rtl/                                   # Arquivos Verilog (*.v) do SoC
├── build/                                 # Criado automaticamente na raiz (removido com "clean")
│   └── soc_top_N<N>_R<R>_S<S>_<F>MHz_.../
│       ├── filelist.f                     # Lista de arquivos RTL gerada automaticamente
│       ├── logs/                          # Logs de execução do Cadence Genus
│       ├── reports/                       # Relatórios (timing, power, area, qor, gates, clock gating)
│       └── outputs/                       # Netlist (.v), banco (.db), SDC e SDF
└── scripts/
    ├── libs/                              # Bibliotecas de células padrão (*.lib)
    │   └── slow_vdd1v0_basicCells.lib     # Biblioteca padrão
    └── synth/
        ├── run_synth.sh                   # Script principal (CLI, build e clean)
        ├── gen_filelist.sh                # Gerador automático do filelist.f
        ├── genus_synth.tcl                # Fluxo TCL do Cadence Genus (Desempenho + Potência)
        ├── constraints/
        │   └── constraints_top.sdc        # Constraints de timing (padrão: 100 MHz)
        └── stubs/                         # (Opcional) Stubs blackbox de imem / dual_port_ram
```

---

## 2. Preparação Inicial

Antes da primeira execução, conceda permissão de execução aos scripts Bash e certifique-se de que o ambiente do Cadence Genus esteja carregado no seu terminal (`which genus`):

```bash
chmod +x scripts/synth/run_synth.sh scripts/synth/gen_filelist.sh
```

---

## 3. Opções Disponíveis (`run_synth.sh`)

O script `scripts/synth/run_synth.sh` é o ponto de entrada único. Ele gera o `filelist.f` automaticamente antes de cada síntese e cria uma subpasta dedicada dentro de `build/` na raiz do projeto.

### Comandos
* `./scripts/synth/run_synth.sh clean` — Remove completamente o diretório `build/` na raiz do projeto.
* `./scripts/synth/run_synth.sh --help` — Exibe a ajuda completa no terminal.

### Parâmetros do `soc_top`

| Opção | Valores | Padrão | Descrição |
| :--- | :--- | :---: | :--- |
| `--array-size` | `2`, `4`, `8` | `4` | Dimensão $N \times N$ da matriz sistólica (`ARRAY_SIZE`). |
| `--round-mode` | `0`, `1` | `0` | `0` = Truncamento, `1` = Arredondamento (`ROUND_MODE`). |
| `--shift-bits` | inteiro $\ge 0$ | `0` | Deslocamento à direita na saída da malha (`SHIFT_BITS`). |
| `--data-width` | inteiro | `32` | Largura do barramento de dados (`DATA_WIDTH`). |
| `--addr-width` | inteiro | `32` | Largura do barramento de endereços (`ADDR_WIDTH`). |
| `--imem-words` | inteiro | `4096` | Profundidade da memória de instruções (`IMEM_WORDS`). |
| `--dmem-words` | inteiro | `16384` | Profundidade da memória de dados (`DMEM_WORDS`). |

### Parâmetros de Síntese e Biblioteca

| Opção | Valores | Padrão | Descrição |
| :--- | :--- | :---: | :--- |
| `--freq` | número (MHz) | `100` | Frequência alvo de `clk_i` (convertida para período em `ns`). |
| `--lib` | `"arq.lib ..."` | `slow_vdd1v0_basicCells.lib` | Biblioteca(s) localizadas em `scripts/libs/`. |
| `--effort` | `low`, `medium`, `high` | `high` | Esforço de síntese e otimização de potência. |
| `--mem-mode` | `blackbox`, `synth` | `blackbox` | `blackbox` ignora memórias comportamentais (usa `stubs/` se existirem); `synth` sintetiza tudo. |
| `--no-clock-gating` | *(flag)* | habilitado | Desativa a inserção automática de *clock gating*. |
| `--gui` | *(flag)* | *batch* | Mantém a interface gráfica do Genus aberta após o término. |

---

## 4. Exemplos de Uso

### Síntese Padrão ($4 \times 4$, Truncamento, 100 MHz)
```bash
./scripts/synth/run_synth.sh
```

### Síntese $8 \times 8$ com Arredondamento e Deslocamento de 8 Bits
```bash
./scripts/synth/run_synth.sh --array-size 8 --round-mode 1 --shift-bits 8
```

### Síntese $2 \times 2$ com Frequência Alvo de 125 MHz
```bash
./scripts/synth/run_synth.sh --array-size 2 --freq 125
```

### Selecionando Outra Biblioteca (ou Múltiplas Bibliotecas) em `scripts/libs/`
```bash
# Biblioteca única alternativa
./scripts/synth/run_synth.sh --lib "fast_vdd1v2_basicCells.lib"

# Múltiplas bibliotecas (ex.: standard cells + macro SRAM)
./scripts/synth/run_synth.sh --lib "slow_vdd1v0_basicCells.lib sram_64kb_slow.lib"
```

### Teste Rápido Sintetizando Memórias com Tamanho Reduzido
```bash
./scripts/synth/run_synth.sh --mem-mode synth --imem-words 64 --dmem-words 64 --effort medium
```

### Abrindo a Interface Gráfica (GUI) ao Final da Síntese
```bash
./scripts/synth/run_synth.sh --array-size 4 --gui
```

### Limpando Todos os Arquivos Gerados (`build/`)
```bash
./scripts/synth/run_synth.sh clean
```

---

## 5. Onde Encontrar os Resultados

Após cada execução, os artefatos ficam organizados em `build/<nome_da_configuracao>/`:

* **`reports/report_timing.txt`**: Caminhos críticos e *slack* para a frequência alvo.
* **`reports/report_power.txt`** e **`report_power_hierarchy.txt`**: Potência dinâmica, estática (*leakage*) e detalhamento por módulo.
* **`reports/report_area.txt`** e **`report_gates.txt`**: Área total e contagem de células/portas lógicas.
* **`reports/report_qor.txt`** e **`report_clock_gating.txt`**: Resumo de QoR e eficiência do *clock gating*.
* **`outputs/`**: Netlist pós-síntese (`soc_top_netlist.v`), banco do Genus (`soc_top.db`), `soc_top_sdc.sdc` e `delays.sdf`.