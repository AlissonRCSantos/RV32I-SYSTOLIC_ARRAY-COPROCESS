#!/bin/bash
# Uso: sim/run.sh [opcoes]
#   -t TESTE   (default coproc_dma_sanity_test)     -n ARRAY_SIZE (2|4|8, default 4)
#   -r ROUND_MODE (0|1, default 0)                  -s SHIFT_BITS (default 0)
#   -S SEED (default 1)                             -v VERBOSIDADE (default UVM_MEDIUM)
#   -c  coleta cobertura funcional (xrun -coverage functional)
#   -w  gera waveform SHM (SimVision)               -d  usa modelo nativo SV (sem DPI/Python)
#   -x  apenas compila/elabora (sem simular)
# Variaveis: REPO (raiz do repositorio do RTL; default ..), SIMDIR (default sim/out)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/.." && pwd)}
TEST=coproc_dma_sanity_test; N=4; RM=0; SB=0; SEED=1; VERB=UVM_MEDIUM; COV=0; WAVES=0; NODPI=0; ELAB=0
while getopts "t:n:r:s:S:v:cwdx" o; do
  case $o in t) TEST=$OPTARG;; n) N=$OPTARG;; r) RM=$OPTARG;; s) SB=$OPTARG;; S) SEED=$OPTARG;;
    v) VERB=$OPTARG;; c) COV=1;; w) WAVES=1;; d) NODPI=1;; x) ELAB=1;; esac
done
OUT=${SIMDIR:-$ENV_DIR/sim/out}/${TEST}_N${N}_RM${RM}_SB${SB}_s${SEED}
mkdir -p "$OUT"; cd "$OUT"
export REPO ENV=$ENV_DIR
export COPROC_PY_PATH=$ENV_DIR/dpi

OPTS=(-64bit -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps -access +rwc -top coproc_dma_uvm_tb
      -defparam coproc_dma_uvm_tb.ARRAY_SIZE=$N -defparam coproc_dma_uvm_tb.ROUND_MODE=$RM
      -defparam coproc_dma_uvm_tb.SHIFT_BITS=$SB
      -f "$ENV_DIR/sim/files_rtl.f" -f "$ENV_DIR/sim/files_reuse.f" -f "$ENV_DIR/sim/files_env.f"
      +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB -svseed $SEED -l run.log)
if [ $NODPI -eq 1 ]; then OPTS+=(+define+COPROC_NO_DPI)
else
  "$ENV_DIR/dpi/build_dpi.sh" >/dev/null
  OPTS+=(-sv_lib "$ENV_DIR/dpi/libcoproc_dpi.so")
fi
[ $COV -eq 1 ] && OPTS+=(-coverage functional -covoverwrite -covtest "${TEST}_N${N}_RM${RM}_SB${SB}_s${SEED}")
[ $WAVES -eq 1 ] && OPTS+=(-input "$ENV_DIR/sim/shm.tcl")
[ $ELAB -eq 1 ] && OPTS+=(-elaborate)

xrun "${OPTS[@]}"
echo "-------- $TEST N=$N RM=$RM SB=$SB seed=$SEED --------"
grep -E "TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -4
