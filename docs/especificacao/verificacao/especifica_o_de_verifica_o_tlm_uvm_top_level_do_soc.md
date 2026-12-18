# Especificação de Verificação TLM+UVM — Top-Level do SoC (`soc_top_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `soc_top_env` valida o sistema completo integrado (**`soc_top`**) — composto por `core_rv32i`, `imem`, `memory_front_end` (`memory_decoder`, `bus_arbiter` e `dma_controller`), `dual_port_ram` e `systolic_coprocessor` — sob execução real de firmware em Assembly/C.

Diferentemente dos cinco sub-ambientes anteriores (guiados por *drivers* e *sequences* UVM injetando transações diretamente nos barramentos), o `soc_top` expõe externamente apenas `clk_i` e `rst_n_i`. Por isso, a verificação do topo adota uma arquitetura **guiada por programas** (no estilo `riscv-tests` / `riscv-dv`):
* Os estímulos são programas compilados (`.hex`) carregados dinamicamente na `u_imem` e matrizes de entrada carregadas na `u_dmem`.
* Todos os agentes UVM desenvolvidos nos subdomínios são reutilizados em modo **`UVM_PASSIVE`** (conectados aos barramentos internos via `bind` fora de síntese) para observabilidade, depuração seletiva por verbosidade UVM, checagem de protocolo em tempo real e cobertura funcional de sistema.
* O encerramento determinístico dos testes ocorre por meio de macros padronizadas escrevendo em um endereço reservado de controle (`TOHOST_ADDR`) na memória de dados, protegido por um *Watchdog Timer* de ciclos.

---

## 2. Top-Level do Testbench (`soc_top_uvm_tb`)

