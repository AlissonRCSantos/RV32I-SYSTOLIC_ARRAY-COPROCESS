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

# Especificação de Verificação TLM+UVM — Subsistema Memory Front-End (`mfe_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `mfe_env` verifica de forma integrada e isolada do processador o subsistema **`memory_front_end`**, que encapsula o `memory_decoder`, o `bus_arbiter` e o `dma_controller`. O objetivo central é comprovar o correto roteamento de endereços do `core_rv32i`, a resolução determinística de conflitos de escrita concorrente na memória compartilhada com prioridade ao DMA, o tratamento seguro de acessos fora do mapa de memória e a integridade das transferências bidirecionais do DMA sob contenção de barramento.

> **Observação Arquitetural (Agente Reativo Dual-Port — Opção A):**
> Optou-se por modelar a memória compartilhada por meio de um **Agente Reativo Dual-Port (`ram_dp_agent`)** em modo `UVM_ACTIVE`, equipado com um único array comportamental interno de 64 KB ($16.384 \times 32\text{ bits}$) acessível simultaneamente pelas Portas A (Core) e B (DMA). Essa abordagem mantém o foco estrito na verificação do `memory_front_end` (sem acoplamento ao RTL da `dual_port_ram`), facilita a detecção imediata de violações de escrita simultânea no mesmo endereço pelo scoreboard e permite que o mesmo agente seja reutilizado em modo `UVM_PASSIVE` no `soc_top_env` para monitorar os acessos reais à RAM.

---

## 2. Top-Level do Testbench (`mfe_uvm_tb`)

O módulo `mfe_uvm_tb` é o topo não sintetizável responsável por:
1. Definir e propagar os parâmetros de elaboração (`DATA_WIDTH = 32`, `ADDR_WIDTH = 32`, `DMEM_WORDS = 16384`) para o DUT (`memory_front_end`) e para o `uvm_config_db`.
2. Gerar `clk_i` e `rst_n_i`.
3. Instanciar o DUT (`memory_front_end`) e todas as interfaces virtuais de fronteira: `core_dmem_if`, `coproc_cfg_if`, `dma_cfg_if`, `dma_axi_if`, `ram_porta_if` e `ram_portb_if`.
4. Registrar todas as interfaces no `uvm_config_db` e invocar `run_test()`.

```text
+---------------------------------------------------------------------------------------+
|                                 mfe_uvm_tb (module)                                   |
|                                                                                       |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                                |
|                                                                                       |
|  +-----------------+   core_dmem_if   +--------------------+   coproc_cfg_if          |
|  | core_dmem_agt   | ---------------> |                    | -------------->          |
|  | (Master ACT /   |                  |  memory_front_end  |   +------------------+   |
|  |  PASS no Top)   |                  |       (DUT)        |   | coproc_cfg_agt   |   |
|  +-----------------+                  |  - memory_decoder  |   | (Slave Responder)|   |
|                                       |  - bus_arbiter     |   +------------------+   |
|  +-----------------+   dma_cfg_if     |  - dma_controller  |                          |
|  | dma_cfg_agt     | ---------------> |                    |   dma_axi_if             |
|  | (Master ACT /   |                  |                    | -------------->          |
|  |  PASS no Top)   |                  +----+----------+----+   +------------------+   |
|  +-----------------+                       |          |        | dma_axi_agt      |   |
|                               ram_porta_if |          | ram_   | (Slave Responder)|   |
|                                  (Core)    v          v portb  +------------------+   |
|                                      +--------------------+                           |
|                                      |    ram_dp_agent    |                           |
|                                      | (Dual-Port Reativo |                           |
|                                      |  64 KB / PASS Top) |                           |
|                                      +--------------------+                           |
|                                                                                       |
|  initial: uvm_config_db::set(interfaces + params) + run_test();                       |
+---------------------------------------------------------------------------------------+
```

---

## 3. Arquitetura do Ambiente (`mfe_env`)

