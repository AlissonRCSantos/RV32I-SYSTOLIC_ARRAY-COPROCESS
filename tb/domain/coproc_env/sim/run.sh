#!/bin/bash
# Uso: sim/run.sh [opcoes]
#   -t TESTE       (default coproc_sanity_test)
#   -n ARRAY_SIZE  (2, 4 ou 8; default 4)
#   -r ROUND_MODE  (0 ou 1; default 0)
#   -s SHIFT_BITS  (default 0)
#   -S SEED        (default 1)
#   -v VERBOSIDADE (default UVM_MEDIUM; UVM_HIGH mostra o trace dos monitores)
#   -c             coleta cobertura funcional (xrun -coverage functional)
#   -w             gera waveform SHM (SimVision)
#   -d             usa o modelo nativo SV (+define+COPROC_NO_DPI, sem Python/DPI-C)
#   -x             apenas compila/elabora (sem simular)
# Variaveis: REPO (raiz do repositorio do RTL), SIMDIR (default sim/out)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/../../.." && pwd)}
TEST=coproc_sanity_test; N=4; RM=0; SB=0; SEED=1; VERB=UVM_MEDIUM; COV=0; WAVES=0; NODPI=0; ELAB=0
while getopts "t:n:r:s:S:v:cwdx" o; do
  case $o in
    t) TEST=$OPTARG;;
    n) N=$OPTARG;;
    r) RM=$OPTARG;;
    s) SB=$OPTARG;;
    S) SEED=$OPTARG;;
    v) VERB=$OPTARG;;
    c) COV=1;;
    w) WAVES=1;;
    d) NODPI=1;;
    x) ELAB=1;;
  esac
done

CFG=N${N}_r${RM}_s${SB}
OUT=${SIMDIR:-$ENV_DIR/sim/out}/${TEST}_${CFG}_s${SEED}
mkdir -p "$OUT"; cd "$OUT"
export REPO ENV=$ENV_DIR
export COPROC_PY_PATH=$ENV_DIR/dpi

OPTS=(-64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps -access +rwc -top coproc_uvm_tb
      -defparam coproc_uvm_tb.ARRAY_SIZE=$N
      -defparam coproc_uvm_tb.ROUND_MODE=$RM
      -defparam coproc_uvm_tb.SHIFT_BITS=$SB
      -f "$ENV_DIR/sim/files_rtl.f"
      -f "$ENV_DIR/sim/files_agents.f"
      -f "$ENV_DIR/sim/files_env.f"
      +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB -svseed $SEED -l run.log)

if [ $NODPI -eq 1 ]; then
  OPTS+=(+define+COPROC_NO_DPI)
else
  "$ENV_DIR/dpi/build_dpi.sh" >/dev/null
  OPTS+=(-sv_lib "$ENV_DIR/dpi/libcoproc_dpi.so")
fi

[ $COV -eq 1 ]   && OPTS+=(-coverage functional -covoverwrite -covtest "${TEST}_${CFG}_s${SEED}")
[ $WAVES -eq 1 ] && OPTS+=(-input "$ENV_DIR/sim/shm.tcl")
[ $ELAB -eq 1 ]  && OPTS+=(-elaborate)

xrun "${OPTS[@]}"
echo "-------- $TEST $CFG seed=$SEED --------"
grep -E "COPROC_SB_SUMMARY|COPROC_COV|TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -8
