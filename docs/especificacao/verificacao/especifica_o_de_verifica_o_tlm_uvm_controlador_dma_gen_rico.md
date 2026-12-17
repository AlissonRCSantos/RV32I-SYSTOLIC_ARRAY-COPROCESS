```text
  .:::.   .:::.
 :::::::.:::::::
 :::::::::::::::
 ':::::::::::::'
   ':::::::::'
     ':::::'
       ':'
  "Força Yasmin"
```

# Especificação de Verificação TLM+UVM — Controlador DMA Genérico (`dma_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `dma_env` verifica de forma isolada o módulo `dma_controller` em todas as suas combinações de operação: transferências `RAM -> AXI4-Lite` (`DIR = 0`), `AXI4-Lite -> RAM` (`DIR = 1`), endereço AXI fixo ou incremental (`AXI_INC = 0/1`), diferentes comprimentos de bloco (`XFER_LEN` de `0` até valores altos), *backpressure* tanto no lado da memória (`mem_ready_i = 0`) quanto no lado AXI4-Lite (`awready`, `wready`, `arready`, `bvalid`, `rvalid`), e injeção de erros (`BRESP`/`RRESP = SLVERR` e `START` com `BUSY = 1`).

Os agentes criados neste ambiente são reutilizáveis em modo `UVM_PASSIVE` nos ambientes superiores (`memory_front_end_env` e `soc_top_env`), com saída de depuração controlada pelos níveis de verbosidade do UVM (`UVM_LOW`, `UVM_MEDIUM`, `UVM_HIGH`, `UVM_DEBUG`).

---

## 2. Top-Level do Testbench (`dma_uvm_tb`)

O módulo `dma_uvm_tb` é o topo não sintetizável responsável por:
1. Gerar `clk_i` e `rst_n_i` (reset inicial ativo baixo).
2. Instanciar as interfaces virtuais (`dma_cfg_if`, `dma_mem_if`, `dma_axi_if`).
3. Instanciar o DUT (`dma_controller`) e conectar todas as interfaces às suas respectivas portas (`cfg_*`, `mem_*`, `m_axi_*`).
4. Registrar as interfaces no `uvm_config_db` para consumo pelos agentes do `dma_env`.
5. Chamar `run_test()` para iniciar o teste UVM selecionado via `+UVM_TESTNAME=<nome_do_teste>`.

```text
+-----------------------------------------------------------------------------+
|                              dma_uvm_tb (module)                            |
|                                                                             |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                      |
|                                                                             |
|  +---------------+   dma_cfg_if   +----------------+   dma_mem_if           |
|  |  dma_cfg_agt  | <------------> | dma_controller | <-----------+          |
|  | (ACT/PASS)    |                |     (DUT)      |             |          |
|  +---------------+                +-------+--------+             |          |
|                                           | dma_axi_if           v          |
|  +---------------+                        |               +---------------+ |
|  |  dma_axi_agt  | <----------------------+               |  dma_mem_agt  | |
|  | (ACT/PASS)    |                                        |  (ACT/PASS)   | |
|  +---------------+                                        +---------------+ |
|                                                                             |
|  initial: uvm_config_db#(virtual ...)::set(...) + run_test();               |
+-----------------------------------------------------------------------------+
```

---

## 3. Arquitetura do Ambiente (`dma_env`)

```text
                       +---------------------------------------------------+
                       |                 dma_env (uvm_env)                 |
                       |                                                   |
   +---------------+   |   +------------------+     +------------------+   |
   |  dma_cfg_agt  |---+-->|  ap_cfg          |---->|  dma_scoreboard  |   |
   | (UVM_ACTIVE / |   |   +------------------+     |  (Python DPI-C   |   |
   |  UVM_PASSIVE) |   |                            |   Golden Model)  |   |
   +---------------+   |   +------------------+     +--------^---------+   |
                       |   |                  |              |             |
   +---------------+   |   | dma_cov_collect  |<-------------+             |
   |  dma_mem_agt  |---+-->| (Covergroups)    |  (ap_cfg, ap_mem, ap_axi)  |
   | (UVM_ACTIVE / |   |   +------------------+                            |
   |  UVM_PASSIVE) |   |                                                   |
   +---------------+   |   +------------------+                            |
                       |   | ap_mem / ap_axi  |                            |
   +---------------+   |   +------------------+                            |
   |  dma_axi_agt  |---+                                                   |
   | (UVM_ACTIVE / |                                                       |
   |  UVM_PASSIVE) |                                                       |
   +---------------+                                                       |
                       +---------------------------------------------------+
```

