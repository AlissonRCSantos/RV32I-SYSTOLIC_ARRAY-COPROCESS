#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
RTL_DIR="${PROJ_ROOT}/rtl"
LIB_DIR="${PROJ_ROOT}/scripts/libs"
BUILD_ROOT="${PROJ_ROOT}/build"
SDC_FILE="${SCRIPT_DIR}/constraints/constraints_top.sdc"
STUBS_DIR="${SCRIPT_DIR}/stubs"

# --- Valores Padrão ---
TOP_MODULE="soc_top"
ARRAY_SIZE=4
ROUND_MODE=0
SHIFT_BITS=0
DATA_WIDTH=32
ADDR_WIDTH=32
IMEM_WORDS=4096
DMEM_WORDS=16384
FREQ_MHZ=100
LIB_FILES="slow_vdd1v0_basicCells.lib"
EFFORT="high"
MEM_MODE="blackbox"
CLOCK_GATING="true"
RUN_GUI=0

usage() {
    cat <<EOF
Uso:
  $(basename "$0") [opcoes]
  $(basename "$0") clean

Comandos:
  clean                       Remove o diretorio build/ na raiz do projeto

Opcoes de Parametrizacao (soc_top):
  --array-size <2|4|8>        Dimensao da matriz sistolica (padrao: ${ARRAY_SIZE})
  --round-mode <0|1>          0=Truncamento, 1=Arredondamento (padrao: ${ROUND_MODE})
  --shift-bits <int>          Deslocamento a direita na saida (padrao: ${SHIFT_BITS})
  --data-width <int>          Largura de dados em bits (padrao: ${DATA_WIDTH})
  --addr-width <int>          Largura de endereco em bits (padrao: ${ADDR_WIDTH})
  --imem-words <int>          Palavras da IMEM (padrao: ${IMEM_WORDS})
  --dmem-words <int>          Palavras da DMEM (padrao: ${DMEM_WORDS})

Opcoes de Sintese e Biblioteca:
  --freq <MHz>                Frequencia alvo do clock em MHz (padrao: ${FREQ_MHZ})
  --lib "<arq1.lib ...>"      Biblioteca(s) em scripts/libs/ (padrao: ${LIB_FILES})
  --effort <low|medium|high>  Esforco de sintese/potencia (padrao: ${EFFORT})
  --mem-mode <blackbox|synth> Tratamento de memorias (padrao: ${MEM_MODE})
  --no-clock-gating           Desabilita insercao automatica de clock gating
  --gui                       Mantem o Genus aberto em interface grafica ao final
  -h, --help                  Exibe esta ajuda
EOF
}

# --- Subcomando clean ---
if [[ "${1:-}" == "clean" ]]; then
    if [[ -d "$BUILD_ROOT" ]]; then
        rm -rf "$BUILD_ROOT"
        echo "[CLEAN] Diretorio removido: $BUILD_ROOT"
    else
        echo "[CLEAN] Nada para limpar ($BUILD_ROOT nao existe)."
    fi
    exit 0
fi

# --- Parsing de Argumentos ---
while [[ $# -gt 0 ]]; do
    case "$1" in
        --array-size)      ARRAY_SIZE="$2"; shift 2 ;;
        --round-mode)      ROUND_MODE="$2"; shift 2 ;;
        --shift-bits)      SHIFT_BITS="$2"; shift 2 ;;
        --data-width)      DATA_WIDTH="$2"; shift 2 ;;
        --addr-width)      ADDR_WIDTH="$2"; shift 2 ;;
        --imem-words)      IMEM_WORDS="$2"; shift 2 ;;
        --dmem-words)      DMEM_WORDS="$2"; shift 2 ;;
        --freq)            FREQ_MHZ="$2";   shift 2 ;;
        --lib)             LIB_FILES="$2";  shift 2 ;;
        --effort)          EFFORT="$2";     shift 2 ;;
        --mem-mode)        MEM_MODE="$2";   shift 2 ;;
        --no-clock-gating) CLOCK_GATING="false"; shift ;;
        --gui)             RUN_GUI=1;       shift ;;
        -h|--help)         usage; exit 0 ;;
        *)
            echo "[ERRO] Opcao desconhecida: $1" >&2
            usage
            exit 1
            ;;
    esac
done

