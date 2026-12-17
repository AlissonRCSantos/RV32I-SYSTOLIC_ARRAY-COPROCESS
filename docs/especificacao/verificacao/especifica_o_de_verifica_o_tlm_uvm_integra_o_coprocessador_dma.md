# Especificação de Verificação TLM+UVM — Integração Coprocessador + DMA (`coproc_dma_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `coproc_dma_env` valida a integração real entre os dois módulos RTL — **`systolic_coprocessor`** e **`dma_controller`** — sem a presença do `core_rv32i` nem do `bus_arbiter`. Diferentemente do ambiente unitário `coproc_env` (onde o DMA era emulado comportamentalmente), aqui os dois RTLs comunicam-se diretamente pelas interfaces físicas `dma_cfg_*` e `AXI4-Lite`, permitindo detectar falhas reais de integração: *deadlocks* de handshake AXI4-Lite, desalinhamentos de ciclo no *polling* de `STATUS.DONE` / limpeza W1C, propagação de *stalls* de memória (`mem_ready_i = 0`) e coerência da escrita final da matriz $C$ antes da subida de `irq_o`.

> **Observação Arquitetural (Reuso de `dma_mem_agent` Ativo vs. Memória Fake):**
> Adotou-se a **Opção A**, reutilizando o `dma_mem_agent` (do `dma_env`) em modo `UVM_ACTIVE` equipado com um array comportamental de 64 KB ($16.384 \times 32\text{ bits}$). Essa abordagem é mais simples de manter do que criar uma memória *fake* dedicada fora do UVM, pois o próprio agente já carrega as matrizes $A$ e $B$, armazena a matriz $C$ escrita pelo DMA e permite injetar ciclos de espera (`stall_cycles`) em `mem_ready_i` para simular disputas futuras com o `core_rv32i` no árbitro.

---

## 2. Top-Level do Testbench (`coproc_dma_uvm_tb`)

O módulo `coproc_dma_uvm_tb` é o topo não sintetizável responsável por:
1. Definir e propagar os parâmetros de elaboração (`ARRAY_SIZE`, `ROUND_MODE`, `SHIFT_BITS`, `DATA_WIDTH = 32`, `ADDR_WIDTH = 32`) para o `systolic_coprocessor`, `dma_controller` e `uvm_config_db`.
2. Gerar `clk_i` e `rst_n_i`.
3. Instanciar e interconectar diretamente os dois DUTs (`u_coproc` e `u_dma`) através das interfaces `dma_cfg_if` e `dma_axi_if` (expostas apenas para monitoramento passivo).
4. Conectar as fronteiras externas do subsistema (`coproc_cfg_if`, `dma_mem_if` e `coproc_irq_if`) aos agentes UVM.
5. Registrar todas as interfaces e parâmetros no `uvm_config_db` e invocar `run_test()`.

```text
+--------------------------------------------------------------------------------------+
|                            coproc_dma_uvm_tb (module)                                |
|                  Parameters: ARRAY_SIZE, ROUND_MODE, SHIFT_BITS                      |
|                                                                                      |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                               |
|                                                                                      |
|                     +------------------------ Subsistema DUT ---------------------+  |
|  +--------------+   | +----------------------+  dma_cfg_if   +------------------+ |  |
|  |coproc_cfg_agt|<--->|                      | ------------> |                  | |  |
|  | (UVM_ACTIVE) |   | | systolic_coprocessor |  (Monitorado) |  dma_controller  | |  |
|  +--------------+   | |       (u_coproc)     |               |     (u_dma)      | |  |
|                     | |                      | <------------ |                  | |  |
|  +--------------+   | +----------+-----------+  dma_axi_if   +--------+---------+ |  |
|  | irq_monitor  |<---------------+  irq_o       (Monitorado)          |           |  |
|  | (Passivo)    |   +-------------------------------------------------|-----------+  |
|  +--------------+                                                     | dma_mem_if   |
|                              +-------------------+                    v              |
|                              |  dma_cfg_agt /    |           +------------------+    |
|                              |  dma_axi_agt      |           |   dma_mem_agt    |    |
|                              |  (UVM_PASSIVE)    |           |  (UVM_ACTIVE:    |    |
|                              +-------------------+           |   RAM 64KB +     |    |
|                                                              |   Stall Inject)  |    |
|  initial: uvm_config_db::set(interfaces + params) + run_test();  +--------------+    |
+--------------------------------------------------------------------------------------+
```

---

## 3. Arquitetura do Ambiente (`coproc_dma_env`)

