#!/bin/bash
# Regressao aleatoria (Xcelium): RTL vs modelo Python.  Uso: run_random.sh <n_seeds> <n_instr> [IMEM_SYNC]
cd "$(dirname "$0")/../sim"
SYNC=${3:-0}
LIB=/tmp/xcelium_rnd.d
WAVES_DIR=/tmp/waves_rnd

rm -rf "$LIB" "$WAVES_DIR"
mkdir -p "$WAVES_DIR"

# Elabora o design uma unica vez com permissao de leitura e escrita (+rwc)
xrun -64bit -elaborate -access +rwc -xmlibdirname "$LIB" -timescale 1ns/1ps \
     -top tb_core_rv32i -defparam tb_core_rv32i.IMEM_SYNC=$SYNC \
     -f filelist.f ../tb/tb_core_rv32i.v -l /tmp/elab.log >/dev/null 2>&1 || {
  echo "ERRO na elaboracao (ver /tmp/elab.log)"
  tail -n 20 /tmp/elab.log
  exit 1
}

fail=0
for s in $(seq 1 $1); do
  python3 ../scripts/gen_random.py $s $2 /tmp/r.s && python3 ../scripts/asm.py /tmp/r.s /tmp/r.hex
  python3 ../scripts/iss.py /tmp/r.hex /tmp/ref.txt
  for st in 0 40; do
    # Cria o script Tcl para gravar a onda dessa seed/stall sem abrir a interface
    DB="$WAVES_DIR/waves_s${s}_st${st}.shm"
    cat > /tmp/waves.tcl <<EOF
database -open waves -shm -default -into $DB
probe -create -database waves tb_core_rv32i -all -depth all
run
exit
EOF

    xrun -64bit -R -xmlibdirname "$LIB" -input /tmp/waves.tcl \
         +PROGRAM_HEX=/tmp/r.hex +STALL=$st +DUMP=/tmp/rtl.txt +MAXCYC=60000 \
         -l /tmp/log.txt >/dev/null 2>&1
    if ! python3 ../scripts/cmp_dump.py /tmp/ref.txt /tmp/rtl.txt >/tmp/d.txt || ! grep -q "PASS" /tmp/log.txt; then
      echo "seed $s stall=$st: FALHOU (onda em $DB)"; cat /tmp/d.txt; grep RESULT /tmp/log.txt; fail=1; cp /tmp/r.s /tmp/fail_$s.s
    fi
  done
done
[ $fail = 0 ] && echo "TODAS AS $1 SEEDS OK (IMEM_SYNC=$SYNC, stall 0% e 40%) - ondas em $WAVES_DIR"