```text
                       +------------------------------------------------------------+
                       |                    mfe_env (uvm_env)                       |
                       |                                                            |
   +---------------+   |   +-----------------------+     +----------------------+   |
   | core_dmem_agt |---+-->| ap_core_dmem          |---->|                      |   |
   | (Master ACT)  |   |   +-----------------------+     |                      |   |
   +---------------+   |                                 |    mfe_scoreboard    |   |
   +---------------+   |   +-----------------------+     |   (Python DPI-C:     |   |
   |coproc_cfg_agt |---+-->| ap_coproc_cfg         |---->|    Decoder + Arbiter |   |
   | (Slave ACT)   |   |   +-----------------------+     |    + DMA + RAM Chk)  |   |
   +---------------+   |                                 +----------^-----------+   |
   +---------------+   |   +-----------------------+                |               |
   |  dma_cfg_agt  |---+-->| ap_dma_cfg / ap_axi   |----------------+               |
   |  dma_axi_agt  |   |   +-----------------------+                |               |
   | (M / S ACT)   |   |               |                            |               |
   +---------------+   |               v                            |               |
   +---------------+   |   +-----------------------+                |               |
   | ram_dp_agent  |---+-->| ap_ram_a / ap_ram_b   |----------------+               |
   | (Dual-Port    |   |   +-----------+-----------+                                |
   |  Slave ACT)   |   |               |               +------------------------+   |
   +---------------+   |               +-------------->|      mfe_coverage      |   |
                       |                               |      (Covergroups)     |   |
                       |                               +------------------------+   |
                       +------------------------------------------------------------+
```

### 3.1. Configuração de Modos Ativo/Passivo e Controle de Verbosidade

```systemverilog
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.core_dmem_agt",  "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.coproc_cfg_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_cfg_agt",    "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dma_axi_agt",    "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.ram_dp_agt",     "is_active", UVM_ACTIVE);
```

* **No `mfe_env` isolado:** todos os 5 agentes operam em `UVM_ACTIVE` (`core_dmem_agt` e `dma_cfg_agt` como mestres; `coproc_cfg_agt`, `dma_axi_agt` e `ram_dp_agt` como escravos reativos).
* **No `soc_top_env`:** os agentes são chaveados para `UVM_PASSIVE`, mantendo os monitores em `UVM_HIGH` para depuração detalhada de conflitos de barramento e roteamento sem poluir o log padrão (`UVM_MEDIUM`).

---

## 4. Modelagem das Transactions e Sequence Items

### 4.1. `core_dmem_seq_item` (Novo — Interface de Dados do Core `core_dmem_*`)
Representa um acesso *Load* ou *Store* emitido pelo estágio MEM do `core_rv32i` (reutilizado no `core_rv32i_env` e em modo passivo no `soc_top_env`).

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `we` | `logic` | `rand` | `1` = Escrita (`SW`/`SH`/`SB`), `0` = Leitura (`LW`/`LH`/`LB`). |
| `addr` | `logic [31:0]` | `rand` | Endereço global (RAM, MMIO Coprocessador ou fora do mapa). |
| `be` | `logic [3:0]` | `rand` | Máscara de *byte-enable* (`4'b1111`, `4'b0011`, `4'b1100`, `4'b0001`, etc.). |
| `wdata` | `logic [31:0]` | `rand` | Dado escrito pelo Core. |
| `rdata` | `logic [31:0]` | observado | Dado retornado pelo `memory_front_end`. |
| `stall_cycles` | `int unsigned` | observado | Quantidade de ciclos em que `core_dmem_ready_o == 0` durante esta transação. |
| `region` | `addr_region_e` | `rand` | Enum auxiliar para *constraints*: `REG_RAM`, `REG_COPROC_MMIO`, `REG_OUT_OF_MAP`. |

* **Constraints principais:**
  * `c_region_addr`:
    * `REG_RAM` $\rightarrow$ `addr inside {[32'h0000_0000 : 32'h0000_FFFF]};`
    * `REG_COPROC_MMIO` $\rightarrow$ `addr inside {[32'h1000_0000 : 32'h1000_00FF]};`
    * `REG_OUT_OF_MAP` $\rightarrow$ `!(addr inside {[32'h0000_0000 : 32'h0000_FFFF], [32'h1000_0000 : 32'h1000_00FF]});`
  * `c_valid_be`: `be inside {4'b1111, 4'b0011, 4'b1100, 4'b0001, 4'b0010, 4'b0100, 4'b1000};`

---

### 4.2. `ram_dp_seq_item` (Novo — Interfaces da Memória Dual-Port `ram_porta_*` e `ram_portb_*`)
Representa um acesso efetivo capturado na Porta A (Core) ou na Porta B (DMA) pelo `ram_dp_agent`.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `port_id` | `ram_port_e` | observado | `PORT_A_CORE` ou `PORT_B_DMA`. |
| `we` | `logic` | observado | `1` = Escrita efetiva na RAM, `0` = Leitura. |
| `addr` | `logic [15:0]` | observado | Endereço local dentro dos 64 KB (`addr[15:2]` identifica a palavra). |
| `be` | `logic [3:0]` | observado | Máscara de *byte-enable* aplicada na RAM. |
| `wdata` | `logic [31:0]` | observado | Palavra escrita na RAM. |
| `rdata` | `logic [31:0]` | observado | Palavra lida do array comportamental interno. |
| `cycle_id` | `longint unsigned` | observado | Ciclo de clock exato do acesso (usado pelo scoreboard para detectar colisões). |

