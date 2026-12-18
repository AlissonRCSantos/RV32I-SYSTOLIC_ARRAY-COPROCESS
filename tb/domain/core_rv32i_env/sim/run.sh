#!/bin/bash
# Uso: sim/run.sh [opcoes]
#   -t TESTE       (default core_rv32i_sanity_test)
#   -S SEED        (default 1)
#   -p STALL_PCT   (0..80, sobrescreve stall_pct do teste)
#   -n NUM_INSTRS  (quantidade de instrucoes aleatorias no random_test)
#   -v VERBOSIDADE (default UVM_MEDIUM)
#   -c             coleta cobertura funcional (xrun -coverage functional)
#   -w             gera waveform SHM (SimVision)
#   -d             usa ISS nativo SV (+define+CORE_NO_DPI, sem Python/DPI-C)
#   -e             injeta falha lockstep (+CORE_INJECT_ERR) -> TEST FAIL
#   -x             apenas compila/elabora (sem simular)
# Variaveis: REPO (raiz do repositorio), SIMDIR (default sim/out)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/../../.." && pwd)}
TEST=core_rv32i_sanity_test; SEED=1; VERB=UVM_MEDIUM
STALL_OPT=""; NINSTR_OPT=""
COV=0; WAVES=0; NODPI=0; INJ=0; ELAB=0
while getopts "t:S:p:n:v:cwdex" o; do
  case $o in
    t) TEST=$OPTARG;;
    S) SEED=$OPTARG;;
    p) STALL_OPT="+STALL_PCT=$OPTARG";;
    n) NINSTR_OPT="+NUM_INSTRS=$OPTARG";;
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
export CORE_PY_PATH=$ENV_DIR/dpi

OPTS=(-64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps -access +rwc -top core_rv32i_uvm_tb
      -f "$ENV_DIR/sim/files_rtl.f"
      -f "$ENV_DIR/sim/files_agents.f"
      -f "$ENV_DIR/sim/files_env.f"
      +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB -svseed $SEED -l run.log)

[ -n "$STALL_OPT" ]  && OPTS+=("$STALL_OPT")
[ -n "$NINSTR_OPT" ] && OPTS+=("$NINSTR_OPT")

if [ $NODPI -eq 1 ]; then
  OPTS+=(+define+CORE_NO_DPI)
else
  "$ENV_DIR/dpi/build_dpi.sh" >/dev/null
  OPTS+=(-sv_lib "$ENV_DIR/dpi/libcore_dpi.so")
fi

[ $COV -eq 1 ]   && OPTS+=(-coverage functional -covoverwrite -covtest "${TEST}_s${SEED}")
[ $WAVES -eq 1 ] && OPTS+=(-input "$ENV_DIR/sim/shm.tcl")
[ $INJ -eq 1 ]   && OPTS+=(+CORE_INJECT_ERR)
[ $ELAB -eq 1 ]  && OPTS+=(-elaborate)

xrun "${OPTS[@]}"
echo "-------- $TEST seed=$SEED --------"
grep -E "CORE_SB_SUMMARY|CORE_COV|TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -6