# --- Validações Básicas ---
if [[ "$MEM_MODE" != "blackbox" && "$MEM_MODE" != "synth" ]]; then
    echo "[ERRO] --mem-mode deve ser 'blackbox' ou 'synth'." >&2
    exit 1
fi

if [[ "$EFFORT" != "low" && "$EFFORT" != "medium" && "$EFFORT" != "high" ]]; then
    echo "[ERRO] --effort deve ser 'low', 'medium' ou 'high'." >&2
    exit 1
fi

for lib in $LIB_FILES; do
    if [[ ! -f "${LIB_DIR}/${lib}" ]]; then
        echo "[ERRO] Biblioteca nao encontrada: ${LIB_DIR}/${lib}" >&2
        exit 1
    fi
done

if ! command -v genus >/dev/null 2>&1; then
    echo "[ERRO] Executavel 'genus' nao encontrado no PATH. Carregue o ambiente Cadence antes." >&2
    exit 1
fi

# Converte frequência (MHz) em período (ns) com 4 casas decimais
CLK_PERIOD="$(awk -v f="$FREQ_MHZ" 'BEGIN { printf "%.4f", 1000.0 / f }')"

# --- Preparação do Diretório build/ na Raiz ---
LIB_TAG="$(basename "${LIB_FILES%% *}" .lib)"
RUN_TAG="${TOP_MODULE}_N${ARRAY_SIZE}_R${ROUND_MODE}_S${SHIFT_BITS}_${FREQ_MHZ}MHz_${MEM_MODE}_${LIB_TAG}"
BUILD_RUN_DIR="${BUILD_ROOT}/${RUN_TAG}"
RPT_DIR="${BUILD_RUN_DIR}/reports"
OUT_DIR="${BUILD_RUN_DIR}/outputs"
LOG_DIR="${BUILD_RUN_DIR}/logs"
FILELIST_PATH="${BUILD_RUN_DIR}/filelist.f"

mkdir -p "$RPT_DIR" "$OUT_DIR" "$LOG_DIR"

# --- Geração Obrigatória do filelist.f ---
bash "${SCRIPT_DIR}/gen_filelist.sh" \
    "$RTL_DIR" \
    "$FILELIST_PATH" \
    "$MEM_MODE" \
    "$STUBS_DIR" \
    "$TOP_MODULE"

# --- Exportação de Variáveis para o Genus e SDC ---
export TOP_MODULE LIB_DIR RTL_DIR LIB_FILES FILELIST_PATH SDC_FILE RPT_DIR OUT_DIR
export ARRAY_SIZE ROUND_MODE SHIFT_BITS DATA_WIDTH ADDR_WIDTH IMEM_WORDS DMEM_WORDS
export CLK_PERIOD EFFORT MEM_MODE CLOCK_GATING RUN_GUI

echo "============================================================"
echo " Iniciando Sintese Cadence Genus — ${TOP_MODULE}"
echo "------------------------------------------------------------"
echo " Build Dir  : ${BUILD_RUN_DIR}"
echo " Params     : ARRAY_SIZE=${ARRAY_SIZE}, ROUND_MODE=${ROUND_MODE}, SHIFT_BITS=${SHIFT_BITS}"
echo " Clock Alvo : ${FREQ_MHZ} MHz (Periodo = ${CLK_PERIOD} ns)"
echo " Biblioteca : ${LIB_FILES}"
echo " Mem Mode   : ${MEM_MODE} | Effort: ${EFFORT} | Clock Gating: ${CLOCK_GATING}"
echo "============================================================"

# Executa dentro de BUILD_RUN_DIR para conter logs, fv/ e temporarios do Genus
cd "$BUILD_RUN_DIR"

GENUS_ARGS=(-files "${SCRIPT_DIR}/genus_synth.tcl" -log "${LOG_DIR}/genus")
if [[ "$RUN_GUI" -eq 0 ]]; then
    GENUS_ARGS=(-batch "${GENUS_ARGS[@]}")
fi

genus "${GENUS_ARGS[@]}"

if [[ ! -s "${OUT_DIR}/${TOP_MODULE}_netlist.v" ]]; then
    echo "[ERRO] Sintese falhou: netlist nao foi gerada. Verifique ${LOG_DIR}/genus.log" >&2
    exit 1
fi

echo "[OK] Sintese concluida. Relatorios em: ${RPT_DIR}"