#!/usr/bin/env bash
# Wrapper para rodar sintese logica no Cadence Genus (gsclib045 — 45 nm).
# Uso:
#   ./scripts/synth/run_genus.sh              # roda ARRAY_SIZE=4 (ou valor da env)
#   ARRAY_SIZE=8 ./scripts/synth/run_genus.sh # roda uma configuracao especifica
#   ./scripts/synth/run_genus.sh --all        # roda ARRAY_SIZE = 2, 4 e 8 em sequencia
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

if ! command -v genus >/dev/null 2>&1; then
    echo "ERRO: comando 'genus' (Cadence Genus) nao encontrado no PATH."
    echo "      Execute este script na maquina/servidor do laboratorio com o ambiente Cadence carregado."
    exit 1
fi

run_one() {
    local n="$1"
    local rmode="${ROUND_MODE:-0}"
    local corner="${CORNER:-slow}"
    local mmode="${MEM_MODE:-blackbox}"
    local out_dir="${ROOT_DIR}/build/synth/N${n}_R${rmode}_${corner}_${mmode}"
    mkdir -p "${out_dir}"

    echo ">>> Rodando Cadence Genus (gsclib045): ARRAY_SIZE=${n}, ROUND_MODE=${rmode}, CORNER=${corner}, CLK=${CLK_PERIOD_NS:-10.0}ns, MEM_MODE=${mmode}"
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

if [[ "${1:-}" == "--all" ]]; then
    for n in 2 4 8; do
        run_one "${n}"
    done
    echo ">>> Todas as 3 configuracoes (2x2, 4x4, 8x8) sintetizadas em build/synth/."
else
    run_one "${ARRAY_SIZE:-4}"
fi
