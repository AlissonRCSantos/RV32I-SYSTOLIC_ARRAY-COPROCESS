# ==============================================================================
# Script de Sintese Logica — Cadence Genus (soc_top)
# Compativel com Cadence Genus Common UI / Stylus (16.x..23.x+) e Legacy UI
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
#   FILELIST       : caminho customizado para a filelist (default: rtl_files.f)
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

# Detecta UI do Cadence Genus (Common UI / Stylus vs Legacy UI) e versao
set IS_COMMON_UI [expr {[llength [info commands set_db]] > 0}]
set GENUS_VERSION "desconhecida"
if {$IS_COMMON_UI} {
    catch { set GENUS_VERSION [get_db program_version] }
    set GENUS_UI_MODE "Common UI (Stylus)"
} else {
    catch { set GENUS_VERSION [get_attribute program_version /] }
    set GENUS_UI_MODE "Legacy UI"
}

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
set FILELIST_PATH [getenv_default FILELIST      [file join $SCRIPT_DIR "rtl_files.f"]]
set OUT_DIR       [getenv_default OUT_DIR       [file join $ROOT_DIR "build" "synth" "N${ARRAY_SIZE}_R${ROUND_MODE}_${CORNER}_${MEM_MODE}"]]

set RPT_DIR [file join $OUT_DIR "reports"]
set NET_DIR [file join $OUT_DIR "outputs"]
file mkdir $RPT_DIR
file mkdir $NET_DIR

puts "========================================================================="
puts " Sintese Genus (gsclib045 — 45 nm) — soc_top"
puts "   GENUS_VERSION = $GENUS_VERSION ($GENUS_UI_MODE)"
puts "   ARRAY_SIZE    = $ARRAY_SIZE"
puts "   ROUND_MODE    = $ROUND_MODE"
puts "   SHIFT_BITS    = $SHIFT_BITS"
puts "   CLK_PERIOD_NS = $CLK_PERIOD_NS ns ([format %.2f [expr {1000.0 / $CLK_PERIOD_NS}]] MHz)"
puts "   CORNER        = $CORNER"
puts "   MEM_MODE      = $MEM_MODE"
puts "   SYN_EFFORT    = $SYN_EFFORT"
puts "   FILELIST      = $FILELIST_PATH"
puts "   LIB_DIR       = $LIB_DIR"
puts "   OUT_DIR       = $OUT_DIR"
puts "========================================================================="

set vfp [open [file join $RPT_DIR "version.rpt"] w]
puts $vfp "Genus Version : $GENUS_VERSION"
puts $vfp "UI Mode       : $GENUS_UI_MODE"
puts $vfp "ARRAY_SIZE    : $ARRAY_SIZE"
puts $vfp "ROUND_MODE    : $ROUND_MODE"
puts $vfp "SHIFT_BITS    : $SHIFT_BITS"
puts $vfp "CLK_PERIOD_NS : $CLK_PERIOD_NS"
puts $vfp "CORNER        : $CORNER"
puts $vfp "MEM_MODE      : $MEM_MODE"
close $vfp

# ------------------------------------------------------------------------------
# 1. Configuracoes globais do Genus (Desempenho + Energia + Preservacao soc_top)
# ------------------------------------------------------------------------------
proc genus_set {attr val {obj "/"}} {
    if {$::IS_COMMON_UI} {
        if {$obj eq "/"} {
            set_db $attr $val
        } else {
            set_db $obj .$attr $val
        }
    } else {
        set_attribute $attr $val $obj
    }
}

genus_set information_level             2
genus_set max_cpus_per_server           4

# Evita Dead Logic Elimination no soc_top (expoe apenas clk_i e rst_n_i)
genus_set hdl_preserve_unused_registers true
genus_set delete_unloaded_seqs          false
genus_set optimize_constant_0_flops     false
genus_set optimize_constant_1_flops     false

# Otimizacao PPA (Desempenho + Energia): Clock Gating usa TLATNCAX* da gsclib045
genus_set lp_insert_clock_gating        true
genus_set lp_clock_gating_min_flops     4
genus_set lp_power_analysis_effort      high
genus_set lp_power_optimization_weight  0.5

if {$IS_COMMON_UI} {
    set_db syn_generic_effort $SYN_EFFORT
    set_db syn_map_effort     $SYN_EFFORT
    set_db syn_opt_effort     $SYN_EFFORT
} else {
    catch { set_attribute syn_generic_effort $SYN_EFFORT / }
    catch { set_attribute syn_map_effort     $SYN_EFFORT / }
    catch { set_attribute syn_opt_effort     $SYN_EFFORT / }
}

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
        set LIB_LIST {}
        foreach sub {LIB .} {
            set candidate [glob -nocomplain [file join $LIB_DIR $sub "*${CORNER}*.lib"]]
            if {[llength $candidate] > 0} {
                set LIB_LIST [lsort $candidate]
                break
            }
        }
    }
}

if {[llength $LIB_LIST] == 0} {
    puts "ERRO: Nenhuma biblioteca .lib ($CORNER) encontrada em '$LIB_DIR'."
    puts "      Coloque LIB/slow_vdd1v0_basicCells.lib e LEF/*.lef em libs/ ou defina LIB_DIR/LIB_FILES."
    exit 1
}
puts "Bibliotecas .lib carregadas: $LIB_LIST"
genus_set library $LIB_LIST

