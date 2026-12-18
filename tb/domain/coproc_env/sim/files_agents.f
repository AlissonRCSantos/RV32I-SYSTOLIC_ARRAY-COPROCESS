// Interfaces e pacote do agente reativo do coproc_env.
// coproc_cfg_if e dma_axi_if sao os mesmos arquivos do mfe_env (uma unica definicao
// por nome no projeto); coproc_irq_if e dma_emu_cfg_if sao deste ambiente.
+incdir+$ENV/agents/coproc_cfg_agent
+incdir+$ENV/agents/irq_agent
+incdir+$ENV/agents/dma_emu_agent

$ENV/../mfe_env/agents/coproc_cfg_slave_agent/coproc_cfg_if.sv
$ENV/../mfe_env/agents/dma_axi_slave_agent/dma_axi_if.sv
$ENV/agents/irq_agent/coproc_irq_if.sv
$ENV/agents/dma_emu_agent/dma_emu_cfg_if.sv

$ENV/agents/dma_emu_agent/dma_emu_agent_pkg.sv