```text
                       +----------------------------------------------------------+
                       |                coproc_dma_env (uvm_env)                  |
                       |                                                          |
   +---------------+   |   +---------------------+     +----------------------+   |
   |coproc_cfg_agt |---+-->| ap_coproc_cfg       |---->|                      |   |
   | (UVM_ACTIVE)  |   |   +---------------------+     | coproc_dma_scoreboard|   |
   +---------------+   |                               | (End-to-End Mem->Mem |   |
                       |   +---------------------+     |  Python DPI-C +      |   |
   +---------------+   |   | ap_mem              |---->|  Protocol & IRQ Chk) |   |
   |  dma_mem_agt  |---+-->+---------------------+     +----------^-----------+   |
   | (UVM_ACTIVE)  |   |             |                            |               |
   +---------------+   |             v                            |               |
                       |   +---------------------+                |               |
   +---------------+   |   | ap_dma_cfg / ap_axi |----------------+               |
   | dma_cfg_agt & |---+-->| (Depuração Interna  |                                |
   | dma_axi_agt   |   |   |  UVM_HIGH)          |     +----------------------+   |
   | (UVM_PASSIVE) |   |   +---------------------+---->| coproc_dma_coverage  |   |
   +---------------+   |                               |    (Covergroups)     |   |
                       |   +---------------------+---->+----------------------+   |
   +---------------+   |   | ap_irq              |                                |
   |  irq_monitor  |---+-->+---------------------+                                |
   +---------------+   |                                                          |
                       +----------------------------------------------------------+
```

### 3.1. Configuração de Modos Ativo/Passivo e Controle de Verbosidade

```systemverilog
// Fronteiras do subsistema: ATIVAS
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.coproc_cfg_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_mem_agt",    "is_active", UVM_ACTIVE);

// Interfaces internas entre RTLs: PASSIVAS (apenas monitores)
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_cfg_agt",    "is_active", UVM_PASSIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_axi_agt",    "is_active", UVM_PASSIVE);
```

> **Observação Arquitetural (Controle de Verbosidade para Depuração):**
> Para manter os logs legíveis durante regressões, os monitores passivos internos (`dma_cfg_mon` e `dma_axi_mon`) registram transações palavra a palavra em **`UVM_HIGH`**, enquanto o `coproc_dma_scoreboard` reporta o início/fim de cada operação matricial e o veredito *End-to-End* em **`UVM_MEDIUM`**. Em caso de divergência ou *timeout*, basta reexecutar o teste com `+UVM_VERBOSITY=UVM_HIGH` para inspecionar o *trace* completo entre o Coprocessador e o DMA sem alterar o código do testbench.

---

## 4. Modelagem das Transactions e Sequence Items

Este ambiente reutiliza integralmente os *sequence items* definidos nos sub-ambientes anteriores, sem criar protocolos novos:

