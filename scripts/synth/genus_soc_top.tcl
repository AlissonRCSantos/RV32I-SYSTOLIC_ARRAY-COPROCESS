# ==============================================================================
# Script de Sintese Logica — Cadence Genus (Common UI / Stylus)
# PDK: Cadence GPDK045 (gsclib045 — 45 nm, slow_vdd1v0 / fast_vdd1v0)
# Modulo Top-Level: soc_top (RISC-V RV32I + DMA + Systolic Array)
#
# Parametrizacao via variaveis de ambiente:
#   ARRAY_SIZE     : 2, 4 ou 8 (default: 4)
#   ROUND_MODE     : 0 (truncamento) ou 1 (arredondamento) (default: 0)
#   SHIFT_BITS     : deslocamento na saida da malha (default: 0)
#   CLK_PERIOD_NS  : periodo do clock em ns (default: 10.0 => 100 MHz)
#   MEM_MODE       : blackbox (padrao p/ comparar ARRAY_SIZE), small (64w) ou full
#   CORNER         : slow (padrao — pior caso setup 0.9V/125C) ou fast
#   LIB_DIR        : pasta contendo subpastas LIB/ e LEF/ (default: <repo>/libs)
#   LIB_FILES      : sobrescreve a .lib manualmente, se desejado
#   LEF_FILES      : sobrescreve a lista de .lef manualmente (tech.lef primeiro!)
#   SYN_EFFORT     : low, medium ou high (default: medium)
#   OUT_DIR        : diretorio de saida
# ==============================================================================

proc getenv_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT_DIR   [file normalize [file join $SCRIPT_DIR ".." ".."]]

# Parametros de elaboracao e execucao
set ARRAY_SIZE    [getenv_default ARRAY_SIZE    4]
set ROUND_MODE    [getenv_default ROUND_MODE    0]
set SHIFT_BITS    [getenv_default SHIFT_BITS    0]
set CLK_PERIOD_NS [getenv_default CLK_PERIOD_NS 10.0]
set MEM_MODE      [getenv_default MEM_MODE      "blackbox"]
set CORNER        [getenv_default CORNER        "slow"]
set SYN_EFFORT    [getenv_default SYN_EFFORT    "medium"]
set LIB_DIR       [getenv_default LIB_DIR       [file join $ROOT_DIR "libs"]]
set LIB_FILES_ENV [getenv_default LIB_FILES     ""]
set LEF_FILES_ENV [getenv_default LEF_FILES     ""]
set OUT_DIR       [getenv_default OUT_DIR       [file join $ROOT_DIR "build" "synth" "N${ARRAY_SIZE}_R${ROUND_MODE}_${CORNER}_${MEM_MODE}"]]

set RPT_DIR [file join $OUT_DIR "reports"]
set NET_DIR [file join $OUT_DIR "outputs"]
file mkdir $RPT_DIR
file mkdir $NET_DIR

puts "========================================================================="
puts " Sintese Genus (gsclib045 — 45 nm) — soc_top"
puts "   ARRAY_SIZE    = $ARRAY_SIZE"
puts "   ROUND_MODE    = $ROUND_MODE"
puts "   SHIFT_BITS    = $SHIFT_BITS"
puts "   CLK_PERIOD_NS = $CLK_PERIOD_NS ns ([format %.2f [expr {1000.0 / $CLK_PERIOD_NS}]] MHz)"
puts "   CORNER        = $CORNER"
puts "   MEM_MODE      = $MEM_MODE"
puts "   SYN_EFFORT    = $SYN_EFFORT"
puts "   LIB_DIR       = $LIB_DIR"
puts "   OUT_DIR       = $OUT_DIR"
puts "========================================================================="

# ------------------------------------------------------------------------------
# 1. Configuracoes globais do Genus (Desempenho + Energia + Preservacao soc_top)
# ------------------------------------------------------------------------------
set_db information_level 2
set_db max_cpus_per_server 4

# Evita Dead Logic Elimination no soc_top (expoe apenas clk_i e rst_n_i)
set_db hdl_preserve_unused_registers true
set_db delete_unloaded_seqs          false
set_db optimize_constant_0_flops     false
set_db optimize_constant_1_flops     false

# Otimizacao PPA (Desempenho + Energia): Clock Gating usa TLATNCAX* da gsclib045
set_db lp_insert_clock_gating       true
set_db lp_clock_gating_min_flops    4
set_db lp_power_analysis_effort     high
set_db lp_power_optimization_weight 0.5
set_db syn_generic_effort           $SYN_EFFORT
set_db syn_map_effort               $SYN_EFFORT
set_db syn_opt_effort               $SYN_EFFORT

# ------------------------------------------------------------------------------
# 2. Carregamento das bibliotecas gsclib045 (.lib + .lef na ordem tech -> macro)
# ------------------------------------------------------------------------------
if {$LIB_FILES_ENV ne ""} {
    set LIB_LIST $LIB_FILES_ENV
} else {
    set lib_name "${CORNER}_vdd1v0_basicCells.lib"
    if {[file exists [file join $LIB_DIR "LIB" $lib_name]]} {
        set LIB_LIST [list [file join $LIB_DIR "LIB" $lib_name]]
    } elseif {[file exists [file join $LIB_DIR $lib_name]]} {
        set LIB_LIST [list [file join $LIB_DIR $lib_name]]
    } else {
        puts "ERRO: Biblioteca '$lib_name' nao encontrada em '$LIB_DIR/LIB/' nem em '$LIB_DIR/'."
        puts "      Extraia a pasta 'sintese' (LIB/ e LEF/) em '$LIB_DIR' ou defina LIB_DIR/LIB_FILES."
        exit 1
    }
}

