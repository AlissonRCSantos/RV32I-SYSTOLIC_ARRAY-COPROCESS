# Especificação de Verificação TLM+UVM — Coprocessador de Matriz Sistólica (`coproc_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `coproc_env` verifica de forma isolada o módulo `systolic_coprocessor` em todas as configurações parametrizáveis de síntese (`ARRAY_SIZE` $\in \{2, 4, 8\}$, `ROUND_MODE` $\in \{0, 1\}$ e `SHIFT_BITS` $\ge 0$). A verificação cobre o ciclo completo de operação autônoma do acelerador: configuração MMIO pela CPU, orquestração do DMA nas três fases ($A \rightarrow \text{Coproc}$, $B \rightarrow \text{Coproc}$, $\text{Coproc} \rightarrow C$), alinhamento temporal (*skewing*), aritmética com sinal (`INT32`), drenagem para o buffer de saída, tratamento de erros/reset por software e temporização exata da interrupção `irq_o`.

> **Observação Arquitetural (Transações Separadas + *Sequence Layering*):**
> Optou-se por modelar **transações separadas por interface** (`coproc_cfg_seq_item`, `dma_cfg_seq_item` e `dma_axi_seq_item`) nos agentes e monitores, em vez de uma única transação monolítica por multiplicação matricial. Essa escolha garante **100% de reuso** dos agentes e monitores (em modo `UVM_PASSIVE`) nos ambientes integrados (`coproc_dma_env` e `soc_top_env`) e permite injetar falhas de protocolo granulares (como *backpressure* AXI4-Lite, `SLVERR` ou `SOFT_RST` no meio da carga de $B$). A abstração de alto nível ("multiplicar matriz $A \times B$") é provida por uma *Virtual Sequence* no nível de teste, que gera as matrizes e coordena os agentes.

---

## 2. Top-Level do Testbench (`coproc_uvm_tb`)

O módulo `coproc_uvm_tb` é o topo não sintetizável responsável por:
1. Definir e propagar os parâmetros de elaboração (`ARRAY_SIZE`, `ROUND_MODE`, `SHIFT_BITS`) para o DUT (`systolic_coprocessor`) e registrá-los no `uvm_config_db` para consumo automático pelo `coproc_scoreboard` e pelo Golden Model em Python.
2. Gerar `clk_i` e `rst_n_i`.
3. Instanciar as interfaces virtuais (`coproc_cfg_if`, `dma_cfg_if`, `dma_axi_if` e `coproc_irq_if`) e conectá-las às portas do DUT.
4. Registrar todas as interfaces virtuais no `uvm_config_db` e invocar `run_test()`.

```text
+---------------------------------------------------------------------------------+
|                              coproc_uvm_tb (module)                             |
|               Parameters: ARRAY_SIZE, ROUND_MODE, SHIFT_BITS                    |
|                                                                                 |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                          |
|                                                                                 |
|  +-----------------+  coproc_cfg_if  +----------------------+  coproc_irq_if    |
|  | coproc_cfg_agt  | <-------------> |                      | --------------->  |
|  | (ACT / PASS)    |                 | systolic_coprocessor |  (irq_o monitor)  |
|  +-----------------+                 |        (DUT)         |                   |
|                                      +----+------------+----+                   |
|                                dma_cfg_if |            ^ dma_axi_if             |
|                                           v            |                        |
|                                  +-----------------------------+                |
|                                  |       dma_emu_agent         |                |
|                                  | (Agente Reativo: DMA Slave  |                |
|                                  |  + AXI4-Lite Master + RAM)  |                |
|                                  +-----------------------------+                |
|                                                                                 |
|  initial: uvm_config_db::set(interfaces + params) + run_test();                 |
+---------------------------------------------------------------------------------+
```

---

## 3. Arquitetura do Ambiente (`coproc_env`)

