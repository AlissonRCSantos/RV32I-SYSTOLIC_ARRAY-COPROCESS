// RTL completo do soc_top (REPO = raiz do repositorio)
$REPO/rtl/core_rv32i/alu.v
$REPO/rtl/core_rv32i/alu_control.v
$REPO/rtl/core_rv32i/branch_unit.v
$REPO/rtl/core_rv32i/control_unit.v
$REPO/rtl/core_rv32i/csr_unit.v
$REPO/rtl/core_rv32i/forwarding_control.v
$REPO/rtl/core_rv32i/hazard_control.v
$REPO/rtl/core_rv32i/imm_gen.v
$REPO/rtl/core_rv32i/lsu.v
$REPO/rtl/core_rv32i/pc_reg.v
$REPO/rtl/core_rv32i/pipe_regs.v
$REPO/rtl/core_rv32i/reg_file.v
$REPO/rtl/core_rv32i/core_rv32i.v

$REPO/rtl/dma/dma_addr_gen.sv
$REPO/rtl/dma/dma_mem_if.sv
$REPO/rtl/dma/dma_axi_master.sv
$REPO/rtl/dma/dma_regs.sv
$REPO/rtl/dma/dma_fsm.sv
$REPO/rtl/dma/dma_controller.sv

$REPO/rtl/memory_ram/bus_arbiter.v
$REPO/rtl/memory_ram/dual_port_ram.v
$REPO/rtl/memory_front_end/memory_decoder.v
$REPO/rtl/memory_front_end/ram_read_latency_adapter.v
$REPO/rtl/memory_front_end/memory_front_end.v

$REPO/rtl/coprocessor/pe_mac.v
$REPO/rtl/coprocessor/systolic_array.v
$REPO/rtl/coprocessor/coproc_regs.v
$REPO/rtl/coprocessor/coproc_input_skew_buf.v
$REPO/rtl/coprocessor/coproc_output_buf.v
$REPO/rtl/coprocessor/coproc_axi_slave.v
$REPO/rtl/coprocessor/coproc_dma_ctrl.v
$REPO/rtl/coprocessor/coproc_fsm.v
$REPO/rtl/coprocessor/systolic_coprocessor.v

$REPO/rtl/soc/imem.v
$REPO/rtl/soc/soc_top.v