### Configuração de Modo Ativo/Passivo
Cada agente lê a chave `is_active` via `uvm_config_db`:

```systemverilog
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.cfg_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.mem_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.axi_agt", "is_active", UVM_ACTIVE);
```

* **No `dma_env` isolado:** os três agentes operam em `UVM_ACTIVE`.
* **No `soc_top_env` / integração:** os agentes podem ser chaveados para `UVM_PASSIVE` (instanciando apenas o `monitor`, sem `driver` nem `sequencer`).

---

## 4. Modelagem das Transactions e Sequence Items

### 4.1. `dma_cfg_seq_item` (Interface de Configuração `cfg_*`)
Representa um acesso de leitura ou escrita aos registradores MMIO do `dma_controller` (`CTRL`, `STATUS`, `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `XFER_CNT`).

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `we` | `logic` | `rand` | `1` = Escrita, `0` = Leitura. |
| `addr` | `logic [7:0]` | `rand` | Offset do registrador (`0x00`, `0x04`, `0x08`, `0x0C`, `0x10`, `0x14`). |
| `be` | `logic [3:0]` | `rand` | Máscara de *byte-enable* (default `4'b1111`). |
| `wdata` | `logic [31:0]` | `rand` | Dado a ser escrito (ex.: endereço base, `XFER_LEN`, bits de `CTRL`). |
| `rdata` | `logic [31:0]` | observado | Dado retornado pelo DUT em leituras (ex.: `STATUS`, `XFER_CNT`). |
| `ready` | `logic` | observado | Confirmação `cfg_ready_o`. |

* **Constraints principais:**
  * `c_addr_valid`: `addr inside {8'h00, 8'h04, 8'h08, 8'h0C, 8'h10, 8'h14};`
  * `c_word_align`: `addr[1:0] == 2'b00;`

---

### 4.2. `dma_mem_seq_item` (Interface Nativa de Memória `mem_*`)
Representa uma transação *single-word* entre o DMA e o modelo reativo de Dual-Port RAM.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `we` | `logic` | observado | `1` = Escrita (`C`), `0` = Leitura (`A` ou `B`). |
| `addr` | `logic [31:0]` | observado | Endereço da Dual-Port RAM requisitado pelo DMA. |
| `be` | `logic [3:0]` | observado | Máscara de bytes (`4'b1111`). |
| `wdata` | `logic [31:0]` | observado | Palavra escrita pelo DMA na RAM (`DIR = 1`). |
| `rdata` | `logic [31:0]` | `rand` (resp) | Palavra fornecida pelo responder de memória em leituras (`DIR = 0`). |
| `stall_cycles` | `int unsigned` | `rand` | Número de ciclos mantendo `mem_ready_i = 0` para simular conflito de arbitragem/latência. |

* **Constraints principais:**
  * `c_stall_dist`: `stall_cycles dist {0 := 60, 1 := 25, [2:5] := 15};`

---

### 4.3. `dma_axi_seq_item` (Interface AXI4-Lite `m_axi_*`)
Representa uma transação *single-beat* de escrita (`AW/W/B`) ou leitura (`AR/R`) no barramento AXI4-Lite.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `is_write` | `logic` | observado | `1` = Transação de escrita (`AW/W/B`), `0` = Leitura (`AR/R`). |
| `addr` | `logic [31:0]` | observado | Endereço `awaddr` ou `araddr`. |
| `wdata` | `logic [31:0]` | observado | Dado `wdata` enviado pelo DMA (`DIR = 0`). |
| `wstrb` | `logic [3:0]` | observado | Máscara `wstrb` (`4'b1111`). |
| `rdata` | `logic [31:0]` | `rand` (resp) | Dado `rdata` retornado pelo responder escravo (`DIR = 1`). |
| `resp` | `logic [1:0]` | `rand` (resp) | `bresp` ou `rresp` (`2'b00` = `OKAY`, `2'b10` = `SLVERR`). |
| `aw_delay` | `int unsigned` | `rand` | Atraso em ciclos antes de ativar `awready`. |
| `w_delay` | `int unsigned` | `rand` | Atraso em ciclos antes de ativar `wready`. |
| `b_delay` | `int unsigned` | `rand` | Atraso em ciclos antes de ativar `bvalid`. |
| `ar_delay` | `int unsigned` | `rand` | Atraso em ciclos antes de ativar `arready`. |
| `r_delay` | `int unsigned` | `rand` | Atraso em ciclos antes de ativar `rvalid`. |

* **Constraints principais:**
  * `c_resp_ok_bias`: `resp dist {2'b00 := 95, 2'b10 := 5};` (sobrescrita para `100% SLVERR` no `dma_error_injection_test`).
  * `c_delays`: todos os delays `inside {[0:4]};`.

---

## 5. Integração com o Golden Model (Python via DPI-C)

Um módulo Python (`dma_ref_model.py`) encapsulado em C (`dma_dpi_wrapper.c`) é importado pelo `dma_scoreboard` via `import "DPI-C"`:

* **`dpi_dma_configure(int mem_addr, int axi_addr, int xfer_len, int dir, int axi_inc)`**: Inicializa o estado esperado do modelo Python quando `CTRL.START = 1` é monitorado.
* **`dpi_dma_step_mem_read(int addr, int data)` / `dpi_dma_step_axi_write(int addr, int data)`**: Valida o fluxo `DIR = 0` (`RAM -> AXI`).
* **`dpi_dma_step_axi_read(int addr, int data)` / `dpi_dma_step_mem_write(int addr, int data)`**: Valida o fluxo `DIR = 1` (`AXI -> RAM`).
* **`dpi_dma_check_status(int status_obs, int xfer_cnt_obs)`**: Compara `STATUS` (`BUSY`, `DONE`, `ERR`) e `XFER_CNT` ao final da transferência.

---

## 6. Plano de Cobertura Funcional (`dma_coverage`)

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_dma_cfg`** | `cp_dir` | `MEM_TO_AXI (0)`, `AXI_TO_MEM (1)` | 100% |
| | `cp_axi_inc` | `FIXED (0)`, `INCR (1)` | 100% |
| | `cp_xfer_len` | `zero (0)`, `single (1)`, `small (2..15)`, `matrix_4x4 (16)`, `matrix_8x8 (64)`, `large (65..256)` | 100% |
| | `cp_soft_rst` | Reset por software em `IDLE` e durante `BUSY` | 100% |
| | `cx_mode_len` | Cross entre `cp_dir`, `cp_axi_inc` e `cp_xfer_len` | 100% |
| **`cg_dma_errors`** | `cp_bresp` / `cp_rresp` | `OKAY (2'b00)`, `SLVERR (2'b10)` | 100% |
| | `cp_start_while_busy` | Escrita de `CTRL.START = 1` enquanto `STATUS.BUSY == 1` | 100% |
| **`cg_dma_stress`** | `cp_mem_stall` | `0` ciclos, `1` ciclo, `2..5` ciclos de `mem_ready_i = 0` | 100% |
| | `cp_axi_bp` | *Backpressure* em `awready`, `wready`, `arready`, `bvalid`, `rvalid` | 100% |

---

## 7. Lista de Testes Planejados

1. **`dma_sanity_test`:** Transferência simples de 4 palavras nos dois sentidos (`DIR = 0` e `DIR = 1`), sem atrasos.
2. **`dma_matrix_sizes_test`:** Transferências equivalentes a matrizes $2 \times 2$ (`4`), $4 \times 4$ (`16`) e $8 \times 8$ (`64`) nos modos `AXI_INC = 0` e `1`.
3. **`dma_zero_len_test`:** Verifica o caso de borda `XFER_LEN = 0` (deve ir direto a `DONE` sem disparar transações de memória ou AXI).
4. **`dma_backpressure_test`:** Injeta atrasos aleatórios em `mem_ready_i` e nos sinais `ready/valid` do AXI4-Lite.
5. **`dma_error_injection_test`:** Força `SLVERR` em `BRESP` e `RRESP` e testa disparo com `BUSY = 1`, validando `STATUS.ERR`.
6. **`dma_soft_rst_test`:** Aciona `CTRL.SOFT_RST = 1` no meio de uma transferência ativa e verifica recuperação limpa para `IDLE`.
7. **`dma_random_test`:** Sequência *constrained-random* combinando direções, comprimentos, atrasos e erros.