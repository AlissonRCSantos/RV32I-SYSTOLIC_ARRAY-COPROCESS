#!/usr/bin/env bash
# ==============================================================================
# run_genus_all.sh — Executa a sintese logica nos 3 tamanhos (2, 4 e 8)
# Mantem toda parametrizacao via variaveis de ambiente ou flags (ROUND_MODE,
# SHIFT_BITS, CLK_PERIOD_NS, MEM_MODE, CORNER, LIB_DIR, SYN_EFFORT) e gera um
# resumo consolidado de PPA em build/synth/ppa_summary.txt.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

"${SCRIPT_DIR}/run_genus.sh" "$@" --all

RMODE="${ROUND_MODE:-0}"
CORNER_VAL="${CORNER:-slow}"
MMODE="${MEM_MODE:-blackbox}"
SUMMARY="${ROOT_DIR}/build/synth/ppa_summary.txt"

mkdir -p "$(dirname "${SUMMARY}")"
{
    echo "================================================================================"
    echo " Resumo de Sintese PPA — soc_top (ROUND_MODE=${RMODE}, CORNER=${CORNER_VAL}, MEM_MODE=${MMODE})"
    echo "================================================================================"
    for n in 2 4 8; do
        rpt_dir="${ROOT_DIR}/build/synth/N${n}_R${RMODE}_${CORNER_VAL}_${MMODE}/reports"
        echo ""
        echo "---- ARRAY_SIZE = ${n} (${n}x${n}) ----"
        if [[ -f "${rpt_dir}/qor.rpt" ]]; then
            cat "${rpt_dir}/qor.rpt"
        else
            echo "(qor.rpt nao encontrado em ${rpt_dir})"
        fi
    done
} > "${SUMMARY}"

echo "Resumo consolidado salvo em: ${SUMMARY}"