# Carrega tech.lef ANTES de macro.lef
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
    genus_set lef_library $LEF_LIST
} else {
    puts "AVISO: gsclib045_tech.lef / gsclib045_macro.lef nao encontrados; seguindo sem estimativa fisica LEF."
}

# ------------------------------------------------------------------------------
# 3. Leitura do RTL a partir da filelist (gerada por gen_filelist.sh)
# ------------------------------------------------------------------------------
if {![file exists $FILELIST_PATH]} {
    puts "ERRO: Filelist '$FILELIST_PATH' nao encontrada. Execute ./scripts/synth/gen_filelist.sh primeiro."
    exit 1
}

set fp [open $FILELIST_PATH r]
set RTL_FILES {}
while {[gets $fp line] >= 0} {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line] || [string match "//*" $line]} {
        continue
    }
    if {[file pathtype $line] eq "relative"} {
        lappend RTL_FILES [file join $ROOT_DIR $line]
    } else {
        lappend RTL_FILES $line
    }
}
close $fp

if {[llength $RTL_FILES] == 0} {
    puts "ERRO: Filelist '$FILELIST_PATH' esta vazia."
    exit 1
}

# -sv funciona de forma portavel entre todas as versoes do Genus (Common UI e Legacy UI)
# Macro SYNTHESIS protege blocos initial/$readmemh em imem.v e dual_port_ram.v
read_hdl -sv -define SYNTHESIS $RTL_FILES

# ------------------------------------------------------------------------------
# 4. Tratamento das memorias (conforme docs/especificacao/...top_level_do_soc.md)
# ------------------------------------------------------------------------------
if {$MEM_MODE eq "blackbox"} {
    set IMEM_WORDS 4096
    set DMEM_WORDS 16384
    if {$IS_COMMON_UI} {
        set_db [get_db modules imem]          .blackbox true
        set_db [get_db modules dual_port_ram] .blackbox true
    } else {
        set_attribute blackbox true [find / -hdl_arch imem]
        set_attribute blackbox true [find / -hdl_arch dual_port_ram]
    }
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

if {$IS_COMMON_UI} {
    current_design soc_top
}

check_design -unresolved > [file join $RPT_DIR "check_design_pre.rpt"]

# Preserva hierarquia dos blocos principais para relatorio detalhado de area/potencia
if {$IS_COMMON_UI} {
    foreach inst_name {u_core u_mem_fe u_coproc u_mem_fe/u_dma u_coproc/u_array} {
        set inst_obj [get_db hinsts $inst_name]
        if {[llength $inst_obj] > 0} {
            set_db $inst_obj .ungroup_ok false
        }
    }
    set_db [get_db designs soc_top] .boundary_opto false
} else {
    foreach inst_name {u_core u_mem_fe u_coproc} {
        set inst_obj [find / -instance $inst_name]
        if {[llength $inst_obj] > 0} {
            set_attribute ungroup_ok false $inst_obj
        }
    }
    catch { set_attribute boundary_opto false /designs/soc_top }
}

# ------------------------------------------------------------------------------
# 6. Aplicacao das Constraints (100 MHz + PPA calibradas para gsclib045)
# ------------------------------------------------------------------------------
read_sdc [file join $SCRIPT_DIR "constraints.sdc"]

# ------------------------------------------------------------------------------
# 7. Sintese: Generic -> Map -> Opt
# ------------------------------------------------------------------------------
if {$IS_COMMON_UI} {
    syn_generic
    syn_map
    syn_opt
} else {
    synthesize -to_generic
    synthesize -to_mapped
    synthesize -to_mapped -incremental
}

# ------------------------------------------------------------------------------
# 8. Relatorios obrigatorios (Area, Timing/Fmax, Potencia, Portas, Clock Gating)
# ------------------------------------------------------------------------------
check_design -all                     > [file join $RPT_DIR "check_design_post.rpt"]
report_qor                            > [file join $RPT_DIR "qor.rpt"]
report_area                           > [file join $RPT_DIR "area.rpt"]
report_gates                          > [file join $RPT_DIR "gates.rpt"]
report_timing -max_paths 10 -nworst 1 > [file join $RPT_DIR "timing_setup.rpt"]
if {[catch { report_timing -path_type summary > [file join $RPT_DIR "timing_summary.rpt"] }]} {
    catch { report_timing -summary > [file join $RPT_DIR "timing_summary.rpt"] }
}
report_power                          > [file join $RPT_DIR "power.rpt"]
catch { report_clock_gating > [file join $RPT_DIR "clock_gating.rpt"] }

# ------------------------------------------------------------------------------
# 9. Exportacao de netlist e constraints pos-sintese
# ------------------------------------------------------------------------------
write_hdl > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}_netlist.v"]
write_sdc > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}.sdc"]
catch { write_sdf > [file join $NET_DIR "soc_top_N${ARRAY_SIZE}.sdf"] }

puts "========================================================================="
puts " Sintese concluida! Relatorios em: $RPT_DIR"
puts "========================================================================="
exit 0
