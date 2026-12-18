#!/bin/bash
# Alternativa local ao Xcelium: compila e roda o coproc_env no Verilator (>= 5.054, --timing)
# com a UVM adaptada da CHIPS Alliance (branch uvm-2020-3.2-vlt de chipsalliance/uvm-verilator).
# Mesmas opcoes do sim/run.sh (-t -n -r -s -S -v -d -x). Cobertura: so o contador proprio
# do coletor (COPROC_COV); os covergroups sao desligados (+define+COPROC_NO_CG).
# Variaveis: VERILATOR (binario, default "verilator"), UVM_HOME (pasta src/ da UVM),
#            REPO (raiz do repositorio), SIMDIR (default sim/out)
set -e
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
REPO=${REPO:-$(cd "$ENV_DIR/../../.." && pwd)}
VERILATOR=${VERILATOR:-verilator}
: "${UVM_HOME:?defina UVM_HOME com a pasta src/ da UVM para Verilator}"
TEST=coproc_sanity_test; N=4; RM=0; SB=0; SEED=1; VERB=UVM_MEDIUM; NODPI=0; ELAB=0
while getopts "t:n:r:s:S:v:cwdx" o; do
  case $o in
    t) TEST=$OPTARG;; n) N=$OPTARG;; r) RM=$OPTARG;; s) SB=$OPTARG;; S) SEED=$OPTARG;;
    v) VERB=$OPTARG;; d) NODPI=1;; x) ELAB=1;; c|w) ;;
  esac
done

CFG=N${N}_r${RM}_s${SB}
SUF=""; if [ $NODPI -eq 1 ]; then SUF=_nodpi; fi
BUILD=${SIMDIR:-$ENV_DIR/sim/out}/vlt_build_${CFG}${SUF}
OUT=${SIMDIR:-$ENV_DIR/sim/out}/${TEST}_${CFG}_s${SEED}
export REPO ENV=$ENV_DIR
export COPROC_PY_PATH=$ENV_DIR/dpi

expand() { sed -e "s#\$REPO#$REPO#g" -e "s#\$ENV#$ENV_DIR#g" "$1" | grep -v '^\s*//' ; }
SRCS=$( { expand "$ENV_DIR/sim/files_rtl.f"; expand "$ENV_DIR/sim/files_agents.f"; expand "$ENV_DIR/sim/files_env.f"; } )

# Recompila so se algum fonte mudou
STAMP="$BUILD/obj_dir/Vcoproc_uvm_tb"
NEED=1
if [ -x "$STAMP" ]; then
  NEED=0
  for f in $(echo "$SRCS" | grep -v '^+incdir' ) $(find "$ENV_DIR" -name '*.svh' -o -name '*.c'); do
    [ "$f" -nt "$STAMP" ] && NEED=1 && break
  done
fi
if [ $NEED -eq 1 ]; then
  mkdir -p "$BUILD"; cd "$BUILD"
  DPI=()
  if [ $NODPI -eq 1 ]; then DPI=(+define+COPROC_NO_DPI)
  else DPI=("$ENV_DIR/dpi/coproc_dpi_wrapper.c" -CFLAGS "$(python3-config --includes)" -LDFLAGS "$(python3-config --ldflags --embed)"); fi
  echo "[run_verilator] compilando $CFG (alguns minutos)..."
  "$VERILATOR" --binary --timing -j 0 --top-module coproc_uvm_tb -o Vcoproc_uvm_tb \
    -Wno-fatal -Wno-lint -Wno-style -Wno-COVERIGN -Wno-CONSTRAINTIGN \
    +define+UVM_NO_DPI +define+COPROC_NO_CG +incdir+"$UVM_HOME" "$UVM_HOME/uvm_pkg.sv" \
    -GARRAY_SIZE=$N -GROUND_MODE=$RM -GSHIFT_BITS=$SB \
    $(echo "$SRCS" | tr '\n' ' ') "${DPI[@]}" > build.log 2>&1 || { tail -30 build.log; exit 1; }
fi
[ $ELAB -eq 1 ] && exit 0

mkdir -p "$OUT"; cd "$OUT"
"$STAMP" +UVM_TESTNAME=$TEST +UVM_VERBOSITY=$VERB +verilator+seed+$SEED $EXTRA_ARGS > run.log 2>&1 || true
echo "-------- $TEST $CFG seed=$SEED --------"
grep -E "COPROC_SB_SUMMARY|COPROC_COV|TEST (PASS|FAIL)|UVM_ERROR :|UVM_FATAL :" run.log | tail -8
