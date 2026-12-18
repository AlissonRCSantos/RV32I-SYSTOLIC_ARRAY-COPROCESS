# RV32I core + decoder + bus_arbiter + dual_port_ram (RTL)

Hierarquia (`sim/filelist.f`):
```
riscv_subsystem
 ├─ core_rv32i  (pc_reg, control_unit, imm_gen, reg_file, alu_control, alu, branch_unit,
 │               csr_unit, lsu, forwarding_control, hazard_control, pipe_regs)
 ├─ memory_decoder
 ├─ ram_read_latency_adapter   <- concilia RAM sincrona x protocolo do core (ver abaixo)
 ├─ bus_arbiter   (sem alteracoes)
 └─ dual_port_ram (sem alteracoes)
```
Portas expostas: `imem_*` (ROM de firmware externa), `irq_i`, Porta B da RAM (`dma_*`, nativa) e MMIO do coprocessador (`coproc_*`).

## Decisoes / desvios assumidos
* **Latencia de load = +1 ciclo** nos acessos a RAM: a `dual_port_ram` e de leitura sincrona, mas a spec do core
  amostra `rdata` no ciclo do `ready`. O `ram_read_latency_adapter` insere 1 espera so em loads. Stores nao esperam.
  O **DMA** (Porta B) tem `dma_ready=1` fixo (spec do arbiter) mas o `rdata` so vale no ciclo seguinte: o `dma_mem_if` deve capturar a leitura 1 ciclo depois.
* Zicsr: so CSRRW/CSRRS/CSRRWI/CSRRSI (tabela da spec). Acessos de dados devem ser alinhados.
* CSR acessado no estagio EX; `mepc` = PC da instrucao valida mais antiga nao concluida (EX > ID > IF).
* `IMEM_SYNC` (0/1) escolhe IMEM combinacional ou BRAM sincrona.

## Verificacao feita
* RTL x modelo Python (`scripts/iss.py`) em programas aleatorios, stall de MMIO 0/40%, IMEM comb e sync, ruido do DMA na Porta B.
* `programs/test_csr_irq.s`: CSRs, trap/MRET, 3 interrupcoes sem perder/duplicar instrucoes (varios alinhamentos).
* Testes unitarios existentes: `tb_alu`, `tb_bus_arbiter`, `tb_dual_port_ram`.
* `legacy/` = seu codigo original (nao usado), com os 2 bugs corrigidos acima (LUI e bypass do reg file).
