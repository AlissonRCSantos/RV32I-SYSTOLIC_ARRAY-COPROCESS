#!/usr/bin/env bash
# ==============================================================================
# gen_filelist.sh — Varre rtl/ e monta dinamicamente a filelist de sintese
# Uso:
#   ./scripts/synth/gen_filelist.sh
#   ./scripts/synth/gen_filelist.sh -o /tmp/custom_rtl_files.f
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUT_FILE="${SCRIPT_DIR}/rtl_files.f"

while [[ $# -gt 0 ]]; do
    case "$1" in
        -o|--out)
            OUT_FILE="$2"
            shift 2
            ;;
        -h|--help)
            echo "Uso: $0 [-o|--out CAMINHO_FILELIST]"
            exit 0
            ;;
        *)
            echo "ERRO: opcao desconhecida '$1'" >&2
            exit 1
            ;;
    esac
done

TMP_FILE="$(mktemp)"
trap 'rm -f "${TMP_FILE}"' EXIT

emit_group() {
    local dir="$1"
    shift
    local last_files=("$@")
    local abs_dir="${ROOT_DIR}/${dir}"

    [[ -d "${abs_dir}" ]] || return 0

    local f rel base skip
    while IFS= read -r f; do
        rel="${f#${ROOT_DIR}/}"
        base="$(basename "${f}")"
        skip=0
        for lf in "${last_files[@]:-}"; do
            if [[ -n "${lf}" && "${base}" == "${lf}" ]]; then
                skip=1
                break
            fi
        done
        if [[ ${skip} -eq 0 ]]; then
            echo "${rel}" >> "${TMP_FILE}"
        fi
    done < <(find "${abs_dir}" -maxdepth 1 -type f \( -name "*.v" -o -name "*.sv" \) | LC_ALL=C sort)

    for lf in "${last_files[@]:-}"; do
        [[ -n "${lf}" ]] || continue
        if [[ -f "${abs_dir}/${lf}" ]]; then
            echo "${dir}/${lf}" >> "${TMP_FILE}"
        fi
    done
}

# Ordem bottom-up por subsistema (evita dependencias antes da declaracao)
emit_group "rtl/core_rv32i"     "core_rv32i.v"
emit_group "rtl/dma"            "dma_controller.sv"
emit_group "rtl/memory_ram"
emit_group "rtl/memory_front_end" "memory_front_end.v"
emit_group "rtl/coprocessor"    "systolic_array.v" "systolic_coprocessor.v"

# Qualquer arquivo RTL solto em rtl/ (ex.: retrocompatibilidade)
while IFS= read -r f; do
    rel="${f#${ROOT_DIR}/}"
    echo "${rel}" >> "${TMP_FILE}"
done < <(find "${ROOT_DIR}/rtl" -maxdepth 1 -type f \( -name "*.v" -o -name "*.sv" \) | LC_ALL=C sort)

# Topo sempre por ultimo
emit_group "rtl/soc"            "soc_top.v"

# Garante sem duplicatas preservando a ordem
mkdir -p "$(dirname "${OUT_FILE}")"
{
    echo "# Lista de arquivos RTL sintetizaveis do soc_top (gerada automaticamente por gen_filelist.sh)"
    echo "# Exclui rtl/integracao_parcial (apenas top parcial legado)"
    awk '!seen[$0]++' "${TMP_FILE}"
} > "${OUT_FILE}"

COUNT="$(grep -cve '^[[:space:]]*\(#\|$\)' "${OUT_FILE}")"
echo "Filelist gerada em ${OUT_FILE} (${COUNT} arquivos RTL)."