```text
                       +--------------------------------------------------------+
                       |                 coproc_env (uvm_env)                   |
                       |                                                        |
   +---------------+   |   +---------------------+     +--------------------+   |
   |coproc_cfg_agt |---+-->| ap_coproc_cfg       |---->|                    |   |
   |(ACT / PASS)   |   |   +---------------------+     |  coproc_scoreboard |   |
   +---------------+   |                               |  (Python DPI-C     |   |
                       |   +---------------------+     |   Golden Model +   |   |
   +---------------+   |   | ap_dma_cfg / ap_axi |---->|   IRQ Timing Chk)  |   |
   | dma_emu_agent |---+-->+---------------------+     +---------^----------+   |
   |(Reativo ACT / |   |             |                           |              |
   | Monitor PASS) |   |             v                           |              |
   +---------------+   |   +---------------------+               |              |
                       |   |  coproc_cov_collect |               |              |
   +---------------+   |   |   (Covergroups)     |               |              |
   |  irq_monitor  |---+-->+---------------------+---------------+              |
   +---------------+   |               (ap_irq)                                 |
                       +--------------------------------------------------------+
```

### 3.1. Agente Reativo de Emulação do DMA (`dma_emu_agent`)

No sistema real, o `systolic_coprocessor` atua como mestre na interface `dma_cfg_*` (configura `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, dispara `CTRL.START = 1` e realiza *polling* em `STATUS.DONE`) e como escravo na interface `s_axi_*`. Para verificar o coprocessador isoladamente sem instanciar o `dma_controller` real, o **`dma_emu_agent`** encapsula:
* **`dma_cfg_responder` (Slave):** Responde às escritas/leituras do coprocessador em `dma_cfg_*`, mantém um modelo interno dos registradores do DMA e, ao detectar `CTRL.START == 1`, dispara o sequenciador reativo interno.
* **`dma_axi_master_drv` (Master):** Executa as `XFER_LEN` transações AXI4-Lite correspondentes contra o DUT:
  * Se `DIR == 0`: lê palavras da memória comportamental interna do agente (a partir de `MEM_ADDR`) e envia via `AW/W/B` para `AXI_ADDR` (`0x2000_0000` para $A$ ou `0x2000_0004` para $B$).
  * Se `DIR == 1`: lê palavras via `AR/R` de `AXI_ADDR` (`0x2000_0008` para $C$) e grava na memória comportamental interna a partir de `MEM_ADDR`.
* **Sincronização de Término:** Somente após concluir todas as `XFER_LEN` transações AXI4-Lite (e um atraso configurável simulando a escrita final na RAM), o `dma_emu_agent` seta `STATUS.DONE = 1` na interface `dma_cfg_*`.
* **Monitores Independentes (`dma_cfg_mon` e `dma_axi_mon`):** Sempre instanciados (tanto em `UVM_ACTIVE` quanto em `UVM_PASSIVE`), publicando transações nos `uvm_analysis_port` (`ap_dma_cfg` e `ap_axi`).

> **Observação Arquitetural (Agente Reativo vs. Coordenação via Virtual Sequence):**
> Encapsular a emulação do DMA em um único **Agente Reativo (`dma_emu_agent`)** simplifica drasticamente os testes unitários do coprocessador: o teste apenas preenche as matrizes $A$ e $B$ na memória comportamental do agente e escreve `CTRL.START = 1` via `coproc_cfg_agt`, deixando o agente reagir automaticamente às 3 fases comandadas pela FSM do DUT. Além disso, ao migrar para o ambiente integrado **`coprocessador + DMA`** ou **`soc_top`**, basta configurar `dma_emu_agent` como `UVM_PASSIVE` (desligando o responder e o driver AXI, mas mantendo os monitores ativos para depuração com controle de verbosidade `UVM_LOW`/`UVM_MEDIUM`/`UVM_HIGH`).

### 3.2. Configuração de Modo Ativo/Passivo
```systemverilog
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.coproc_cfg_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_emu_agt",    "is_active", UVM_ACTIVE);
```

---

## 4. Modelagem das Transactions e Sequence Items

### 4.1. `coproc_cfg_seq_item` (Interface MMIO `coproc_cfg_*`)
Representa um acesso de configuração ou leitura de status nos registradores MMIO do coprocessador (`0x1000_0000` – `0x1000_001C`).

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `we` | `logic` | `rand` | `1` = Escrita, `0` = Leitura. |
| `addr` | `logic [7:0]` | `rand` | Offset MMIO (`0x00` a `0x1C`). |
| `be` | `logic [3:0]` | `rand` | Máscara de *byte-enable* (default `4'b1111`). |
| `wdata` | `logic [31:0]` | `rand` | Dado escrito (ex.: `ADDR_A`, `ADDR_B`, `ADDR_C`, `CTRL`). |
| `rdata` | `logic [31:0]` | observado | Dado lido (`STATUS`, `DIM_M`, `DIM_N`, `DIM_K`). |
| `ready` | `logic` | observado | Confirmação `coproc_cfg_ready_o`. |

* **Constraints principais:**
  * `c_addr_valid`: `addr inside {8'h00, 8'h04, 8'h08, 8'h0C, 8'h10, 8'h14, 8'h18, 8'h1C};`
  * `c_word_align`: `addr[1:0] == 2'b00;`

---

### 4.2. `dma_cfg_seq_item` e `dma_axi_seq_item` (Reutilizados do `dma_env`)
Reutiliza diretamente as definições de `dma_cfg_seq_item` (`we`, `addr`, `be`, `wdata`, `rdata`, `ready`) e `dma_axi_seq_item` (`is_write`, `addr`, `wdata`, `wstrb`, `rdata`, `resp`, `aw/w/b/ar/r_delay`) especificadas no `especificacao_verificacao_dma.md`, com a diferença de que, no `coproc_env`, o agente reativo gera os atrasos de mestre AXI (`awvalid`/`wvalid`/`arvalid` *idle cycles* entre palavras) e pode injetar `dma_err` no registrador `STATUS` do DMA emulado para testar o caminho de erro do coprocessador.

---

### 4.3. `coproc_irq_seq_item` (Interface `coproc_irq_if`)
Representa eventos de transição e estado do sinal `irq_o` capturados pelo `irq_monitor`.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `irq_level` | `logic` | observado | Nível atual de `irq_o` (`0` ou `1`). |
| `event_type` | `irq_ev_e` | observado | `IRQ_ROSE` (borda de subida) ou `IRQ_FELL` (borda de descida). |
| `timestamp` | `time` | observado | Tempo de simulação da transição, usado pelo scoreboard para checar ordem causal. |

---

### 4.4. `coproc_matrix_vseq` (Virtual Sequence de Alto Nível)
Orquestra um teste completo de multiplicação matricial:
1. Gera (com *constraints* de cenários aritméticos) as matrizes `A[ARRAY_SIZE][ARRAY_SIZE]` e `B[ARRAY_SIZE][ARRAY_SIZE]` em `int signed` (32 bits).
2. Carrega `A` e `B` na memória comportamental do `dma_emu_agent` nos endereços sorteados `addr_a` e `addr_b`.
3. Envia a sequência de escritas em `coproc_cfg_agt` (`ADDR_A`, `ADDR_B`, `ADDR_C`, `CTRL` com `START = 1` e `IRQ_EN` configurável).
4. Aguarda o evento `IRQ_ROSE` (quando `IRQ_EN == 1`) ou `STATUS.DONE == 1` via *polling* (quando `IRQ_EN == 0`).
5. Limpa `STATUS.DONE` escrevendo `1` no bit `[1]` (W1C) e verifica a descida de `irq_o`.

---

## 5. Integração com o Golden Model (Python via DPI-C)

O módulo Python (`coproc_ref_model.py`) encapsulado em C (`coproc_dpi_wrapper.c`) é importado pelo `coproc_scoreboard` via `import "DPI-C"`.

> **Observação Arquitetural (Propagação Automática de Parâmetros de Síntese):**
> Para evitar qualquer desalinhamento entre o RTL sintetizado/simulado e o Golden Model em Python, os parâmetros `ARRAY_SIZE`, `ROUND_MODE` e `SHIFT_BITS` definidos no `coproc_uvm_tb` são lidos via `uvm_config_db` na `build_phase` do `coproc_scoreboard` e passados automaticamente ao Python através da função `dpi_coproc_init`. Assim, rodar regressões com `-defparam ARRAY_SIZE=2/4/8` ou `ROUND_MODE=0/1` ajusta o modelo de referência sem nenhuma alteração manual no código Python ou SystemVerilog.

**Funções DPI-C definidas:**
* **`dpi_coproc_init(int array_size, int round_mode, int shift_bits)`**: Configura o modelo Python com a dimensão exata da malha, o modo de redução (`0` = truncamento, `1` = arredondamento *Round-Half-Up*) e o deslocamento `SHIFT_BITS`.
* **`dpi_coproc_push_a(int idx, int val)` / `dpi_coproc_push_b(int idx, int val)`**: Alimenta o modelo com cada palavra de 32 bits (`signed`) monitorada no barramento AXI4-Lite (`0x2000_0000` e `0x2000_0004`).
* **`dpi_coproc_compute()`**: Executa $C = A \times B$ em precisão estendida (`int64` / inteiro arbitrário do Python), aplica `SHIFT_BITS` e a regra exata de `ROUND_MODE`, e converte o resultado esperado para `INT32` (complemento de 2).
* **`dpi_coproc_check_c(int idx, int obs_val)`**: Compara cada palavra de $C$ lida pelo DMA em `0x2000_0008` com o valor esperado, retornando erro detalhado (`row`, `col`, `expected`, `observed`) em caso de divergência.

---

## 6. Validação da Interrupção (`irq_o`) e Regras do Scoreboard

O `coproc_scoreboard` mantém uma máquina de rastreamento de fase baseada nos eventos reais observados nos monitores (`ap_coproc_cfg`, `ap_dma_cfg`, `ap_axi`, `ap_irq`):

1. **Ordem Estrita das Fases DMA:** Verifica que o coprocessador programa o DMA na ordem exata: `DMA_A` (`DIR=0`, `AXI_ADDR=0x2000_0000`, `LEN=N²`) $\rightarrow$ `DMA_B` (`DIR=0`, `AXI_ADDR=0x2000_0004`, `LEN=N²`) $\rightarrow$ `DMA_C` (`DIR=1`, `AXI_ADDR=0x2000_0008`, `LEN=N²`).
2. **Checagem Estrita de Temporização da Interrupção (`irq_o`):**
   * **Proibição de Disparo Prematuro:** Se `IRQ_ROSE` ocorrer antes de o `dma_cfg_mon` observar o fim da transferência `DMA_C` (`STATUS.DONE == 1` do DMA), o scoreboard reporta `UVM_ERROR` imediato (capturando bugs em que o RTL dispara `irq_o` ao fim de `ST_COMPUTE` ou `ST_DRAIN_C` em vez de esperar o carregamento de $C$ na memória).
   * **Disparo Obrigatório (com `IRQ_EN = 1`):** Após a conclusão de `DMA_C`, `irq_o` deve subir em até `N` ciclos (janela definida pela FSM de `ST_WAIT_DMA_C` $\rightarrow$ `ST_DONE`) e permanecer em `1`.
   * **Mascaramento (com `IRQ_EN = 0`):** `STATUS.DONE` deve subir, mas `irq_o` deve permanecer estritamente em `0`.
   * **Limpeza W1C:** Ao monitorar escrita de `1` em `STATUS[1]` (`0x04`), `irq_o` deve cair para `0` no ciclo seguinte.

> **Observação Arquitetural (Garantia de Coerência para a ISR do Core):**
> Validar no nível unitário que `irq_o` só sobe após a finalização da escrita de $C$ na memória elimina de raiz condições de corrida (*race conditions*) na integração com o `core_rv32i`, garantindo que a rotina de interrupção (ISR) sempre encontre a matriz $C$ completa na Dual-Port RAM.

---

## 7. Plano de Cobertura Funcional (`coproc_coverage`)

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_coproc_cfg`** | `cp_irq_en` | `IRQ_DISABLED (0)`, `IRQ_ENABLED (1)` | 100% |
| | `cp_soft_rst` | `SOFT_RST` em `ST_IDLE`, durante carga (`DMA_A`/`DMA_B`), durante `ST_COMPUTE` e durante `DMA_C` | 100% |
| | `cp_start_while_busy` | Escrita `CTRL.START = 1` com `STATUS.BUSY == 1` (deve setar `STATUS.ERR`) | 100% |
| **`cg_arith_signed`** | `cp_a_sign` / `cp_b_sign` | Positivo (`> 0`), Negativo (`< 0`), Zero (`0`) | 100% |
| | `cp_corner_vals` | `MAX_POS (0x7FFF_FFFF)`, `MIN_NEG (0x8000_0000)`, `+1`, `-1`, `0` | 100% |
| | `cp_round_diff` | Casos onde `ROUND_MODE=1` difere de `ROUND_MODE=0` (bit de guarda = `1` com `SHIFT_BITS > 0`) | 100% |
| | `cx_sign_pairs` | Cross completo de sinais (`+/+`, `+/-`, `-/+`, `-/-`, envolvendo `0`) | 100% |
| **`cg_axi_protocol`** | `cp_axi_addr` | `IN_A (0x2000_0000)`, `IN_B (0x2000_0004)`, `OUT_C (0x2000_0008)`, `INVALID` (`SLVERR`) | 100% |
| | `cp_axi_bp` | Intervalos aleatórios entre palavras (`0`, `1`, `2..5` ciclos) vindos do mestre AXI emulado | 100% |
| **`cg_irq_flow`** | `cp_irq_lifecycle` | Subida pós-`DMA_C` $\rightarrow$ manutenção em nível alto $\rightarrow$ limpeza via W1C em `STATUS.DONE` | 100% |
| | `cp_back_to_back` | Duas multiplicações consecutivas sem reset global (validando limpeza dos acumuladores `acc_r`) | 100% |

---

## 8. Lista de Testes Planejados

1. **`coproc_sanity_test`:** Multiplicação simples com matriz identidade e valores pequenos positivos (`IRQ_EN = 1`), validando o fluxo completo e `DIM_M/N/K == ARRAY_SIZE`.
2. **`coproc_signed_corners_test`:** Matrizes com números negativos, sinais alternados, matriz nula, `+1`/`-1`, `MAX_POS` e `MIN_NEG` (complemento de 2).
3. **`coproc_round_vs_trunc_test`:** Executado em regressão com `SHIFT_BITS > 0` para `ROUND_MODE = 0` e `ROUND_MODE = 1`, forçando valores com bit de guarda igual a `1` para comprovar a síntese e o comportamento distinto de cada modo.
4. **`coproc_irq_timing_test`:** Testa explicitamente `IRQ_EN = 1` (verificando que `irq_o` só sobe após `DMA_C` e cai no W1C) e `IRQ_EN = 0` (verificando `STATUS.DONE` por *polling* sem disparo de `irq_o`).
5. **`coproc_back_to_back_test`:** Dispara múltiplas multiplicações seguidas sem *hard reset*, garantindo que `array_clr_w` e `buf_clear_o` zerem acumuladores e ponteiros entre operações.
6. **`coproc_axi_stress_test`:** Injeta *stalls* aleatórios no `dma_emu_agent` (tanto em `dma_cfg_ready` quanto entre *beats* AXI4-Lite) e acessos a endereços AXI inválidos (`SLVERR`).
7. **`coproc_error_and_rst_test`:** Testa `START` durante `BUSY`, erro reportado pelo DMA emulado (`dma_err`), e `CTRL.SOFT_RST = 1` no meio de cada fase, seguido de uma multiplicação válida de recuperação.
8. **`coproc_random_test`:** Sequência *constrained-random* executada nas três configurações de síntese (`ARRAY_SIZE = 2, 4, 8`) para fechamento de cobertura no Cadence IMC.