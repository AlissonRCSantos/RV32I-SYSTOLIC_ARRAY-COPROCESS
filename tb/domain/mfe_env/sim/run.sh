#!/bin/bash
# Uso: sim/run.sh [opcoes]
#   -t TESTE       (default mfe_decoder_sanity_test)
#   -S SEED        (default 1)
#   -v VERBOSIDADE (default UVM_MEDIUM; use UVM_HIGH para trace dos monitores)
#   -c             coleta cobertura funcional (xrun -coverage functional)
#   -w             gera waveform SHM (SimVision)
#   -d             usa modelo nativo SV (+define+MFE_NO_DPI, sem Python/DPI-C)
#   -e             injeta falha na RAM (+MFE_INJECT_ERR) para demonstrar TEST FAIL
#   -x             apenas compila/elabora (sem simular)
# Variaveis: REPO (raiz do repositorio do RTL), SIMDIR (default sim/out)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/../../.." && pwd)}
TEST=mfe_decoder_sanity_test; SEED=1; VERB=UVM_MEDIUM; COV=0; WAVES=0; NODPI=0; INJ=0; ELAB=0
while getopts "t:S:v:cwdex" o; do
  case $o in
    t) TEST=$OPTARG;;
    S) SEED=$OPTARG;;
    v) VERB=$OPTARG;;
    c) COV=1;;
    w) WAVES=1;;
    d) NODPI=1;;
    e) INJ=1;;
    x) ELAB=1;;
  esac
done

OUT=${SIMDIR:-$ENV_DIR/sim/out}/${TEST}_s${SEED}
mkdir -p "$OUT"; cd "$OUT"
export REPO ENV=$ENV_DIR
export MFE_PY_PATH=$ENV_DIR/dpi

OPTS=(-64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps -access +rwc -top mfe_uvm_tb
      -f "$ENV_DIR/sim/files_rtl.f"
      -f "$ENV_DIR/sim/files_agents.f"
      -f "$ENV_DIR/sim/files_env.f"
      +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB -svseed $SEED -l run.log)

if [ $NODPI -eq 1 ]; then
  OPTS+=(+define+MFE_NO_DPI)
else
  "$ENV_DIR/dpi/build_dpi.sh" >/dev/null
  OPTS+=(-sv_lib "$ENV_DIR/dpi/libmfe_dpi.so")
fi

[ $COV -eq 1 ]   && OPTS+=(-coverage functional -covoverwrite -covtest "${TEST}_s${SEED}")
[ $WAVES -eq 1 ] && OPTS+=(-input "$ENV_DIR/sim/shm.tcl")
[ $INJ -eq 1 ]   && OPTS+=(+MFE_INJECT_ERR)
[ $ELAB -eq 1 ]  && OPTS+=(-elaborate)

xrun "${OPTS[@]}"
echo "-------- $TEST seed=$SEED --------"
grep -E "MFE_SB_SUMMARY|MFE_COV|TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -6
