# Contrato com os ambientes reutilizados

O `coproc_dma_env` **não** implementa `dma_env` nem `coproc_env`. Ele usa os componentes abaixo; qualquer
diferença de nome/campo é ajustada em **um** lugar (indicado). `contract_stubs/` tem a versão mínima compilável.

## 0. Conflito de nome
O RTL já tem um **módulo** `dma_mem_if` (`rtl/dma/dma_mem_if.sv`). A interface UVM de memória não pode ter o mesmo
nome na mesma compilação → este ambiente usa **`dma_mem_uvm_if`** (macro `DMA_MEM_UVM_IF` no top para trocar).

## 1. Interfaces (todas `interface X (input logic clk_i, input logic rst_n_i)`)
| Interface | Sinais (nomes usados no top) | Quem dirige |
|---|---|---|
| `coproc_cfg_if` | `req we be[3:0] addr[7:0] wdata[31:0] rdata[31:0] ready` | driver: req..wdata; DUT: rdata, ready |
| `dma_cfg_if` | idem | DUT (coproc→DMA); só monitor |
| `dma_axi_if` | `awaddr awprot awvalid awready wdata wstrb wvalid wready bresp bvalid bready araddr arprot arvalid arready rdata rresp rvalid rready` | DUT; só monitor |
| `dma_mem_uvm_if` | `req we be addr wdata rdata ready` | DUT: req..wdata; driver do mem agent: rdata, ready |
| `coproc_irq_if` | `irq` | DUT |

Registro no `config_db` (feito no top): chave `"vif"`, caminhos `uvm_test_top.env.<agt>*`, com
`<agt>` = `coproc_cfg_agt`, `dma_cfg_agt`, `dma_axi_agt`, `dma_mem_agt`, `irq_mon`.
Também no `config_db` (contexto `null`, `"*"`): `int ARRAY_SIZE, ROUND_MODE, SHIFT_BITS, DATA_WIDTH, ADDR_WIDTH`, `real clk_period_ns`.

## 2. Pacotes e classes
| Pacote | Classe | O que o `coproc_dma_env` usa |
|---|---|---|
| `coproc_env_pkg` | `coproc_cfg_agent` | `sqr` (`uvm_sequencer #(coproc_cfg_seq_item)`), `ap` (`uvm_analysis_port #(coproc_cfg_seq_item)`); respeita `is_active` |
| | `coproc_cfg_seq_item` | campos `we, addr, be, wdata` (rand), `rdata, ready`; constraint `addr` válido inclui 0x00..0x1C; **o driver devolve `rdata` no próprio item** |
| | `irq_monitor` | `ap` (`uvm_analysis_port #(coproc_irq_seq_item)`), `vif` tipo `virtual coproc_irq_if` |
| | `coproc_irq_seq_item`, `irq_ev_e` | `event_type` ∈ {`IRQ_ROSE`,`IRQ_FELL`} (o `timestamp` do item **não** é usado: o scoreboard carimba o tempo de recepção) |
| `dma_env_pkg` | `dma_mem_agent` | `ap`; **adaptadores** `write_word(addr,data)`, `read_word(addr)`, `set_stall(bit en, int unsigned max_cycles)` (RAM 64 KB; endereço indexa por `addr[15:2]`) |
| | `dma_cfg_agent`, `dma_axi_agent` | `ap`; modo `UVM_PASSIVE` (só monitor) |
| | `dma_mem_seq_item` | `we, addr, be, wdata, rdata` e `stall_cycles` **observado** (ciclos com `req=1` e `ready=0` até o aceite). **Leitura**: o monitor publica com `rdata` = dado entregue ao DMA |
| | `dma_cfg_seq_item` | `we, addr, be, wdata, rdata, ready` |
| | `dma_axi_seq_item` | `is_write, addr, wdata, wstrb, rdata, resp` (`resp` = bresp na escrita, rresp na leitura); 1 item por transação concluída |

**Um item por acesso aceito** nos monitores de `coproc_cfg`, `dma_cfg` e `mem` (req && ready na borda), e a
publicação ocorre na borda de amostragem do acesso (±1 ciclo de atraso é tolerado; os prazos têm folga).

## 3. Pontos únicos de adaptação
* `env/coproc_dma_env.svh`: `mem_write_word`, `mem_read_word`, `set_mem_stall` (API do `dma_mem_agent`).
* `env/coproc_dma_vseq_lib.svh`: `coproc_cfg_rw_seq` (uso do `coproc_cfg_seq_item`).
* `sim/files_reuse.f`: lista de arquivos dos dois ambientes.