* **`coproc_cfg_seq_item`** *(reutilizado de `coproc_env`)*: Acessos MMIO de configuração (`ADDR_A`, `ADDR_B`, `ADDR_C`, `CTRL`, `STATUS`, `DIM_M/N/K`).
* **`dma_mem_seq_item`** *(reutilizado de `dma_env`)*: Transações de leitura ($A$ e $B$) e escrita ($C$) do DMA na memória comportamental de 64 KB, incluindo `stall_cycles` configurável para simular contenção no árbitro.
* **`dma_cfg_seq_item`** *(reutilizado de `dma_env`, modo passivo)*: Captura as configurações que o `coproc_dma_ctrl` envia ao `dma_controller` (`MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `CTRL`, *polling* de `STATUS`).
* **`dma_axi_seq_item`** *(reutilizado de `dma_env`, modo passivo)*: Captura cada *beat* AXI4-Lite real trocado entre `dma_axi_master` e `coproc_axi_slave`.
* **`coproc_irq_seq_item`** *(reutilizado de `coproc_env`)*: Captura bordas `IRQ_ROSE` / `IRQ_FELL` e *timestamp* de `irq_o`.

### Virtual Sequence de Integração (`coproc_dma_vseq`)
Coordena cada operação matricial completa:
1. Sorteia endereços alinhados em 4 bytes dentro da faixa de 64 KB (`0x0000_0000` – `0x0000_FFFF`) para `ADDR_A`, `ADDR_B` e `ADDR_C` (suportando tanto regiões disjuntas quanto sobreposição *in-place* `ADDR_C == ADDR_A` ou `ADDR_C == ADDR_B`).
2. Gera as matrizes $A$ e $B$ (`int signed [31:0]`) e grava seus elementos diretamente no array comportamental do `dma_mem_agent`.
3. Dispara a sequência em `coproc_cfg_agt` configurando `ADDR_A`, `ADDR_B`, `ADDR_C` e `CTRL` (`START = 1`, `IRQ_EN = 0/1`).
4. Aguarda `IRQ_ROSE` (ou *polling* de `STATUS.DONE == 1`), limpa `STATUS.DONE` via W1C e libera a próxima operação.

---

## 5. Integração com o Golden Model (Python via DPI-C)

O `coproc_dma_scoreboard` reutiliza o mesmo Golden Model em Python (`coproc_ref_model.py` via `coproc_dpi_wrapper.c`), inicializado automaticamente na `build_phase` com os parâmetros propagados do `coproc_dma_uvm_tb`:
* **`dpi_coproc_init(ARRAY_SIZE, ROUND_MODE, SHIFT_BITS)`**

**Fluxo de Validação *End-to-End* (Memória $\rightarrow$ Memória):**
1. Ao monitorar `CTRL.START = 1` em `ap_coproc_cfg`, o scoreboard captura `ADDR_A`, `ADDR_B` e `ADDR_C`.
2. Pelo monitor `ap_mem` (lado da RAM), captura todas as palavras lidas pelo DMA na faixa de `ADDR_A` (alimentando `dpi_coproc_push_a`) e na faixa de `ADDR_B` (alimentando `dpi_coproc_push_b`).
3. Aciona `dpi_coproc_compute()` para obter a matriz esperada $C$.
4. Compara cada palavra efetivamente **escrita pelo DMA na RAM** na faixa de `ADDR_C` (via `ap_mem`) chamando `dpi_coproc_check_c(idx, wdata)`.
5. **Checagem de Integridade de Memória:** Verifica que o DMA **não** escreveu fora da janela $[\text{ADDR\_C},\ \text{ADDR\_C} + 4N^2 - 4]$, preservando o restante da RAM intacto.
6. **Checagem Estrita de `irq_o`:** Valida que `IRQ_ROSE` ocorre **estritamente após** a última escrita da palavra $N^2 - 1$ de $C$ em `ap_mem` (e jamais antes).
7. **Checagem Interna (Passiva):** Opcionalmente cruza os dados de `ap_mem` com `ap_axi` para isolar instantaneamente se um eventual erro ocorreu no `dma_controller` (corrupção de transporte) ou no `systolic_coprocessor` (erro de cálculo/skew/drenagem).

---

## 6. Plano de Cobertura Funcional (`coproc_dma_coverage`)

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_e2e_mem_layout`** | `cp_addr_layout` | Regiões disjuntas, regiões adjacentes (`ADDR_B = ADDR_A + 4N²`), *in-place* (`ADDR_C == ADDR_A` e `ADDR_C == ADDR_B`) | 100% |
| | `cp_ram_boundaries` | Matriz iniciando em `0x0000_0000` e terminando no topo `0x0000_FFFC` | 100% |
| **`cg_integ_stress`** | `cp_mem_stall_phase` | *Stalls* em `mem_ready_i = 0` durante carga de $A$, carga de $B$ e escrita de $C$ | 100% |
| | `cp_back_to_back` | Múltiplas operações consecutivas (com e sem `IRQ_EN`) sem reset global | 100% |
| | `cp_soft_rst_integ` | `CTRL.SOFT_RST = 1` no coprocessador durante transferência ativa do DMA | 100% |
| **`cg_integ_arith`** | `cp_signed_mix` | Combinações de sinais (`+/+`, `+/-`, `-/+`, `-/-`, `0`, `MAX_POS`, `MIN_NEG`) validadas ponta a ponta | 100% |
| | `cp_round_mode` | Execução com `ROUND_MODE = 0` e `ROUND_MODE = 1` (com `SHIFT_BITS > 0`) | 100% |
| **`cg_irq_e2e`** | `cp_irq_post_write` | Subida de `irq_o` confirmada após a última escrita de $C$ na RAM + limpeza W1C | 100% |

---

## 7. Lista de Testes Planejados

1. **`coproc_dma_sanity_test`:** Multiplicação simples ponta a ponta (`RAM -> DMA -> Coproc -> DMA -> RAM`) com `IRQ_EN = 1`, sem *stalls*.
2. **`coproc_dma_inplace_test`:** Testa sobreposição de memória (`ADDR_C == ADDR_A` e `ADDR_C == ADDR_B`), garantindo que $C$ sobrescreve $A$ ou $B$ corretamente sem corromper o cálculo.
3. **`coproc_dma_mem_stall_test`:** Injeta *stalls* aleatórios em `mem_ready_i = 0` durante leitura de $A$, leitura de $B$ e escrita de $C$, verificando ausência de *deadlock* no AXI4-Lite e na FSM do coprocessador.
4. **`coproc_dma_back_to_back_test`:** Executa 10 multiplicações consecutivas (alternando `IRQ_EN = 1` e `0` e endereços diferentes) sem reset global.
5. **`coproc_dma_soft_rst_test`:** Aciona `CTRL.SOFT_RST = 1` no meio de uma transferência DMA ativa e verifica a recuperação limpa na multiplicação seguinte.
6. **`coproc_dma_signed_and_round_test`:** Valida valores extremos `INT32` e diferenças entre `ROUND_MODE = 0` e `1` ponta a ponta.
7. **`coproc_dma_random_test`:** Regressão *constrained-random* executada nas 3 configurações de síntese (`ARRAY_SIZE = 2, 4, 8`) para fechamento de cobertura no Cadence IMC.