---

### 4.3. Sequence Items Reutilizados
* **`coproc_cfg_seq_item`** *(de `coproc_env`, aqui em modo Slave Responder)*: Responde às leituras/escritas roteadas pelo `memory_decoder` na faixa `0x1000_0000`–`0x1000_00FF`, mantendo um banco comportamental de registradores MMIO para checagem de integridade.
* **`dma_cfg_seq_item`** *(de `dma_env`, em modo Master)*: Programa e dispara o `dma_controller` interno ao `memory_front_end`.
* **`dma_axi_seq_item`** *(de `dma_env`, em modo Slave Responder)*: Fornece ou consome dados AXI4-Lite durante transferências do DMA, com injeção configurável de *backpressure*.

---

### 4.4. Virtual Sequence de Conflito no Árbitro (`mfe_arbiter_conflict_vseq`)

> **Observação Arquitetural (Estímulo Sincronizado para Colisão de Escrita):**
> Como o `bus_arbiter` só entra em ação quando há **escrita concorrente do Core e do DMA no mesmo endereço de palavra (`addr[15:2]`) no mesmo ciclo de clock**, sequências puramente aleatórias têm baixa probabilidade de acertar essa janela exata. A `mfe_arbiter_conflict_vseq` resolve isso coordenando os dois mestres em paralelo (`fork...join`):

1. Configura o `dma_controller` via `dma_cfg_agt` para uma transferência `DIR = 1` (`AXI -> RAM`) a partir de `MEM_ADDR = base_addr` com `XFER_LEN = N` (sem *backpressure* AXI ou com atraso determinístico conhecido).
2. Dispara `CTRL.START = 1` e monitora o avanço do endereço de escrita do DMA.
3. No ciclo exato em que o DMA apresenta `we = 1` em `addr_k = base_addr + 4*k`, injeta pelo `core_dmem_agt` uma escrita (`SW`, `SH` ou `SB`) no mesmo endereço de palavra `addr_k[15:2]` (inclusive testando offsets de byte diferentes dentro da mesma palavra).
4. Repete o padrão para escritas em **endereços diferentes**, **leitura do Core + escrita do DMA no mesmo endereço**, e **escrita do Core + leitura do DMA no mesmo endereço**, validando que apenas o cenário `Write-Write @ mesmo addr[15:2]` aciona *stall* no Core.

---

## 5. Integração com o Golden Model (Python via DPI-C)

O módulo Python (`mfe_ref_model.py`) encapsulado em C (`mfe_dpi_wrapper.c`) é importado pelo `mfe_scoreboard` via `import "DPI-C"`:

* **`dpi_mfe_reset()`**: Zera o modelo de RAM de 64 KB (com suporte a *byte-enable*), o banco espelho de registradores MMIO do coprocessador e o estado interno do DMA.
* **`dpi_mfe_decode_addr(int addr)`**: Retorna a região esperada (`0 = RAM`, `1 = COPROC_MMIO`, `2 = OUT_OF_MAP`) para validar o `memory_decoder`.
* **`dpi_mfe_check_arbiter(int core_req, int core_we, int core_addr, int dma_req, int dma_we, int dma_addr, int core_ready_obs, int dma_ready_obs)`**: Modela ciclo a ciclo a regra do `bus_arbiter`, verificando se `core_ready_obs == 0` ocorreu **se e somente se** ambos tentaram escrever no mesmo `addr[15:2]` simultaneamente (enquanto `dma_ready_obs` permanece `1`).
* **`dpi_mfe_mem_write(int port, int addr, int be, int wdata)` / `dpi_mfe_mem_read(int port, int addr, int rdata_obs)`**: Atualiza o modelo de memória respeitando a precedência DMA $\rightarrow$ Core e valida cada dado lido por ambas as portas.
* **`dpi_mfe_check_coproc_mmio(int we, int addr, int be, int wdata, int rdata_obs)`**: Valida o roteamento de dados e offsets (`addr[7:0]`) para o escravo `coproc_cfg_agt`.

---

## 6. Regras de Checagem do Scoreboard (`mfe_scoreboard`)

1. **Roteamento do `memory_decoder`:**
   * Acessos em `0x0000_0000`–`0x0000_FFFF` devem aparecer exclusivamente em `ap_ram_a` e jamais gerar `req` em `ap_coproc_cfg`.
   * Acessos em `0x1000_0000`–`0x1000_00FF` devem aparecer exclusivamente em `ap_coproc_cfg` e jamais gerar `req` em `ap_ram_a`.
   * Acessos **fora do mapa** (ex.: `0x0001_0000`, `0x1000_0100`, `0xFFFF_FFFC`) devem retornar `core_dmem_ready_o = 1` sem travar, `core_dmem_rdata_o = 32'h0000_0000` em leituras, e **zero** escritas espúrias em `ap_ram_a` ou `ap_coproc_cfg`.
