#!/bin/bash
# Regressao: 8 testes x configuracoes de sintese x seeds. Resumo em sim/out/regress_summary.txt
# Uso: sim/regress.sh [-c] [-d] [-q] [SEED...]   (default seeds: 1 2 3)
#   -c cobertura, -d modelo nativo SV, -q usa sim/run_verilator.sh em vez do Xcelium
# Configuracoes: N=2/4/8 com (ROUND_MODE, SHIFT_BITS) = (0,0); N=4 com (0,4) e (1,4) para o
# coproc_round_vs_trunc_test.
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
FLAGS=""; RUN="$ENV_DIR/sim/run.sh"
while [ "${1:0:1}" = "-" ]; do
  case "$1" in
    -q) RUN="$ENV_DIR/sim/run_verilator.sh";;
    *)  FLAGS="$FLAGS $1";;
  esac
  shift
done
SEEDS=${@:-1 2 3}
TESTS="coproc_sanity_test coproc_signed_corners_test coproc_round_vs_trunc_test coproc_irq_timing_test
       coproc_back_to_back_test coproc_axi_stress_test coproc_error_and_rst_test coproc_random_test"
CONFIGS="2:0:0 4:0:0 8:0:0 4:0:4 4:1:4"

SUM=$ENV_DIR/sim/out/regress_summary.txt
mkdir -p "$(dirname "$SUM")"; : > "$SUM"
pass=0; fail=0
for cfg in $CONFIGS; do
  IFS=: read -r N RM SB <<< "$cfg"
  for t in $TESTS; do
    for s in $SEEDS; do
      "$RUN" -t "$t" -n "$N" -r "$RM" -s "$SB" -S "$s" $FLAGS > /dev/null 2>&1
      log=$ENV_DIR/sim/out/${t}_N${N}_r${RM}_s${SB}_s${s}/run.log
      if grep -q "TEST PASS" "$log" 2>/dev/null; then r=PASS; pass=$((pass + 1)); else r=FAIL; fail=$((fail + 1)); fi
      printf "%-4s %-28s N=%s ROUND_MODE=%s SHIFT_BITS=%s seed=%s\n" "$r" "$t" "$N" "$RM" "$SB" "$s" | tee -a "$SUM"
    done
  done
done
echo "TOTAL: PASS=$pass FAIL=$fail" | tee -a "$SUM"
echo "$FLAGS" | grep -q -- "-c" && echo "Cobertura (IMC): imc -load $ENV_DIR/sim/out/*/cov_work/scope/*"
[ $fail -eq 0 ]
