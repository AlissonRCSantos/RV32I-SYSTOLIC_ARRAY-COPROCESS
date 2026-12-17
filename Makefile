# make unit | make random | make irq | make all     (requer iverilog >= 11 e python3)
SIM=sim
unit:
	iverilog -g2012 -s tb_bus_arbiter -o /tmp/arb.vvp tb/tb_bus_arbiter.sv rtl/bus_arbiter.sv && vvp /tmp/arb.vvp | grep -E "PASS|FAIL"
	iverilog -g2012 -s tb_dual_port_ram -o /tmp/ram.vvp tb/tb_dual_port_ram.sv rtl/dual_port_ram.sv && vvp /tmp/ram.vvp | grep -E "PASS|FAIL"
	iverilog -g2005 -s tb_alu -o /tmp/alu.vvp tb/tb_alu.v rtl/alu.v && vvp /tmp/alu.vvp | grep -i passou
random:
	scripts/run_random_sub.sh 30 250 0
	scripts/run_random_sub.sh 30 250 1
irq:
	cd sim && iverilog -g2012 -s tb_riscv_subsystem -f filelist.f ../tb/tb_riscv_subsystem.v -o /tmp/ss.vvp && \
	vvp /tmp/ss.vvp +PROGRAM_HEX=../programs/test_csr_irq.hex +IRQ_AT=80 +IRQ_GAP=60 +IRQ_N=3 +STALL=30 +DMA_NOISE | grep RESULT
all: unit random irq
