#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
mkdir -p "${BUILD_DIR}"

echo "[1/3] Compilando memory_decoder e memory_front_end com Icarus Verilog..."
iverilog -g2001 -Wall -s tb_memory_decoder -o "${BUILD_DIR}/tb_memory_decoder.vvp" \
    "${ROOT_DIR}/rtl/memory_front_end/memory_decoder.v" \
    "${ROOT_DIR}/tb/tb_memory_decoder.v"

iverilog -g2001 -Wall -s tb_memory_front_end -o "${BUILD_DIR}/tb_memory_front_end.vvp" \
    "${ROOT_DIR}"/rtl/dma/*.sv \
    "${ROOT_DIR}/rtl/memory_front_end/memory_decoder.v" \
    "${ROOT_DIR}/rtl/memory_front_end/ram_read_latency_adapter.v" \
    "${ROOT_DIR}/rtl/memory_ram/bus_arbiter.v" \
    "${ROOT_DIR}/rtl/memory_front_end/memory_front_end.v" \
    "${ROOT_DIR}/tb/tb_memory_front_end.v"

echo "[2/3] Executando simulacoes..."
cd "${BUILD_DIR}"
RESULT="$(vvp -n tb_memory_decoder.vvp; vvp -n tb_memory_front_end.vvp)"
echo "${RESULT}"

echo "[3/3] Waveform gerado em: ${BUILD_DIR}/tb_memory_front_end.vcd"
if grep -q "FAIL" <<< "${RESULT}" || [ "$(grep -c '^PASS' <<< "${RESULT}")" -ne 2 ]; then
    echo "Simulacao com falhas."
    exit 1
fi
