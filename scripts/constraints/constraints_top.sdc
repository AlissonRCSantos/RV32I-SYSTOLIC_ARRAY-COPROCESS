###############################################################
## Constraints de Síntese — soc_top (Desempenho + Potência)
###############################################################

# Período de clock em ns (padrão: 10.0 ns = 100 MHz)
if {[info exists ::env(CLK_PERIOD)] && $::env(CLK_PERIOD) ne ""} {
    set CLK_PERIOD [expr {double($::env(CLK_PERIOD))}]
} else {
    set CLK_PERIOD 10.0
}

# 1. Definição do Clock Principal (100 MHz)
create_clock -name clk_i -period $CLK_PERIOD [get_ports clk_i]

# Margem de jitter/skew (setup ~2.5% do período, hold fixo) e transição do clock
set_clock_uncertainty -setup [expr {$CLK_PERIOD * 0.025}] [get_clocks clk_i]
set_clock_uncertainty -hold  0.10                         [get_clocks clk_i]
set_clock_transition         0.15                         [get_clocks clk_i]

# 2. Reset Assíncrono Ativo-Baixo
set_false_path -from [get_ports rst_n_i]

# 3. Atrasos de I/O (aplicados apenas se houver portas além de clk_i e rst_n_i)
set data_inputs [remove_from_collection [all_inputs] [get_ports {clk_i rst_n_i}]]
if {[sizeof_collection $data_inputs] > 0} {
    set_input_delay -clock clk_i -max [expr {$CLK_PERIOD * 0.20}] $data_inputs
    set_input_delay -clock clk_i -min 0.10                        $data_inputs
}

set data_outputs [all_outputs]
if {[sizeof_collection $data_outputs] > 0} {
    set_output_delay -clock clk_i -max [expr {$CLK_PERIOD * 0.20}] $data_outputs
    set_output_delay -clock clk_i -min 0.10                        $data_outputs
}

# 4. Regras de Projeto (foco em desempenho e redução de potência de curto-circuito)
# Nota: transição em ns (compatível com bibliotecas tipo gsclib045/slow_vdd1v0).
# Ajuste caso utilize biblioteca com unidade de tempo em ps.
set_max_fanout     16   [current_design]
set_max_transition 0.45 [current_design]