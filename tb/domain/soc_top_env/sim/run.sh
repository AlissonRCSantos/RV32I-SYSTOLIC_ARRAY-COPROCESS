#!/bin/bash
# Uso: sim/run.sh [opcoes]
#   -t TESTE       (default soc_sanity_identity_test)
#   -S SEED        (default 1)
#   -N ARRAY_SIZE  (2, 4 ou 8; default 4)
#   -r ROUND_MODE  (0 ou 1; default 0)
#   -s SHIFT_BITS  (default 0)
#   -v VERBOSIDADE (default UVM_MEDIUM)
#   -c             coleta cobertura funcional (xrun -coverage functional)
#   -w             gera waveform SHM (SimVision)
#   -d             usa modelo nativo SV (+define+SOC_NO_DPI, sem Python/DPI-C)
#   -e             injeta falha em C[0][0] (+SOC_INJECT_ERR) para demonstrar TEST FAIL
#   -x             apenas compila/elabora (sem simular)
# Variaveis: REPO (raiz do repositorio), SIMDIR (default sim/out), NUM_OPS (para random)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/../../.." && pwd)}
TEST=soc_sanity_identity_test; SEED=1; N=4; RMODE=0; SBITS=0; VERB=UVM_MEDIUM
COV=0; WAVES=0; NODPI=0; INJ=0; ELAB=0
while getopts "t:S:N:r:s:v:cwdex" o; do
  case $o in
    t) TEST=$OPTARG;;
    S) SEED=$OPTARG;;
    N) N=$OPTARG;;
    r) RMODE=$OPTARG;;
    s) SBITS=$OPTARG;;
    v) VERB=$OPTARG;;
    c) COV=1;;
    w) WAVES=1;;
    d) NODPI=1;;
    e) INJ=1;;
    x) ELAB=1;;
  esac
done

FW_HEX="$ENV_DIR/firmware/soc_matmul.hex"
if [ ! -f "$FW_HEX" ] || [ "$ENV_DIR/firmware/soc_matmul.s" -nt "$FW_HEX" ]; then
  "$ENV_DIR/firmware/build_fw.sh" >/dev/null
fi

OUT=${SIMDIR:-$ENV_DIR/sim/out}/${TEST}_N${N}_s${SEED}
mkdir -p "$OUT"; cd "$OUT"
export REPO ENV=$ENV_DIR
export SOC_PY_PATH=$ENV_DIR/dpi

OPTS=(-64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps -access +rwc -top soc_top_uvm_tb
      -defparam "soc_top_uvm_tb.ARRAY_SIZE=$N"
      -defparam "soc_top_uvm_tb.ROUND_MODE=$RMODE"
      -defparam "soc_top_uvm_tb.SHIFT_BITS=$SBITS"
      -f "$ENV_DIR/sim/files_rtl.f"
      -f "$ENV_DIR/sim/files_agents.f"
      -f "$ENV_DIR/sim/files_env.f"
      +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB -svseed $SEED
      "+FW_HEX=$FW_HEX"
      -l run.log)

if [ -n "${NUM_OPS:-}" ]; then
  OPTS+=("+NUM_OPS=$NUM_OPS")
fi

if [ $NODPI -eq 1 ]; then
  OPTS+=(+define+SOC_NO_DPI)
else
  "$ENV_DIR/dpi/build_dpi.sh" >/dev/null
  OPTS+=(-sv_lib "$ENV_DIR/dpi/libsoc_dpi.so")
fi

[ $COV -eq 1 ]   && OPTS+=(-coverage functional -covoverwrite -covtest "${TEST}_N${N}_s${SEED}")
[ $WAVES -eq 1 ] && OPTS+=(-input "$ENV_DIR/sim/shm.tcl")
[ $INJ -eq 1 ]   && OPTS+=(+SOC_INJECT_ERR)
[ $ELAB -eq 1 ]  && OPTS+=(-elaborate)

xrun "${OPTS[@]}"
echo "-------- $TEST N=$N seed=$SEED --------"
grep -E "SOC_SB_SUMMARY|SOC_COV|TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -6
