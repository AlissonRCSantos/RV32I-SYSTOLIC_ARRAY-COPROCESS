#!/usr/bin/env bash
set -euo pipefail

# Uso: gen_filelist.sh <rtl_dir> <output_filelist> <mem_mode> [stubs_dir] [top_module]
RTL_DIR="${1:?Erro: informe o diretorio RTL}"
OUT_FILE="${2:?Erro: informe o caminho do filelist de saida}"
MEM_MODE="${3:-blackbox}"
STUBS_DIR="${4:-}"
TOP_MODULE="${5:-soc_top}"

# Arquivos de memoria a ignorar quando MEM_MODE=blackbox (ajuste se os nomes mudarem)
MEM_EXCLUDE_REGEX='(^|/)(imem|dmem|dual_port_ram|rom|sram)[^/]*\.v$'

if [[ ! -d "$RTL_DIR" ]]; then
    echo "[ERRO] Diretorio RTL nao encontrado: $RTL_DIR" >&2
    exit 1
fi

mkdir -p "$(dirname "$OUT_FILE")"
: > "$OUT_FILE"

top_file=""
count=0

while IFS= read -r file; do
    base="$(basename "$file")"

    # Ignora testbenches ou arquivos de simulacao dentro de rtl/
    if [[ "$file" =~ (^|/)(tb|sim|verif|bench)(/|$) ]] || [[ "$base" == *_tb.v ]]; then
        continue
    fi

    # Em modo blackbox, exclui os modelos comportamentais de memoria
    if [[ "$MEM_MODE" == "blackbox" ]] && [[ "$file" =~ $MEM_EXCLUDE_REGEX ]]; then
        echo "[FILELIST] Ignorando memoria (modo blackbox): $file"
        continue
    fi

    if [[ "$base" == "${TOP_MODULE}.v" ]]; then
        top_file="$file"
        continue
    fi

    echo "$file" >> "$OUT_FILE"
    count=$((count + 1))
done < <(find "$RTL_DIR" -type f -name "*.v" | LC_ALL=C sort)

# Se houver stubs vazios (apenas portas/parametros) para blackbox, adiciona antes do topo
if [[ "$MEM_MODE" == "blackbox" ]] && [[ -n "$STUBS_DIR" ]] && [[ -d "$STUBS_DIR" ]]; then
    while IFS= read -r stub; do
        echo "$stub" >> "$OUT_FILE"
        count=$((count + 1))
    done < <(find "$STUBS_DIR" -type f -name "*.v" | LC_ALL=C sort)
fi

if [[ -n "$top_file" ]]; then
    echo "$top_file" >> "$OUT_FILE"
    count=$((count + 1))
else
    echo "[AVISO] Arquivo do topo '${TOP_MODULE}.v' nao encontrado em $RTL_DIR." >&2
fi

if [[ "$count" -eq 0 ]]; then
    echo "[ERRO] Nenhum arquivo .v encontrado em $RTL_DIR." >&2
    exit 1
fi

echo "[FILELIST] Gerado com $count arquivo(s) em: $OUT_FILE"