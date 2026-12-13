#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
mkdir -p "${BUILD_DIR}"

echo "[1/2] Compilando dma_controller e tb_dma_controller com Icarus Verilog..."
iverilog -g2012 -Wall -o "${BUILD_DIR}/tb_dma_controller.vvp" \
    "${ROOT_DIR}/rtl/dma/dma_regs.sv" \
    "${ROOT_DIR}/rtl/dma/dma_addr_gen.sv" \
    "${ROOT_DIR}/rtl/dma/dma_mem_if.sv" \
    "${ROOT_DIR}/rtl/dma/dma_axi_master.sv" \
    "${ROOT_DIR}/rtl/dma/dma_fsm.sv" \
    "${ROOT_DIR}/rtl/dma/dma_controller.sv" \
    "${ROOT_DIR}/tb/tb_dma_controller.sv"

echo "[2/2] Executando simulacao..."
(cd "${BUILD_DIR}" && vvp tb_dma_controller.vvp)

echo "Waveform gerado em: ${BUILD_DIR}/tb_dma_controller.vcd"
