###############################################################
## Helper para ler variáveis exportadas pelo run_synth.sh
###############################################################
proc get_env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

set TOP_MODULE    [get_env_or_default TOP_MODULE    "soc_top"]
set LIB_DIR       [get_env_or_default LIB_DIR       "../../scripts/libs"]
set RTL_DIR       [get_env_or_default RTL_DIR       "../../rtl"]
set LIB_FILES     [get_env_or_default LIB_FILES     "slow_vdd1v0_basicCells.lib"]
set FILELIST_PATH [get_env_or_default FILELIST_PATH "filelist.f"]
set SDC_FILE      [get_env_or_default SDC_FILE      "../../scripts/synth/constraints/constraints_top.sdc"]
set RPT_DIR       [get_env_or_default RPT_DIR       "reports"]
set OUT_DIR       [get_env_or_default OUT_DIR       "outputs"]

set ARRAY_SIZE    [get_env_or_default ARRAY_SIZE    4]
set ROUND_MODE    [get_env_or_default ROUND_MODE    0]
set SHIFT_BITS    [get_env_or_default SHIFT_BITS    0]
set DATA_WIDTH    [get_env_or_default DATA_WIDTH    32]
set ADDR_WIDTH    [get_env_or_default ADDR_WIDTH    32]
set IMEM_WORDS    [get_env_or_default IMEM_WORDS    4096]
set DMEM_WORDS    [get_env_or_default DMEM_WORDS    16384]

set EFFORT        [get_env_or_default EFFORT        "high"]
set MEM_MODE      [get_env_or_default MEM_MODE      "blackbox"]
set CLOCK_GATING  [get_env_or_default CLOCK_GATING  "true"]
set RUN_GUI       [get_env_or_default RUN_GUI       0]

# design_power_effort aceita apenas: none | low | high | express
set POWER_EFFORT [expr {$EFFORT eq "low" ? "low" : "high"}]

file mkdir $RPT_DIR
file mkdir $OUT_DIR

###############################################################
## Library & Global Setup (atributos de root '/')
###############################################################
set_db init_lib_search_path $LIB_DIR
set_db init_hdl_search_path $RTL_DIR
read_libs $LIB_FILES

# Preserva lógica sequencial mesmo sem portas de saída primárias no soc_top
set_db hdl_preserve_unused_registers true
set_db delete_unloaded_seqs          false

# Em modo blackbox, permite módulos de memória sem definição sintetizável
if {$MEM_MODE eq "blackbox"} {
    set_db init_blackbox_for_undefined true
    set_db hdl_error_on_blackbox       false
}

# Foco em Potência + Desempenho (nível root)
set_db lp_insert_clock_gating $CLOCK_GATING
set_db design_power_effort    $POWER_EFFORT

###############################################################
## Load Design (a partir do filelist.f gerado)
###############################################################
if {![file exists $FILELIST_PATH]} {
    puts "ERRO: filelist nao encontrado em $FILELIST_PATH"
    exit 1
}

set fp [open $FILELIST_PATH r]
set hdl_files {}
while {[gets $fp line] >= 0} {
    set line [string trim $line]
    if {$line ne "" && ![string match "#*" $line]} {
        lappend hdl_files $line
    }
}
close $fp

# -define SYNTHESIS isola blocos `ifndef SYNTHESIS ($readmemh / bind)
read_hdl -v2001 -define SYNTHESIS $hdl_files

set param_list [list \
    [list ARRAY_SIZE $ARRAY_SIZE] \
    [list ROUND_MODE $ROUND_MODE] \
    [list SHIFT_BITS $SHIFT_BITS] \
    [list DATA_WIDTH $DATA_WIDTH] \
    [list ADDR_WIDTH $ADDR_WIDTH] \
    [list IMEM_WORDS $IMEM_WORDS] \
    [list DMEM_WORDS $DMEM_WORDS] \
]

elaborate $TOP_MODULE -parameters $param_list
check_design -unresolved

###############################################################
## Atributos de Design (aplicados APÓS o elaborate)
###############################################################
set cur_des [get_db designs $TOP_MODULE]

if {$CLOCK_GATING eq "true"} {
    set_db $cur_des .lp_clock_gating_min_flops 4
}
# Balanço 50/50 entre potência estática (leakage) e dinâmica
if {[catch {set_db $cur_des .lp_power_optimization_weight 0.5} err]} {
    puts "AVISO: atributo lp_power_optimization_weight indisponivel: $err"
}

###############################################################
## Constraints Setup
###############################################################
read_sdc $SDC_FILE

###############################################################
## Synthesis Effort (Desempenho + Potência)
###############################################################
set_db syn_generic_effort $EFFORT
set_db syn_map_effort     $EFFORT
set_db syn_opt_effort     $EFFORT

###############################################################
## Synthesizing to Generic, Mapping & Optimization
###############################################################
syn_generic
syn_map
syn_opt

###############################################################
## Reports
###############################################################
report_timing                > "${RPT_DIR}/report_timing.txt"
report_power                 > "${RPT_DIR}/report_power.txt"
report_power -by_hierarchy   > "${RPT_DIR}/report_power_hierarchy.txt"
report_area                  > "${RPT_DIR}/report_area.txt"
report_qor                   > "${RPT_DIR}/report_qor.txt"
report_gates                 > "${RPT_DIR}/report_gates.txt"
report_design_rules          > "${RPT_DIR}/report_design_rules.txt"
if {$CLOCK_GATING eq "true"} {
    report_clock_gating      > "${RPT_DIR}/report_clock_gating.txt"
}

###############################################################
## Outputs
###############################################################
write_db  -to_file "${OUT_DIR}/${TOP_MODULE}.db"
write_hdl          > "${OUT_DIR}/${TOP_MODULE}_netlist.v"
write_sdc          > "${OUT_DIR}/${TOP_MODULE}_sdc.sdc"
write_sdf -timescale ns -nonegchecks -recrem split -edges check_edge -setuphold split \
                   > "${OUT_DIR}/delays.sdf"

puts "\n---------------------------------------------------"
puts " RESUMO FINAL — ${TOP_MODULE} (N=${ARRAY_SIZE}, ROUND=${ROUND_MODE}, SHIFT=${SHIFT_BITS})"
puts "---------------------------------------------------"
report_timing -path_type summary
report_qor

if {!$RUN_GUI} {
    exit
}