puts "Biblioteca .lib carregada: $LIB_LIST"
set_db init_lib_search_path [list $LIB_DIR [file join $LIB_DIR "LIB"] [file join $LIB_DIR "LEF"]]
set_db library $LIB_LIST

# IMPORTANTE: gsclib045_tech.lef DEVE ser carregado ANTES de gsclib045_macro.lef
if {$LEF_FILES_ENV ne ""} {
    set LEF_LIST $LEF_FILES_ENV
} else {
    set LEF_LIST {}
    foreach sub {LEF .} {
        set tech_lef  [file join $LIB_DIR $sub "gsclib045_tech.lef"]
        set macro_lef [file join $LIB_DIR $sub "gsclib045_macro.lef"]
        if {[file exists $tech_lef] && [file exists $macro_lef]} {
            set LEF_LIST [list $tech_lef $macro_lef]
            break
        }
    }
}

if {[llength $LEF_LIST] > 0} {
    puts "Bibliotecas .lef carregadas (tech -> macro): $LEF_LIST"
    set_db lef_library $LEF_LIST
} else {
    puts "AVISO: gsclib045_tech.lef / gsclib045_macro.lef nao encontrados; seguindo sem estimativa fisica LEF."
}

# ------------------------------------------------------------------------------
# 3. Leitura do RTL (SystemVerilog/Verilog com macro SYNTHESIS automatica)
# ------------------------------------------------------------------------------
set FILELIST_PATH [file join $SCRIPT_DIR "rtl_files.f"]
set fp [open $FILELIST_PATH r]
set RTL_FILES {}
while {[gets $fp line] >= 0} {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line]} {
        continue
    }
    lappend RTL_FILES [file join $ROOT_DIR $line]
}
close $fp

read_hdl -language sv $RTL_FILES

# ------------------------------------------------------------------------------
# 4. Tratamento das memorias (conforme docs/especificacao/...top_level_do_soc.md)
# ------------------------------------------------------------------------------
if {$MEM_MODE eq "blackbox"} {
    set IMEM_WORDS 4096
    set DMEM_WORDS 16384
    set_db [get_db modules imem]          .blackbox true
    set_db [get_db modules dual_port_ram] .blackbox true
} elseif {$MEM_MODE eq "small"} {
    set IMEM_WORDS 64
    set DMEM_WORDS 64
} elseif {$MEM_MODE eq "full"} {
    set IMEM_WORDS 4096
    set DMEM_WORDS 16384
} else {
    puts "ERRO: MEM_MODE invalido '$MEM_MODE'. Use: blackbox, small ou full."
    exit 1
}

# ------------------------------------------------------------------------------
# 5. Elaboracao parametrizada do soc_top
# ------------------------------------------------------------------------------
elaborate soc_top -parameters [list \
    [list ARRAY_SIZE $ARRAY_SIZE] \
    [list ROUND_MODE $ROUND_MODE] \
    [list SHIFT_BITS $SHIFT_BITS] \
    [list IMEM_WORDS $IMEM_WORDS] \
    [list DMEM_WORDS $DMEM_WORDS] \
]

current_design soc_top
check_design -unresolved > [file join $RPT_DIR "check_design_pre.rpt"]

# Preserva hierarquia dos blocos principais para relatorio detalhado de area/potencia
foreach inst_name {u_core u_mem_fe u_coproc u_mem_fe/u_dma u_coproc/u_array} {
    set inst_obj [get_db hinsts $inst_name]
    if {[llength $inst_obj] > 0} {
        set_db $inst_obj .ungroup_ok false
    }
}
set_db [get_db designs soc_top] .boundary_opto false

# ------------------------------------------------------------------------------
# 6. Aplicacao das Constraints (100 MHz + PPA calibradas para gsclib045)
# ------------------------------------------------------------------------------
read_sdc [file join $SCRIPT_DIR "constraints.sdc"]

# ------------------------------------------------------------------------------
# 7. Sintese: Generic -> Map -> Opt
# ------------------------------------------------------------------------------
syn_generic
syn_map
syn_opt

# ------------------------------------------------------------------------------
# 8. Relatorios obrigatorios (Area, Timing/Fmax, Potencia, Portas, Clock Gating)
# ------------------------------------------------------------------------------
check_design -all                     > [file join $RPT_DIR "check_design_post.rpt"]
report_qor                            > [file join $RPT_DIR "qor.rpt"]
report_area                           > [file join $RPT_DIR "area.rpt"]
report_gates                          > [file join $RPT_DIR "gates.rpt"]
report_timing -max_paths 10 -nworst 1 > [file join $RPT_DIR "timing_setup.rpt"]
report_timing -path_type summary      > [file join $RPT_DIR "timing_summary.rpt"]
report_power                          > [file join $RPT_DIR "power.rpt"]
report_clock_gating                   > [file join $RPT_DIR "clock_gating.rpt"]

# ------------------------------------------------------------------------------
# 9. Exportacao de netlist e constraints pos-sintese
# ------------------------------------------------------------------------------
write_hdl > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}_netlist.v"]
write_sdc > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}.sdc"]
write_sdf > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}.sdf"]

puts "========================================================================="
puts " Sintese concluida! Relatorios em: $RPT_DIR"
puts "========================================================================="
exit 0
