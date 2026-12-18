#!/bin/bash
# Regressao completa dos 6 testes do soc_top_env. Resumo em sim/out/regress_summary.txt
# Uso: sim/regress.sh [-c] [-d] [-N "2 4 8"] [SEED...]   (default N="2 4 8", seeds: 1 2)
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
FLAGS=""
SIZES="${SIZES:-2 4 8}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    -c|-d) FLAGS="$FLAGS $1"; shift;;
    -N)    SIZES="$2"; shift 2;;
    *)     break;;
  esac
done
SEEDS=${@:-1 2}
TESTS="soc_sanity_identity_test soc_corner_cases_test soc_inplace_overlap_test soc_addr_sweep_test soc_back_to_back_test soc_random_stress_test"

SUM=$ENV_DIR/sim/out/regress_summary.txt
mkdir -p "$(dirname "$SUM")"; : > "$SUM"
pass=0; fail=0

for n in $SIZES; do
  for t in $TESTS; do
    for s in $SEEDS; do
      "$ENV_DIR/sim/run.sh" -t "$t" -N "$n" -S "$s" $FLAGS > /dev/null 2>&1
      log=$ENV_DIR/sim/out/${t}_N${n}_s${s}/run.log
      if grep -q "TEST PASS" "$log" 2>/dev/null; then
        r=PASS; pass=$((pass + 1))
      else
        r=FAIL; fail=$((fail + 1))
      fi
      printf "%-4s N=%-2s %-28s seed=%s\n" "$r" "$n" "$t" "$s" | tee -a "$SUM"
    done
  done
done

echo "TOTAL: PASS=$pass FAIL=$fail" | tee -a "$SUM"
echo "$FLAGS" | grep -q -- "-c" && echo "Cobertura (IMC): imc -load $ENV_DIR/sim/out/*/cov_work/scope/*"
[ $fail -eq 0 ]
