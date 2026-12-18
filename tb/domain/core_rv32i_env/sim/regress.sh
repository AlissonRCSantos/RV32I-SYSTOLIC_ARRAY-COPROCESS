#!/bin/bash
# Regressao completa dos 7 testes do core_rv32i_env. Resumo em sim/out/regress_summary.txt
# Uso: sim/regress.sh [-c] [-d] [SEED...]   (default seeds: 1 2 3)
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
FLAGS=""
while [ "$1" = "-c" ] || [ "$1" = "-d" ]; do
  FLAGS="$FLAGS $1"
  shift
done
SEEDS=${@:-1 2 3}
TESTS="core_rv32i_sanity_test core_rv32i_isa_directed_test core_rv32i_branch_jump_test core_rv32i_hazard_fwd_test core_rv32i_zicsr_test core_rv32i_irq_test core_rv32i_random_test"

SUM=$ENV_DIR/sim/out/regress_summary.txt
mkdir -p "$(dirname "$SUM")"; : > "$SUM"
pass=0; fail=0

for t in $TESTS; do
  for s in $SEEDS; do
    "$ENV_DIR/sim/run.sh" -t "$t" -S "$s" $FLAGS > /dev/null 2>&1
    log=$ENV_DIR/sim/out/${t}_s${s}/run.log
    if grep -q "TEST PASS" "$log" 2>/dev/null; then
      r=PASS; pass=$((pass + 1))
    else
      r=FAIL; fail=$((fail + 1))
    fi
    printf "%-4s %-30s seed=%s\n" "$r" "$t" "$s" | tee -a "$SUM"
  done
done

echo "TOTAL: PASS=$pass FAIL=$fail" | tee -a "$SUM"
echo "$FLAGS" | grep -q -- "-c" && echo "Cobertura (IMC): imc -load $ENV_DIR/sim/out/*/cov_work/scope/*"
[ $fail -eq 0 ]
