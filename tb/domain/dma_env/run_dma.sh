#!/usr/bin/env bash
set -euo pipefail

# Configuracoes via variaveis de ambiente
TEST="${TEST:-dma_sanity_test}"
SEED="${SEED:-random}"
GUI="${GUI:-0}"
VERBOSITY="${VERBOSITY:-UVM_LOW}"
RTL_DIR="${RTL_DIR:-../rtl}"   # Ajuste para o diretorio onde esta dma_controller.sv
COV="${COV:-1}"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
export DMA_DPI_DIR="${ROOT_DIR}/env/Dma/dpi"

# Python flags para compilar o wrapper DPI-C
PY_CFLAGS="$(python3-config --cflags)"
PY_LDFLAGS="$(python3-config --ldflags --embed 2>/dev/null || python3-config --ldflags)"

XRUN_OPTS=(
  -64bit
  -sv
  -uvm
  -uvmhome CDNS-1.2
  -timescale 1ns/1ps
  -access +rwc
  -svseed "${SEED}"
  +UVM_TESTNAME="${TEST}"
  +UVM_VERBOSITY="${VERBOSITY}"
  -incdir "${ROOT_DIR}/agents/dma_cfg"
  -incdir "${ROOT_DIR}/agents/dma_mem"
  -incdir "${ROOT_DIR}/agents/dma_axi"
  -incdir "${ROOT_DIR}/env/Dma"
  -incdir "${ROOT_DIR}/tests/Dma"
  -cflags "${PY_CFLAGS}"
  -ldflags "${PY_LDFLAGS}"
)

if [[ "${COV}" == "1" ]]; then
  XRUN_OPTS+=(-coverage U -covoverwrite -covtest "${TEST}")
fi

if [[ "${GUI}" == "1" ]]; then
  XRUN_OPTS+=(+define+DUMP_SHM)
fi

xrun "${XRUN_OPTS[@]}" \
  "${RTL_DIR}/dma_controller.sv" \
  "${ROOT_DIR}/agents/dma_cfg/dma_cfg_if.sv" \
  "${ROOT_DIR}/agents/dma_mem/dma_mem_uvm_if.sv" \
  "${ROOT_DIR}/agents/dma_axi/dma_axi_if.sv" \
  "${ROOT_DIR}/agents/dma_cfg/dma_cfg_pkg.sv" \
  "${ROOT_DIR}/agents/dma_mem/dma_mem_pkg.sv" \
  "${ROOT_DIR}/agents/dma_axi/dma_axi_pkg.sv" \
  "${ROOT_DIR}/env/Dma/dma_env_pkg.sv" \
  "${ROOT_DIR}/tests/Dma/dma_tests_pkg.sv" \
  "${ROOT_DIR}/top/Dma/dma_uvm_tb.sv" \
  "${ROOT_DIR}/env/Dma/dpi/dma_dpi_wrapper.c" \
  "$@"

if [[ "${GUI}" == "1" && -d "waves.shm" ]]; then
  simvision waves.shm &
fi
