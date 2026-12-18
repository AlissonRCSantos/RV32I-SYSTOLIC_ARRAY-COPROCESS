#!/usr/bin/env bash
# Simula o soc_top completo (firmware + core + DMA + coprocessador) em ARRAY_SIZE = 2, 4 e 8.
# Monta o firmware, gera A, B e o C esperado, roda e compara. Requer Icarus Verilog e python3.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
mkdir -p "${BUILD_DIR}"

RTL=(
    "${ROOT_DIR}"/rtl/core_rv32i/*.v
    "${ROOT_DIR}"/rtl/dma/*.sv
    "${ROOT_DIR}/rtl/memory_front_end/memory_decoder.v"
    "${ROOT_DIR}/rtl/memory_front_end/ram_read_latency_adapter.v"
    "${ROOT_DIR}/rtl/memory_ram/bus_arbiter.v"
    "${ROOT_DIR}/rtl/memory_ram/dual_port_ram.v"
    "${ROOT_DIR}/rtl/memory_front_end/memory_front_end.v"
    "${ROOT_DIR}"/rtl/coprocessor/*.v
    "${ROOT_DIR}/rtl/soc/imem.v"
    "${ROOT_DIR}/rtl/soc/soc_top.v"
)

echo "[1/2] Montando o firmware"
python3 "${ROOT_DIR}/scripts/asm.py" "${ROOT_DIR}/programs/firmware_matmul.s" "${BUILD_DIR}/firmware_matmul.hex"

echo "[2/2] Simulando o SoC"
FAILS=0
for N in 2 4 8; do
    python3 "${ROOT_DIR}/scripts/gen_soc_data.py" "${N}" "${N}" "${BUILD_DIR}/dmem_N${N}.hex" "${BUILD_DIR}/golden_N${N}.hex"
    iverilog -g2012 -Wall -s tb_soc_top \
        -P tb_soc_top.N="${N}" \
        -P tb_soc_top.IMEM_HEX=\"firmware_matmul.hex\" \
        -P tb_soc_top.DMEM_HEX=\"dmem_N${N}.hex\" \
        -P tb_soc_top.GOLDEN_HEX=\"golden_N${N}.hex\" \
        -o "${BUILD_DIR}/tb_soc_top_N${N}.vvp" "${RTL[@]}" "${ROOT_DIR}/tb/tb_soc_top.v"
    OUT="$(cd "${BUILD_DIR}" && vvp -n "tb_soc_top_N${N}.vvp" && mv tb_soc_top.vcd "tb_soc_top_N${N}.vcd")"
    echo "${OUT}" | grep -E "^(==|PASS|FAIL)"
    grep -q "^PASS" <<< "${OUT}" || FAILS=$((FAILS + 1))
done

if [ "${FAILS}" -ne 0 ]; then
    echo "Simulacao com ${FAILS} falha(s)."
    exit 1
fi
echo "Todas as simulacoes passaram. Waveforms em ${BUILD_DIR}/tb_soc_top_N*.vcd"
