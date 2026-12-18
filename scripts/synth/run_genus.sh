#!/usr/bin/env bash
# ==============================================================================
# Wrapper para rodar sintese logica no Cadence Genus (gsclib045 — 45 nm).
# Suporta parametrizacao via variaveis de ambiente OU flags CLI, e gera a
# filelist automaticamente via gen_filelist.sh antes de invocar o Genus.
#
# Uso (exemplos):
#   ./scripts/synth/run_genus.sh                        # ARRAY_SIZE=4 (padrao)
#   ARRAY_SIZE=8 ROUND_MODE=1 ./scripts/synth/run_genus.sh
#   ./scripts/synth/run_genus.sh -n 8 -r 1 -c 8.0       # via flags CLI
#   ./scripts/synth/run_genus.sh --all                  # roda N=2, 4 e 8
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

RUN_ALL=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --all)
            RUN_ALL=1
            shift
            ;;
        -n|--array-size)
            export ARRAY_SIZE="$2"
            shift 2
            ;;
        -r|--round-mode)
            export ROUND_MODE="$2"
            shift 2
            ;;
        -s|--shift-bits)
            export SHIFT_BITS="$2"
            shift 2
            ;;
        -c|--clk-period)
            export CLK_PERIOD_NS="$2"
            shift 2
            ;;
        -m|--mem-mode)
            export MEM_MODE="$2"
            shift 2
            ;;
        --corner)
            export CORNER="$2"
            shift 2
            ;;
        -e|--effort)
            export SYN_EFFORT="$2"
            shift 2
            ;;
        -l|--lib-dir)
            export LIB_DIR="$2"
            shift 2
            ;;
        -h|--help)
            sed -n '2,12p' "$0"
            exit 0
            ;;
        *)
            echo "ERRO: argumento desconhecido '$1' (use --help)." >&2
            exit 1
            ;;
    esac
done

# Atualiza a filelist lendo rtl/ dinamicamente (a menos que SKIP_FILELIST_GEN=1)
if [[ "${SKIP_FILELIST_GEN:-0}" != "1" ]]; then
    "${SCRIPT_DIR}/gen_filelist.sh"
fi

if ! command -v genus >/dev/null 2>&1; then
    echo "ERRO: comando 'genus' (Cadence Genus) nao encontrado no PATH."
    echo "      Execute este script na maquina/servidor do laboratorio com o ambiente Cadence carregado."
    exit 1
fi

GENUS_VER_STR="$(genus -version 2>&1 | head -n 1 || true)"
echo ">>> Versao detectada do Cadence Genus: ${GENUS_VER_STR:-desconhecida}"

run_one() {
    local n="$1"
    local rmode="${ROUND_MODE:-0}"
    local corner="${CORNER:-slow}"
    local mmode="${MEM_MODE:-blackbox}"
    local out_dir="${ROOT_DIR}/build/synth/N${n}_R${rmode}_${corner}_${mmode}"
    mkdir -p "${out_dir}"

    echo ">>> Rodando Cadence Genus (gsclib045): ARRAY_SIZE=${n}, ROUND_MODE=${rmode}, SHIFT_BITS=${SHIFT_BITS:-0}, CORNER=${corner}, CLK=${CLK_PERIOD_NS:-10.0}ns, MEM_MODE=${mmode}"
    ARRAY_SIZE="${n}" \
    ROUND_MODE="${rmode}" \
    SHIFT_BITS="${SHIFT_BITS:-0}" \
    CLK_PERIOD_NS="${CLK_PERIOD_NS:-10.0}" \
    CORNER="${corner}" \
    MEM_MODE="${mmode}" \
    SYN_EFFORT="${SYN_EFFORT:-medium}" \
    LIB_DIR="${LIB_DIR:-${ROOT_DIR}/libs}" \
    OUT_DIR="${out_dir}" \
    genus -batch -files "${SCRIPT_DIR}/genus_soc_top.tcl" \
        -log "${out_dir}/genus.log" \
        -cmd "${out_dir}/genus.cmd"
}

if [[ "${RUN_ALL}" -eq 1 ]]; then
    for n in 2 4 8; do
        run_one "${n}"
    done
    echo ">>> Todas as 3 configuracoes (2x2, 4x4, 8x8) sintetizadas em build/synth/."
else
    run_one "${ARRAY_SIZE:-4}"
fi
