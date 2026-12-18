#!/bin/bash
# Regressao: 7 testes x configuracoes do DUT x seeds. Resumo em sim/out/regress_summary.txt
# Uso: sim/regress.sh [-c] [SEED...]      (default seeds: 1 2 3)
ENV_DIR=$(cd "$(dirname "$0")/.." && pwd)
COVF=""; [ "$1" = "-c" ] && { COVF="-c"; shift; }
SEEDS=${@:-1 2 3}
TESTS="coproc_dma_sanity_test coproc_dma_inplace_test coproc_dma_mem_stall_test coproc_dma_back_to_back_test coproc_dma_soft_rst_test coproc_dma_signed_and_round_test coproc_dma_random_test"
CONFIGS="2:0:0 4:0:0 4:1:5 8:0:0 8:1:7"     # ARRAY_SIZE:ROUND_MODE:SHIFT_BITS
SUM=$ENV_DIR/sim/out/regress_summary.txt; mkdir -p "$(dirname $SUM)"; : > $SUM
pass=0; fail=0
for cfg in $CONFIGS; do IFS=: read n rm sb <<< "$cfg"
  for t in $TESTS; do for s in $SEEDS; do
    "$ENV_DIR/sim/run.sh" -t $t -n $n -r $rm -s $sb -S $s $COVF > /dev/null 2>&1
    log=$ENV_DIR/sim/out/${t}_N${n}_RM${rm}_SB${sb}_s${s}/run.log
    if grep -q "TEST PASS" $log 2>/dev/null; then r=PASS; pass=$((pass+1)); else r=FAIL; fail=$((fail+1)); fi
    printf "%-4s %-34s N=%s RM=%s SB=%s seed=%s\n" $r $t $n $rm $sb $s | tee -a $SUM
  done; done
done
echo "TOTAL: PASS=$pass FAIL=$fail" | tee -a $SUM
[ -n "$COVF" ] && echo "Cobertura: imc -load cov_work/scope/* (ou: imc -execcmd 'load -run cov_work/scope/*; report -summary')"
[ $fail -eq 0 ]
