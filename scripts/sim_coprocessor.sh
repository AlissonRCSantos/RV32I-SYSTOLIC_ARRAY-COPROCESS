#!/usr/bin/env bash
# Simula o systolic_coprocessor integrado ao memory_front_end + dual_port_ram.
# Roda o teste unitário do escravo AXI e o teste de sistema em várias configurações
# (ARRAY_SIZE, ROUND_MODE, SHIFT_BITS). Requer Icarus Verilog.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
mkdir -p "${BUILD_DIR}"

RTL=(
    "${ROOT_DIR}"/rtl/dma/*.sv
    "${ROOT_DIR}/rtl/memory_front_end/memory_decoder.v"
    "${ROOT_DIR}/rtl/memory_front_end/ram_read_latency_adapter.v"
    "${ROOT_DIR}/rtl/memory_ram/bus_arbiter.v"
    "${ROOT_DIR}/rtl/memory_ram/dual_port_ram.v"
    "${ROOT_DIR}/rtl/memory_front_end/memory_front_end.v"
    "${ROOT_DIR}"/rtl/coprocessor/*.v
)

# N ROUND_MODE SHIFT_BITS SEED
CONFIGS=(
    "2 0 0 11"
    "4 0 0 22"
    "8 0 0 33"
    "4 1 0 44"
    "4 0 8 55"
    "4 1 8 66"
    "8 1 12 77"
)

FAILS=0

echo "[1/2] Teste unitario do coproc_axi_slave"
iverilog -g2012 -Wall -s tb_coproc_axi_slave -o "${BUILD_DIR}/tb_coproc_axi_slave.vvp" \
    "${ROOT_DIR}/rtl/coprocessor/coproc_axi_slave.v" "${ROOT_DIR}/tb/tb_coproc_axi_slave.v"
OUT="$(cd "${BUILD_DIR}" && vvp -n tb_coproc_axi_slave.vvp)"
echo "${OUT}"
grep -q "^PASS" <<< "${OUT}" || FAILS=$((FAILS + 1))

echo "[2/2] Teste de sistema (memory_front_end + dual_port_ram + coprocessador)"
for cfg in "${CONFIGS[@]}"; do
    read -r N RM SH SEED <<< "${cfg}"
    VVP="${BUILD_DIR}/tb_systolic_coprocessor_N${N}_RM${RM}_SH${SH}.vvp"
    iverilog -g2012 -Wall -s tb_systolic_coprocessor \
        -P tb_systolic_coprocessor.N="${N}" \
        -P tb_systolic_coprocessor.ROUND_MODE="${RM}" \
        -P tb_systolic_coprocessor.SHIFT_BITS="${SH}" \
        -P tb_systolic_coprocessor.SEED="${SEED}" \
        -o "${VVP}" "${RTL[@]}" "${ROOT_DIR}/tb/tb_systolic_coprocessor.v"
    OUT="$(cd "${BUILD_DIR}" && vvp -n "${VVP}")"
    echo "${OUT}" | grep -E "^(==|PASS|FAIL)"
    grep -q "^PASS" <<< "${OUT}" || FAILS=$((FAILS + 1))
done

if [ "${FAILS}" -ne 0 ]; then
    echo "Simulacao com ${FAILS} falha(s)."
    exit 1
fi
echo "Todas as simulacoes passaram."
