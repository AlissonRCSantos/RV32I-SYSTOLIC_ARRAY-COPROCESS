# ==============================================================================
# Constraints SDC — soc_top (Cadence GPDK045 / gsclib045 — 45 nm)
# Foco: Desempenho (100 MHz) + Eficiencia Energetica (PPA)
# Unidades da slow_vdd1v0_basicCells.lib: tempo = 1 ns | capacitancia = 1 pF
# Limites caracterizados na .lib: slew <= 0.28 ns | cap <= 0.30 pF
# ==============================================================================

set_units -time ns -capacitance pF

if {[info exists ::env(CLK_PERIOD_NS)] && $::env(CLK_PERIOD_NS) ne ""} {
    set CLK_PERIOD_NS $::env(CLK_PERIOD_NS)
} elseif {![info exists CLK_PERIOD_NS]} {
    set CLK_PERIOD_NS 10.0
}

# 1. Clock principal: 100 MHz (periodo = 10.0 ns, 50% duty cycle)
set CLK_HALF [expr {$CLK_PERIOD_NS / 2.0}]
create_clock -name clk_i -period $CLK_PERIOD_NS -waveform [list 0.0 $CLK_HALF] [get_ports clk_i]

# 2. Margem de clock (jitter do PLL + skew estimado pre-CTS)
#    Setup: 3% do periodo (0.30 ns @ 100 MHz) | Hold: 0.10 ns
set_clock_uncertainty -setup [expr {$CLK_PERIOD_NS * 0.03}] [get_clocks clk_i]
set_clock_uncertainty -hold  0.10                           [get_clocks clk_i]

# 3. Slew e latencia estimada da arvore de clock pre-CTS (dentro da tabela 0.28 ns)
set_clock_transition 0.10 [get_clocks clk_i]
set_clock_latency -source 0.20 [get_clocks clk_i]

# 4. Reset assincrono ativo baixo (fora dos caminhos sincronos de dados)
set_false_path -from [get_ports rst_n_i]

# 5. Regras de projeto (DRC) calibradas para gsclib045 (Desempenho + Energia):
#    - max_transition 0.25 ns (< 0.28 ns max da .lib): evita extrapolacao de LUT,
#      reduz potencia de curto-circuito e melhora margem de timing.
#    - max_capacitance 0.20 pF (< 0.30 pF max da .lib): limita carga capacitiva
#      por no, controlando potencia dinamica (C*V^2*f) e degradacao de slew.
#    - max_fanout 16: equilibra bufferizacao e atraso em sinais globais (en/clr).
set_max_transition  0.25 [current_design]
set_max_capacitance 0.20 [current_design]
set_max_fanout      16   [current_design]
