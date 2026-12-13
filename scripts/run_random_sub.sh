#!/bin/bash
# Regressao aleatoria: RTL vs modelo Python.  Uso: run_random.sh <n_seeds> <n_instr> [IMEM_SYNC]
cd "$(dirname "$0")/../sim"
SYNC=${3:-0}
iverilog -g2012 -s tb_riscv_subsystem -PIMEM_SYNC=$SYNC -f filelist.f ../tb/tb_riscv_subsystem.v -o /tmp/rnds.vvp 2>&1 | grep -v timescale
fail=0
for s in $(seq 1 $1); do
  python3 ../scripts/gen_random.py $s $2 /tmp/r.s && python3 ../scripts/asm.py /tmp/r.s /tmp/r.hex
  python3 ../scripts/iss.py /tmp/r.hex /tmp/ref.txt
  for st in 0 40; do
    vvp /tmp/rnds.vvp +PROGRAM_HEX=/tmp/r.hex +STALL=$st +DUMP=/tmp/rtl.txt +MAXCYC=80000 > /tmp/log.txt
    if ! python3 ../scripts/cmp_dump.py /tmp/ref.txt /tmp/rtl.txt >/tmp/d.txt || ! grep -q "PASS" /tmp/log.txt; then
      echo "seed $s stall=$st: FALHOU"; cat /tmp/d.txt; grep RESULT /tmp/log.txt; fail=1; cp /tmp/r.s /tmp/fail_$s.s
    fi
  done
done
[ $fail = 0 ] && echo "TODAS AS $1 SEEDS OK (IMEM_SYNC=$SYNC, stall 0% e 40%)"