2. **Prioridade e Ausência de Perda de Dados no `bus_arbiter`:**
   * Em qualquer ciclo, é **proibido** que `ap_ram_a` e `ap_ram_b` registrem `we == 1` no mesmo `addr[15:2]` simultaneamente (violação gera `UVM_ERROR` imediato).
   * Quando houver conflito `Write-Write @ mesmo addr[15:2]`, o DMA deve gravar no ciclo $T$, o Core deve observar `stall_cycles >= 1`, e no ciclo $T + 1$ (após o DMA liberar o endereço) a escrita do Core deve ser efetivada na Porta A sem perda de transação, sobrescrevendo apenas os bytes indicados por `be`.
3. **Paralelismo Real da Dual-Port:**
   * Acessos simultâneos do Core e do DMA em **endereços distintos** (ou qualquer combinação que não seja escrita simultânea no mesmo endereço) devem concluir **sem *stall*** (`stall_cycles == 0`).

---

## 7. Plano de Cobertura Funcional (`mfe_coverage`)

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_decoder`** | `cp_region` | `RAM_LOW (0x0000)`, `RAM_MID`, `RAM_HIGH (0xFFFC)`, `COPROC_MMIO (0x1000_0000..00FC)`, `OUT_OF_MAP` (`0x0001_0000`, `0x0FFF_FFFC`, `0x1000_0100`, `0xFFFF_FFFC`) | 100% |
| | `cp_core_we_be` | Leitura (`we=0`) e Escrita (`we=1`) com `SW (4'b1111)`, `SH (4'b0011, 4'b1100)`, `SB (4'b0001..1000)` | 100% |
| | `cx_region_we` | Cross entre `cp_region` e `we` (`0/1`) | 100% |
| **`cg_arbiter`** | `cp_concurrency` | `NO_CONFLICT_DIFF_ADDR`, `READ_READ_SAME_ADDR`, `CORE_RD_DMA_WR_SAME_ADDR`, `CORE_WR_DMA_RD_SAME_ADDR`, `WRITE_WRITE_SAME_ADDR` (conflito real) | 100% |
| | `cp_core_stall` | `stall_cycles == 0` (paralelo) e `stall_cycles >= 1` (conflito resolvido) | 100% |
| | `cp_conflict_be` | Conflito `Write-Write` com Core usando `SW`, `SH` e `SB` | 100% |
| **`cg_mfe_dma`** | `cp_dma_dir_conc` | Transferência DMA `DIR = 0` e `DIR = 1` concorrendo com acessos do Core à RAM e ao MMIO do Coprocessador | 100% |

---

## 8. Lista de Testes Planejados

1. **`mfe_decoder_sanity_test`:** Varredura dirigida de leituras e escritas do Core nas fronteiras da RAM (`0x0000_0000`, `0x0000_FFFC`) e em todos os offsets MMIO do coprocessador (`0x1000_0000` a `0x1000_001C`).
2. **`mfe_out_of_map_test`:** Dispara leituras e escritas em endereços inválidos (`0x0001_0000`, `0x0FFF_FFFC`, `0x1000_0100`, `0x2000_0000`, `0xFFFF_FFFC`), validando resposta imediata (`ready = 1`), `rdata = 0` e ausência de efeitos colaterais na RAM e no MMIO.
3. **`mfe_arbiter_conflict_test`:** Executa a `mfe_arbiter_conflict_vseq` forçando colisões `Write-Write` no mesmo `addr[15:2]` com `SW`, `SH` e `SB`, validando prioridade ao DMA, *stall* exato do Core e conclusão sem perda de dados no ciclo seguinte.
4. **`mfe_dual_port_parallel_test`:** Executa transferências DMA contínuas em paralelo com acessos do Core a endereços distintos da RAM e ao MMIO do coprocessador, verificando `stall_cycles == 0`.
5. **`mfe_byte_enable_test`:** Valida escritas parciais (`SB`/`SH`) do Core combinadas com leituras/escritas de palavra inteira (`SW`) do DMA na mesma palavra de 32 bits.
6. **`mfe_random_stress_test`:** Sequência *constrained-random* com tráfego intenso simultâneo no `core_dmem_agt` e no `dma_cfg_agt` (incluindo *backpressure* AXI4-Lite e endereços concentrados numa janela pequena da RAM para induzir conflitos naturais) visando 100% de cobertura no Cadence IMC.