O módulo `soc_top_uvm_tb` é o topo não sintetizável responsável por:
1. Definir e propagar os parâmetros de elaboração (`ARRAY_SIZE`, `ROUND_MODE`, `SHIFT_BITS`, `DATA_WIDTH = 32`, `ADDR_WIDTH = 32`, `IMEM_WORDS = 4096`, `DMEM_WORDS = 16384`) para o DUT (`soc_top`) e para o `uvm_config_db`.
2. Gerar `clk_i` e `rst_n_i`.
3. Carregar dinamicamente os binários de teste na `u_imem` e na `u_dmem` por meio de *plusargs* (`+IMEM_HEX` e `+DMEM_HEX`), permitindo compilar o ambiente uma única vez por configuração de síntese e executar toda a suíte de programas sem recompilar o RTL.
4. Acoplar todas as interfaces virtuais passivas aos sinais internos do `soc_top` por meio de blocos `bind` protegidos por `` `ifndef SYNTHESIS ``, preservando o RTL do `soc_top` intacto para síntese no Cadence Genus.
5. Registrar as interfaces, parâmetros e *handles* de acesso *backdoor* à memória no `uvm_config_db` e invocar `run_test()`.

```text
+-----------------------------------------------------------------------------------------+
|                                 soc_top_uvm_tb (module)                                 |
|                     Parameters: ARRAY_SIZE, ROUND_MODE, SHIFT_BITS                      |
|           Plusargs: +IMEM_HEX, +DMEM_HEX, +WATCHDOG_CYCLES, +ENABLE_CORE_ISS            |
|                                                                                         |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                                  |
|                                                                                         |
|                         +----------------------- soc_top (DUT) ----------------------+  |
|                         |  u_imem <---> u_core <---> u_mem_fe <---> u_coproc         |  |
|                         |               (RV32I)        |  |         (Systolic)       |  |
|                         |                              v  v                          |  |
|                         |                            u_dmem (64 KB Dual-Port)        |  |
|                         +-----------------------------+------------------------------+  |
|                                                       |                                 |
|                        bind (`ifndef SYNTHESIS)       | backdoor $readmemh / peek       |
|                                                       v                                 |
|  +-----------------------------------------------------------------------------------+  |
|  | Interfaces Virtuais Passivas (apenas observação):                                 |  |
|  | core_imem_if | core_dmem_if | core_commit_if | coproc_cfg_if | coproc_irq_if      |  |
|  | dma_cfg_if   | dma_axi_if   | ram_porta_if   | ram_portb_if                       |  |
|  +-----------------------------------------------------------------------------------+  |
|                                                                                         |
|  initial: carrega +IMEM_HEX / +DMEM_HEX -> uvm_config_db::set(...) -> run_test();       |
+-----------------------------------------------------------------------------------------+
```

### 2.1. Carga Dinâmica de Programas e Dados (`.hex`)
```systemverilog
`ifndef SYNTHESIS
  string imem_hex_path = "";
  string dmem_hex_path = "";

  initial begin
    // Aguarda inicialização padrão dos módulos (fallback pelos parâmetros do soc_top)
    #0;
    if ($value$plusargs("IMEM_HEX=%s", imem_hex_path)) begin
      $readmemh(imem_hex_path, u_dut.u_imem.mem_r);
      `uvm_info("TB_LOAD", $sformatf("IMEM carregada via plusarg: %s", imem_hex_path), UVM_LOW)
    end
    if ($value$plusargs("DMEM_HEX=%s", dmem_hex_path)) begin
      $readmemh(dmem_hex_path, u_dut.u_dmem.mem_r);
      `uvm_info("TB_LOAD", $sformatf("DMEM carregada via plusarg: %s", dmem_hex_path), UVM_LOW)
    end
  end
`endif
```

### 2.2. Acoplamento Passivo via `bind`
Os blocos `bind` conectam as interfaces virtuais dos agentes reutilizados diretamente aos fios internos (`*_w`) do `soc_top` e ao estágio `WB` do `u_core`, sem adicionar portas ao `soc_top`:

```systemverilog
`ifndef SYNTHESIS
  bind soc_top core_imem_if   u_mon_imem_if      (.clk_i(clk_i), .rst_n_i(rst_n_i), /* imem_*_w */);
  bind soc_top core_dmem_if   u_mon_dmem_if      (.clk_i(clk_i), .rst_n_i(rst_n_i), /* core_dmem_*_w */);
  bind soc_top coproc_cfg_if  u_mon_coproc_if    (.clk_i(clk_i), .rst_n_i(rst_n_i), /* coproc_cfg_*_w */);
  bind soc_top dma_cfg_if     u_mon_dma_cfg_if   (.clk_i(clk_i), .rst_n_i(rst_n_i), /* dma_cfg_*_w */);
  bind soc_top dma_axi_if     u_mon_dma_axi_if   (.clk_i(clk_i), .rst_n_i(rst_n_i), /* axi_*_w */);
  bind soc_top ram_dp_if      u_mon_ram_dp_if    (.clk_i(clk_i), .rst_n_i(rst_n_i), /* ram_porta/b_*_w */);
  bind soc_top coproc_irq_if  u_mon_irq_if       (.clk_i(clk_i), .rst_n_i(rst_n_i), .irq_i(irq_w));
  bind core_rv32i core_commit_if u_mon_commit_if (.clk_i(clk_i), .rst_n_i(rst_n_i), /* estágio WB + CSRs */);
`endif
```

---

## 3. Arquitetura do Ambiente (`soc_top_env`)

```text
                       +---------------------------------------------------------------+
                       |                     soc_top_env (uvm_env)                     |
                       |                                                               |
   +---------------+   |   +------------------------+     +-------------------------+  |
   | core_imem_agt |---+-->| ap_imem / ap_dmem      |---->|                         |  |
   | core_dmem_agt |   |   +------------------------+     |   soc_top_scoreboard    |  |
   | (UVM_PASSIVE) |   |                                  |  Camada 1: End-to-End   |  |
   +---------------+   |   +------------------------+     |    (coproc_ref_model)   |  |
                       |   | ap_coproc / ap_irq     |---->|  Camada 2: Fluxo SoC    |  |
   +---------------+   |   +------------------------+     |    (IRQ, ISR, Árbitro)  |  |
   |coproc_cfg_agt |---+                                  |  Camada 3: Core ISS     |  |
   | dma_cfg_agt   |   |   +------------------------+     |    (Opcional DPI-C)     |  |
   | dma_axi_agt   |---+-->| ap_dma_cfg / ap_axi    |---->+------------^------------+  |
   | (UVM_PASSIVE) |   |   +------------------------+                  |               |
   +---------------+   |               |                               |               |
                       |               v                               |               |
   +---------------+   |   +------------------------+                  |               |
   |  ram_dp_agt   |---+-->| ap_ram_a / ap_ram_b    |------------------+               |
   | (UVM_PASSIVE) |   |   +-----------+------------+                                  |
   +---------------+   |               |                  +-------------------------+  |
                       |               +----------------->|    soc_top_coverage     |  |
   +---------------+   |                                  |  (Cobertura Enxuta de   |  |
   |core_commit_mon|---+--> ap_commit ------------------->|   Integração / Sistema) |  |
   |tohost_monitor |---+--> ap_tohost  (Encerra teste)    +-------------------------+  |
   | watchdog_comp |---+--> Timeout fatal contra deadlock                              |
   +---------------+   +---------------------------------------------------------------+
```

### 3.1. Configuração Passiva e Controle de Verbosidade por Subdomínio
No `build_phase` do `soc_top_env`, todos os agentes reutilizados são obrigatoriamente configurados como **`UVM_PASSIVE`** (instanciando apenas seus monitores, sem *drivers* nem *sequencers*):

```systemverilog
uvm_config_db#(uvm_active_passive_enum)::set(this, "core_imem_agt",  "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(this, "core_dmem_agt",  "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(this, "coproc_cfg_agt", "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_cfg_agt",    "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(this, "dma_axi_agt",    "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(this, "ram_dp_agt",     "is_active", UVM_PASSIVE);
```

> **Observação Arquitetural (Depuração Granular via Verbosidade UVM):**
> Em execução nominal de regressão (`+UVM_VERBOSITY=UVM_MEDIUM`), apenas eventos macro são exibidos: carga dos `.hex`, início/fim de cada multiplicação matricial, entrada/saída de ISR, veredito do scoreboard e resultado `tohost`. Caso ocorra falha em um programa específico, habilita-se o *trace* palavra-a-palavra somente do subsistema suspeito pela linha de comando, sem recompilar:
> * Exemplo (depurar apenas AXI4-Lite e DMA): `+uvm_set_verbosity=uvm_test_top.env.dma_axi_agt.*,ALL,UVM_HIGH,run`
> * Exemplo (depurar commit do RV32I): `+uvm_set_verbosity=uvm_test_top.env.core_commit_mon,ALL,UVM_HIGH,run`

### 3.2. Watchdog Timer (`soc_watchdog`)
Componente passivo acoplado ao `clk_i` que conta ciclos após a saída de reset (`rst_n_i == 1`). Caso o firmware não escreva em `TOHOST_ADDR` dentro do limite definido por `+WATCHDOG_CYCLES=<N>` (padrão sugerido: `50_000` ciclos para $2 \times 2$ / $4 \times 4$ e `150_000` para $8 \times 8$), o *watchdog* interrompe a simulação com `uvm_fatal`, imprimindo o último `PC` aposentado, o estado atual de `STATUS` do coprocessador e do DMA, e se `irq_w` estava pendente.

---

## 4. Convenção de Programas de Teste, Macros e Sinalização (`tohost`)

### 4.1. Mapa de Memória de Controle do Testbench
Os últimos 16 bytes da `dual_port_ram` (64 KB: `0x0000_0000` – `0x0000_FFFF`) ficam reservados para comunicação entre o firmware e o testbench, mantendo `0x0000_0000` – `0x0000_FFEF` livres para matrizes, variáveis globais e pilha (*stack*):

| Endereço | Símbolo | Uso no Firmware e no Testbench |
| :---: | :--- | :--- |
| `0x0000_FFF0` | `TOHOST_ADDR` | Escrita de encerramento do teste monitorada pelo `tohost_monitor`. |
| `0x0000_FFF4` | `AUX_ISR_CNT_ADDR` | Contador opcional incrementado pela ISR para auditoria de interrupções. |
| `0x0000_FFF8` | `AUX_SUBTEST_ADDR` | Espelho opcional do índice de subteste atual (além do registrador `gp` / `x3`). |
| `0x0000_FFFC` | `STACK_TOP` | Sugestão de topo inicial do ponteiro de pilha (`sp` = `0x0000_FFF0`). |

### 4.2. Codificação `PASS / FAIL` (Padrão `riscv-tests`)
* **`TEST_PASS`:** firmware grava `32'h0000_0001` em `TOHOST_ADDR` e entra em laço de parada (`j .`).
* **`TEST_FAIL(code)`:** firmware grava `(code << 1) | 1` (com `code` diferente de `0`, espelhando o número do subteste mantido em `gp`/`x3`) em `TOHOST_ADDR` e entra em laço de parada (`j .`).
* O `tohost_monitor` intercepta qualquer escrita (`we == 1`) em `TOHOST_ADDR` na interface `core_dmem_if` (ou Porta A da RAM), publica um `soc_tohost_seq_item` e solicita o encerramento limpo da `run_phase` (via `drop_objection`) após o `soc_top_scoreboard` concluir a checagem final da memória.

### 4.3. Biblioteca de Macros para os Programas (`soc_test_macros.S` / `soc_test_macros.h`)
Para padronizar os programas de teste e facilitar sua escrita por toda a equipe, define-se um cabeçalho compartilhado com as macros essenciais:

```asm
// Endereços base do SoC
.equ TOHOST_ADDR,       0x0000FFF0
.equ AUX_ISR_CNT_ADDR,  0x0000FFF4
.equ COPROC_BASE,       0x10000000
.equ COPROC_CTRL,       0x00
.equ COPROC_STATUS,     0x04
.equ COPROC_ADDR_A,     0x08
.equ COPROC_ADDR_B,     0x0C
.equ COPROC_ADDR_C,     0x10
.equ COPROC_DIM_M,      0x14

// Encerra o teste com sucesso
.macro TEST_PASS
    li   t0, TOHOST_ADDR
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b
.endm

// Encerra o teste com código de erro (1..N)
.macro TEST_FAIL code
    li   gp, \code
    li   t0, TOHOST_ADDR
    li   t1, ((\code << 1) | 1)
    sw   t1, 0(t0)
1:  j    1b
.endm

// Configura endereços das matrizes e dispara o coprocessador
.macro COPROC_START addr_a, addr_b, addr_c, irq_en
    li   t0, COPROC_BASE
    li   t1, \addr_a
    sw   t1, COPROC_ADDR_A(t0)
    li   t1, \addr_b
    sw   t1, COPROC_ADDR_B(t0)
    li   t1, \addr_c
    sw   t1, COPROC_ADDR_C(t0)
    li   t1, ((\irq_en << 1) | 1)   // bit[1]=IRQ_EN, bit[0]=START
    sw   t1, COPROC_CTRL(t0)
.endm

// Aguarda STATUS.DONE == 1 por polling e limpa W1C
.macro COPROC_POLL_WAIT
    li   t0, COPROC_BASE
1:  lw   t1, COPROC_STATUS(t0)
    andi t1, t1, 0x2                // bit[1] = DONE
    beqz t1, 1b
    li   t1, 0x2
    sw   t1, COPROC_STATUS(t0)      // limpa DONE (W1C)
.endm
```

---

## 5. Modelagem das Transactions e Eventos de Sistema

Como todos os barramentos internos são observados por agentes passivos, este ambiente reutiliza integralmente os *sequence items* já definidos nos sub-ambientes:
* **`core_imem_seq_item`** e **`core_commit_seq_item`** *(de `core_rv32i_env`)*
* **`core_dmem_seq_item`** e **`ram_dp_seq_item`** *(de `mfe_env`)*
* **`coproc_cfg_seq_item`** e **`coproc_irq_seq_item`** *(de `coproc_env`)*
* **`dma_cfg_seq_item`** e **`dma_axi_seq_item`** *(de `dma_env`)*

Apenas duas estruturas leves específicas de sistema são adicionadas no `soc_top_env`:

### 5.1. `soc_tohost_seq_item` (Monitoramento de Encerramento)
| Campo | Tipo | Direção | Descrição |
| :--- | :--- | :---: | :--- |
| `raw_value` | `logic [31:0]` | observado | Palavra escrita pelo firmware em `TOHOST_ADDR`. |
| `passed` | `bit` | derivado | `1` se `raw_value == 32'h0000_0001`; `0` caso contrário. |
| `fail_code` | `int unsigned` | derivado | `raw_value >> 1` (índice do subteste que falhou quando `passed == 0`). |
| `cycle_count` | `longint unsigned` | observado | Total de ciclos decorridos desde o fim do reset até o encerramento (útil para relatórios de desempenho). |

### 5.2. `soc_matmul_op_item` (Registro Interno de Operação no Scoreboard)
Agrupa os metadados de cada operação matricial disparada durante a execução de um programa (`op_id`, `addr_a`, `addr_b`, `addr_c`, `irq_en`, `start_cycle`, `last_dma_c_write_cycle`, `irq_rise_cycle`, `isr_entry_cycle`, `mret_cycle`, `soft_rst_aborted`), permitindo validar múltiplas multiplicações encadeadas dentro de um mesmo firmware.

---

## 6. Scoreboard em 3 Camadas e Integração com Golden Models (Python via DPI-C)

O `soc_top_scoreboard` valida a execução em **três camadas complementares**, combinando os Golden Models em Python (`coproc_ref_model.py` e `rv32i_ref_model.py`) via DPI-C:

### Camada 1 — Validação End-to-End de Matrizes (Obrigatória)
* Na `build_phase`, lê `ARRAY_SIZE`, `ROUND_MODE` e `SHIFT_BITS` do `uvm_config_db` e inicializa o modelo Python via `dpi_coproc_init(ARRAY_SIZE, ROUND_MODE, SHIFT_BITS)`.
* Sempre que `ap_coproc_cfg` registra escrita em `CTRL.START = 1` (com `STATUS.BUSY == 0`), o scoreboard captura `ADDR_A`, `ADDR_B`, `ADDR_C` e `IRQ_EN`.
* A partir das leituras reais feitas pelo DMA na Porta B (`ap_ram_b`) — ou por leitura *backdoor* de `u_dmem.mem_r` nos endereços `ADDR_A` e `ADDR_B` antes de `DMA_C` — alimenta `dpi_coproc_push_a` e `dpi_coproc_push_b` e chama `dpi_coproc_compute()`.
* Ao término da gravação de $C$ pelo DMA na Porta B (e também na conferência final quando `TOHOST_ADDR` recebe `PASS`), compara cada um dos $N^2$ (`ARRAY_SIZE`$^2$) elementos gravados em $[\text{ADDR\_C},\ \text{ADDR\_C} + 4N^2 - 4]$ via `dpi_coproc_check_c(idx, obs_val)`.
* **Integridade de Memória:** verifica que o DMA não realizou escritas fora da janela de `ADDR_C` e que não corrompeu `TOHOST_ADDR` nem a pilha do firmware.

### Camada 2 — Validação de Fluxo de Sistema, Interrupção e Árbitro (Obrigatória)
* **Sequência Causal da Interrupção (`IRQ_EN = 1`):** verifica obrigatoriamente a ordem temporal:
  $$\text{Última escrita de } C \text{ em Porta B} < \text{Subida de } \text{irq\_w} < \text{Entrada em } \text{mtvec} < \text{Escrita W1C em } \text{STATUS.DONE} < \text{Queda de } \text{irq\_w} \le \text{MRET}$$
  Qualquer subida de `irq_w` antes da última palavra de $C$ ser gravada na Porta B dispara `UVM_ERROR` imediato.
* **Modo *Polling* ou Interrupção Mascarada:** quando `IRQ_EN == 0` (ou `mie.MEIE == 0` / `mstatus.MIE == 0`), verifica que o `u_core` não desvia para `mtvec` mesmo após `STATUS.DONE` subir.
* **Segurança do Árbitro (`bus_arbiter`):** monitora `ap_ram_a` e `ap_ram_b` ciclo a ciclo, garantindo que nunca ocorram duas escritas simultâneas no mesmo `addr[15:2]` e que todo *stall* aplicado ao Core resulte na conclusão sem perda da escrita na borda seguinte.
* **Veredito `tohost`:** se `soc_tohost_seq_item.passed == 0`, reporta `UVM_ERROR` com o `fail_code` retornado pelo firmware.

### Camada 3 — Modo *Lockstep* Opcional do Core (`+ENABLE_CORE_ISS=1`)
* Desligado por padrão para acelerar regressões longas com matrizes $8 \times 8$, mas ativável a qualquer momento via `+ENABLE_CORE_ISS=1` (ou obrigatório no `prog_boot_rv32i`).
* Consome `ap_commit` do `core_commit_mon`, chama `dpi_rv32i_step(instr, mem_rdata, irq_level)` e `dpi_rv32i_take_irq(epc)` no `rv32i_ref_model.py`, comparando *lockstep* `PC`, `rd_wdata` e CSRs.
* Como o ISS recebe o `mem_rdata` efetivamente lido do barramento `core_dmem_if` (incluindo leituras dinâmicas de `STATUS` do coprocessador durante *polling*), o modelo permanece sincronizado com o hardware mesmo em acessos MMIO não determinísticos.

---

## 7. Plano de Cobertura Funcional e de Código (`soc_top_coverage`)

> **Observação Arquitetural (Cobertura Enxuta de Sistema vs. Sub-ambientes):**
> O `soc_top_env` **não** instancia indiscriminadamente os *covergroups* unitários dos sub-ambientes, pois diversos *bins* tornam-se estruturalmente inalcançáveis no SoC integrado (por exemplo, o `coproc_dma_ctrl` sempre programa o DMA com `AXI_INC = 0` e `XFER_LEN = ARRAY_SIZE`$^2$, o que deixaria *bins* de `AXI_INC = 1`, `XFER_LEN = 0` ou blocos maiores que 64 palavras permanentemente zerados). A cobertura microarquitetural exaustiva permanece nos sub-ambientes (`dma_env`, `coproc_env`, `mfe_env`, `core_rv32i_env`), enquanto o `soc_top_coverage` concentra-se exclusivamente nas interações de sistema.

### 7.1. Covergroups Funcionais de Sistema

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_soc_config`** | `cp_array_size` | $2 \times 2$, $4 \times 4$, $8 \times 8$ (coletado via parâmetro / leitura de `DIM_M`) | 100% *(no merge)* |
| | `cp_round_mode` | `TRUNC (0)`, `ROUND (1)` | 100% *(no merge)* |
| | `cp_ctrl_mode` | `IRQ_EN = 1` (interrupção) e `IRQ_EN = 0` (*polling*) | 100% |
| | `cx_cfg_mode` | Cross entre `cp_array_size`, `cp_round_mode` e `cp_ctrl_mode` | 100% *(no merge)* |
| **`cg_soc_fw_flow`** | `cp_cpu_while_busy` | Com `STATUS.BUSY == 1`: CPU em *polling*, CPU executando código útil (ALU/RAM) em paralelo, e tentativa de `START` com `BUSY == 1` (`STATUS.ERR`) | 100% |
| | `cp_op_pattern` | Operação única, operações encadeadas/consecutivas sem reset, e `SOFT_RST` seguido de recuperação válida | 100% |
| | `cp_mem_layout` | Regiões disjuntas, *in-place* (`ADDR_C == ADDR_A` ou `ADDR_C == ADDR_B`), borda inferior (`0x0000`) e região alta útil (abaixo de `TOHOST_ADDR`) | 100% |
| | `cp_signed_mix` | Operandos positivos, negativos, zero e extremos `INT32` (`MAX_POS`/`MIN_NEG`) trafegados pelo firmware | 100% |
| **`cg_soc_concurrency`** | `cp_arbiter_hit` | Sem conflito, leitura do Core + escrita do DMA no mesmo endereço, e escrita do Core + escrita do DMA no mesmo `addr[15:2]` (*stall* real no pipeline) | 100% |
| | `cp_core_store_stall` | *Stall* do árbitro ocorrendo durante `SW`, `SH` e `SB` do `core_rv32i` | 100% |
| | `cp_mmio_during_dma` | Core lendo/escrevendo MMIO (`0x1000_0000`–`0x1000_001C`) enquanto o DMA transfere pela Porta B | 100% |
| **`cg_soc_irq_e2e`** | `cp_irq_context` | `irq_w` atendida enquanto o Core executava instrução ALU, `Load/Store` ou desvio (`BRANCH`/`JAL`) | 100% |
| | `cp_isr_handshake` | Ciclo completo: escrita final de $C$ na Porta B $\rightarrow$ subida de `irq_w` $\rightarrow$ entrada em `mtvec` $\rightarrow$ W1C em `STATUS.DONE` $\rightarrow$ queda de `irq_w` $\rightarrow$ `MRET` | 100% |
| | `cp_irq_masked` | `STATUS.DONE == 1` sem entrada em `mtvec` (`IRQ_EN = 0`, `mie.MEIE = 0` ou `mstatus.MIE = 0`) | 100% |
| **`cg_soc_mem_term`** | `cp_addr_space` | Acessos do firmware à RAM, ao MMIO do coprocessador, à região `TOHOST_ADDR` e fora do mapa (em teste dedicado) | 100% |
| | `cp_tohost_status` | Encerramento via `PASS` (`32'h0000_0001`) | 100% |

### 7.2. Cobertura de Código e Merge no Cadence IMC
* **Toggle Coverage nas Interconexões do `soc_top`:** habilitar no Xcelium/IMC a cobertura de *toggle* nos sinais internos de ligação do `soc_top` (`imem_*_w`, `core_dmem_*_w`, `coproc_cfg_*_w`, `dma_cfg_*_w`, `axi_*_w`, `ram_porta/b_*_w`, `irq_w`) para comprovar que nenhum bit ficou desconectado ou preso em constante na integração.
* **Merge Multi-Configuração:** como `ARRAY_SIZE` (`2`, `4`, `8`) e `ROUND_MODE` (`0`, `1`) são parâmetros de elaboração, o fechamento de `cg_soc_config` é avaliado sobre o banco unificado (*merged coverage*) das regressões no Cadence IMC.

---

## 8. Suíte de Programas de Teste Planejados

Todos os programas leem dinamicamente `DIM_M` (`0x1000_0014`) para calcular $N = \text{ARRAY\_SIZE}$ e $N^2$, permitindo que o **mesmo firmware** (com arquivos `dmem_*.hex` dimensionados para $2 \times 2$, $4 \times 4$ e $8 \times 8$) seja executado nas três configurações de síntese.

| # | Programa | Objetivo Principal | Verificações-Chave |
| :-: | :--- | :--- | :--- |
| 1 | **`prog_boot_rv32i`** | Autoteste de *boot* do `core_rv32i`, CSRs (`mstatus`, `mie`, `mtvec`) e leitura/escrita em `u_dmem` (`SW`/`SH`/`SB`/`LW`/`LH`/`LB`) + acesso fora do mapa. | Executa com `+ENABLE_CORE_ISS=1`; valida pilha, desvios e `TOHOST_ADDR = PASS`. |
| 2 | **`prog_matmul_irq`** | Fluxo nominal completo: habilita interrupção externa, dispara $C = A \times B$ com `IRQ_EN = 1`, executa cálculos auxiliares na CPU enquanto `BUSY == 1`, atende a ISR em `mtvec`, limpa `STATUS.DONE` (W1C), retorna via `MRET` e confere $C$ na RAM. | Ordem causal pós-escrita de $C$ $\rightarrow$ `irq_w` $\rightarrow$ `mtvec` $\rightarrow$ `MRET`; comparação *End-to-End* Python DPI-C; registra total de ciclos. |
| 3 | **`prog_matmul_polling`** | Executa $C = A \times B$ com `IRQ_EN = 0` (e também com `IRQ_EN = 1` mas `mstatus.MIE = 0` / `mie.MEIE = 0`), aguardando `STATUS.DONE` via *polling*. | Confirma ausência de salto para `mtvec` quando mascarado e resultado exato em `ADDR_C`. |
| 4 | **`prog_matmul_chained`** | Multiplicações encadeadas $D = (A \times B) \times E$ sem reset global, incluindo etapa *in-place* (`ADDR_C == ADDR_A`) e posicionamento nas bordas da RAM (`0x0000` e região alta abaixo de `TOHOST_ADDR`). | Valida limpeza dos acumuladores internos entre operações, leitura dinâmica de `DIM_M/N/K` e preservação de memória adjacente. |
| 5 | **`prog_arbiter_stress`** | Dispara o coprocessador e, em paralelo durante `BUSY == 1`, executa um laço intenso de escritas (`SW`, `SH`, `SB`) e leituras na RAM — incluindo endereços coincidentes com a janela do DMA — e leituras periódicas no MMIO. | Valida atuação real do `bus_arbiter` (prioridade ao DMA + *stall* do pipeline do Core sem perda de dados) e paralelismo da Dual-Port RAM. |
| 6 | **`prog_signed_round`** | Carrega matrizes com valores negativos, sinais alternados, zero, `MAX_POS` (`0x7FFF_FFFF`) e `MIN_NEG` (`0x8000_0000`), além de casos com bit de guarda igual a `1` para regressões com `SHIFT_BITS` $> 0$. | Valida aritmética `INT32` ponta a ponta e o comportamento distinto entre `ROUND_MODE = 0` (truncamento) e `ROUND_MODE = 1` (arredondamento). |
| 7 | **`prog_err_and_soft_rst`** | Força escrita de `CTRL.START = 1` enquanto `STATUS.BUSY == 1` (verificando `STATUS.ERR` e limpeza W1C), aciona `CTRL.SOFT_RST = 1` durante operação ativa e em seguida executa uma multiplicação válida de recuperação. | Confirma recuperação limpa da FSM do coprocessador, do DMA e dos buffers internos sem reset global do SoC. |

---

## 9. Fluxo de Regressão e Execução (Cadence Xcelium + IMC)

1. **Compilação Única por Configuração de Síntese:** compila-se o `soc_top` + `soc_top_uvm_tb` + wrappers DPI-C uma vez para cada tupla `(ARRAY_SIZE, ROUND_MODE, SHIFT_BITS)` desejada (ex.: $2 \times 2$, $4 \times 4$, $8 \times 8$ com `ROUND_MODE = 0` e `1`), habilitando coleta de cobertura (`-coverage functional:toggle`).
2. **Execução da Suíte via *Plusargs*:** para cada programa da Seção 8, executa-se o snapshot compilado trocando apenas os arquivos `.hex` e o nome do teste de cobertura (`-covtest`):
   ```bash
   xrun -R +UVM_TESTNAME=soc_top_base_test \
        +IMEM_HEX=fw/build/prog_matmul_irq.hex \
        +DMEM_HEX=fw/data/mat_4x4_signed.hex \
        +WATCHDOG_CYCLES=50000 \
        +UVM_VERBOSITY=UVM_MEDIUM \
        -covtest soc_4x4_trunc_matmul_irq
   ```
3. **Consolidação no Cadence IMC:** ao final da regressão, executa-se o *merge* dos bancos de cobertura das configurações ($2 \times 2$, $4 \times 4$, $8 \times 8$ e `ROUND_MODE = 0/1`) para geração do relatório consolidado de cobertura funcional (`soc_top_coverage`) e de *toggle* das interconexões do `soc_top`.