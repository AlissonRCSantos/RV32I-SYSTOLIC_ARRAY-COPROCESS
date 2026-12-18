#!/usr/bin/env bash
set -euo pipefail

FW_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${FW_DIR}/../../../.." && pwd)"

python3 "${REPO_DIR}/scripts/asm.py" "${FW_DIR}/soc_matmul.s" "${FW_DIR}/soc_matmul.hex"
echo "Firmware montado em ${FW_DIR}/soc_matmul.hex ($(wc -l < "${FW_DIR}/soc_matmul.hex") instrucoes)."
