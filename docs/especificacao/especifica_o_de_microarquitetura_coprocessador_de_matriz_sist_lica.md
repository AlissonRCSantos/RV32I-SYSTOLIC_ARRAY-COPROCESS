# Especificação de Microarquitetura — Coprocessador de Matriz Sistólica (`systolic_coprocessor`)

## 1. Visão Geral e Funcionalidade

O módulo `systolic_coprocessor` é um acelerador de hardware parametrizável para multiplicação matricial algébrica $C = A \times B$ de matrizes quadradas de dimensão `ARRAY_SIZE × ARRAY_SIZE` (com `ARRAY_SIZE` definido em tempo de síntese, máximo `8`, ex.: $2\times2$, $4\times4$ e $8\times8$).

A arquitetura implementa uma malha sistólica de elementos de processamento (PEs) na topologia **Output-Stationary** operando sobre inteiros com sinal de 32 bits (`INT32`). O coprocessador centraliza os registradores de controle da operação matricial (`CTRL`, `STATUS`, `ADDR_A`, `ADDR_B`, `ADDR_C`), orquestra autonomamente o `dma_controller` genérico para buscar $A$ e $B$ na memória, executa o cálculo com alinhamento temporal (*skewing*) automático, drena os resultados acumulados para um buffer de saída, comanda o DMA para gravar $C$ na Dual-Port RAM e, somente ao término dessa gravação, aciona a interrupção `irq_o` para o `core_rv32i`.

---

## 2. Requisitos Funcionais

* **RF01 — Parametrização da Malha em Síntese:** Controlar a dimensão física da malha pelo parâmetro `ARRAY_SIZE` (suportando $2\times2$, $4\times4$ e $8\times8$).
* **RF02 — Topologia Output-Stationary:** Cada PE acumula localmente um elemento fixo $C_{i,j}$ enquanto os operandos de $A$ propagam-se da esquerda para a direita e os operandos de $B$ propagam-se de cima para baixo a cada ciclo de clock.
* **RF03 — Alinhamento Temporal Automático (*Skewing*):** Implementar buffers de entrada que recebem os dados contíguos (*row-major*) do DMA e aplicam automaticamente o atraso escalonado de $i$ ciclos na linha $i$ de $A$ e $j$ ciclos na coluna $j$ de $B$.
* **RF04 — Aritmética com Sinal e Flag de Síntese (Truncamento / Arredondamento):** Executar multiplicação e acumulação em complemento de 2 (`INT32` com acumulador interno estendido), selecionando em tempo de síntese via parâmetro (`ROUND_MODE`) o hardware de **truncamento** ou **arredondamento** na redução para 32 bits (utilizando blocos `generate` para sintetizar apenas a opção escolhida).
* **RF05 — Drenagem para Buffer de Saída:** Ao término da acumulação, deslocar os resultados $C_{i,j}$ da malha sistólica para um buffer de saída interno (`coproc_output_buf`), permitindo leitura linear contígua pelo DMA.
* **RF06 — Orquestração Autônoma do DMA:** Programar e disparar o `dma_controller` genérico (via interface `dma_cfg_*`) nas três fases (`RAM -> A`, `RAM -> B`, `C -> RAM`) sem intervenção da CPU.
* **RF07 — Interface AXI4-Lite Slave:** Receber as palavras de $A$ e $B$ e fornecer as palavras de $C$ ao `dma_controller` exclusivamente via protocolo AXI4-Lite.
* **RF08 — Interrupção Pós-Gravação de $C$:** Ativar `STATUS.DONE` e `irq_o` (se `CTRL.IRQ_EN == 1`) exclusivamente após o DMA concluir a escrita de todos os `ARRAY_SIZE²` elementos da matriz $C$ na Dual-Port RAM.

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos Interno

```text
  [memory_decoder]                                         [dma_controller (em memory_front_end)]
   (coproc_cfg_*)                                            (dma_cfg_*)            (s_axi_*)
         |                                                        ^                     |
         v                                                        |                     v
  +---------------+   start_w / cfg_*_r   +---------------+   dma_cmd_w    +-------------------+
  |  coproc_regs  | --------------------> |  coproc_fsm   | -------------> |  coproc_dma_ctrl  |
  | (CTRL, STATUS,| <-------------------- | (Orquestrador | <------------- | (Mestre Config    |
  |  ADDR_A/B/C,  |  busy_w/done_w/err_w  |   Principal)  |   dma_done_w   |   do DMA)         |
  |  DIM_M/N/K)   |                       +---+-------+---+                +-------------------+
  +-------+-------+                           |       |
          | irq_o                 array_en_w  |       | drain_en_w
          v                       array_clr_w |       |
    [core_rv32i]                              v       |
                                              |       |             +------------------+
     +----------------------------------------+       |             | coproc_axi_slave |
     |                                                |             | (AXI4-Lite Slave)|
     v                                                |             +----+--------+----+
  +-----------------------+    a_skew_w / b_skew_w    |   wr_a_w / wr_b_w|        ^ rd_c_w
  | coproc_input_skew_buf | <-------------------------+------------------+        |
  | (Buffers A/B + Skew)  |                           |                           |
  +-----------+-----------+                           v                           |
              |                              +-----------------+           +------+------------+
              +----------------------------> | systolic_array  | c_drain_w | coproc_output_buf |
                                             | (NxN pe_mac)    | --------> | (Buffer Saída C)  |
                                             +-----------------+           +-------------------+
```

### 3.2. Fluxo de Operação e Máquina de Estados (`coproc_fsm`)

1. **`ST_IDLE`:** Aguarda `CTRL.START == 1`. Ao receber disparo, ativa `busy_r = 1`, limpa os acumuladores da malha (`array_clr_w = 1`) e os ponteiros dos buffers de entrada/saída.
2. **`ST_CFG_DMA_A`:** Comanda o `coproc_dma_ctrl` para configurar o DMA (`MEM_ADDR = ADDR_A`, `AXI_ADDR = 0x2000_0000`, `XFER_LEN = ARRAY_SIZE²`, `DIR = 0`, `AXI_INC = 0`, `START = 1`).
3. **`ST_WAIT_DMA_A`:** Aguarda o `coproc_dma_ctrl` reportar `STATUS.DONE == 1` do DMA (enquanto o `coproc_axi_slave` grava os elementos de $A$ no `coproc_input_skew_buf`).
4. **`ST_CFG_DMA_B`:** Comanda o `coproc_dma_ctrl` para configurar o DMA (`MEM_ADDR = ADDR_B`, `AXI_ADDR = 0x2000_0004`, `XFER_LEN = ARRAY_SIZE²`, `DIR = 0`, `AXI_INC = 0`, `START = 1`).
5. **`ST_WAIT_DMA_B`:** Aguarda conclusão da transferência de $B$ pelo DMA.
6. **`ST_COMPUTE`:** Ativa `array_en_w = 1`. O `coproc_input_skew_buf` injeta as frentes de onda escalonadas de $A$ (esquerda) e $B$ (topo) na malha por exatamente:
   $$T_{\text{comp}} = 3 \times \text{ARRAY\_SIZE} - 2 \text{ ciclos}$$
   Ao final dos $T_{\text{comp}}$ ciclos, todos os PEs contêm o resultado final $C_{i,j}$ estabilizado.
7. **`ST_DRAIN_C`:** Ativa `drain_en_w = 1` por `ARRAY_SIZE` ciclos (deslocamento por colunas ou linhas) para transferir os resultados acumulados dos PEs (já passando pela etapa de truncamento/arredondamento) para o `coproc_output_buf`.
8. **`ST_CFG_DMA_C`:** Comanda o `coproc_dma_ctrl` para configurar o DMA (`MEM_ADDR = ADDR_C`, `AXI_ADDR = 0x2000_0008`, `XFER_LEN = ARRAY_SIZE²`, `DIR = 1`, `AXI_INC = 0`, `START = 1`).
9. **`ST_WAIT_DMA_C`:** Aguarda o DMA concluir a leitura de todas as `ARRAY_SIZE²` palavras do `coproc_output_buf` e sua efetiva gravação na Dual-Port RAM.
10. **`ST_DONE`:** Desativa `busy_r = 0`, ativa `done_pulse_w = 1` (que seta `STATUS.DONE = 1` e aciona `irq_o` se `CTRL.IRQ_EN == 1`) e retorna para `ST_IDLE`.

### 3.3. Aritmética, Largura do Acumulador e Flag de Síntese

Cada PE executa a operação MAC com sinal (`signed`):
$$\text{acc\_r}_{i,j}[t+1] = \text{acc\_r}_{i,j}[t] + (\text{a\_in\_i} \times \text{b\_in\_i})$$

* **Largura dos Operandos:** `DATA_WIDTH = 32` (`signed [31:0]`).
* **Largura do Acumulador Interno (`ACC_WIDTH`):** `2 * DATA_WIDTH + $clog2(ARRAY_SIZE)` (ex.: 67 bits para $8\times8$, ou fixado em 64 bits estendidos), evitando *overflow* intermediário durante as acumulações parciais.
* **Redução para 32 bits (Parâmetros de Síntese `ROUND_MODE` e `SHIFT_BITS`):**
  * `SHIFT_BITS` (padrão `0` para inteiros puros; configurável $>0$ para ponto fixo escalonado): define quantos bits menos significativos são descartados no deslocamento à direita (`acc_r >>> SHIFT_BITS`).
  * `ROUND_MODE` (`0` = **Truncamento**, `1` = **Arredondamento *Round-Half-Up***): implementado via bloco `generate if (ROUND_MODE)` na saída dos PEs/drenagem:
    * **`ROUND_MODE == 0` (Truncamento):** Descarta diretamente os bits inferiores (`acc_r[SHIFT_BITS + DATA_WIDTH - 1 : SHIFT_BITS]`).
    * **`ROUND_MODE == 1` (Arredondamento):** Soma o bit de guarda (`acc_r[SHIFT_BITS - 1]` quando `SHIFT_BITS > 0`) antes da extração de 32 bits, reduzindo o viés de quantização. Apenas o circuito selecionado pelo parâmetro é sintetizado.

### 3.4. Nota de Arquitetura — Opção de Ajuste Futuro (Drenagem de Saída)

A especificação atual adota o **deslocamento (*shift/drain*) dos PEs para um buffer de saída dedicado (`coproc_output_buf`)**, o que simplifica o roteamento físico (*fan-in* reduzido) e desacopla o tempo de leitura AXI4-Lite da malha sistólica.

> **Opção de Ajuste Futuro (Multiplexação Direta para o DMA):** Caso se deseje eliminar os registradores do `coproc_output_buf` e os `ARRAY_SIZE` ciclos do estado `ST_DRAIN_C`, o design pode ser ajustado futuramente para conectar os acumuladores `acc_r` dos PEs diretamente a uma árvore de multiplexadores (`ARRAY_SIZE² : 1`) indexada por um contador de leitura no `coproc_axi_slave`. Essa alternativa economiza área de flip-flops, ao custo de maior profundidade combinacional no caminho de leitura (`s_axi_rdata_o`) para malhas maiores como $8\times8$.

---

## 4. Decomposição em Submódulos e Interfaces Internas

### 4.1. `coproc_regs` (Banco de Registradores MMIO)
* **Papel:** Interfaceia diretamente com o `memory_decoder` (`coproc_cfg_*`), armazena `CTRL`, `STATUS`, `ADDR_A`, `ADDR_B`, `ADDR_C` e expõe as dimensões (`ARRAY_SIZE`), além de gerar `irq_o = status_done_r & ctrl_irq_en_r`.
* **Interface:**
  * *Externa:* `coproc_cfg_req_i`, `coproc_cfg_we_i`, `coproc_cfg_be_i[3:0]`, `coproc_cfg_addr_i[7:0]`, `coproc_cfg_wdata_i[31:0]`, `coproc_cfg_rdata_o[31:0]`, `coproc_cfg_ready_o`, `irq_o`.
  * *Interna:* `start_pulse_o`, `soft_rst_o`, `addr_a_o[31:0]`, `addr_b_o[31:0]`, `addr_c_o[31:0]`, `busy_i`, `done_pulse_i`, `err_pulse_i`.

### 4.2. `coproc_fsm` (Controlador Principal)
* **Papel:** Orquestra a sequência completa de 10 estados (carga de $A$, carga de $B$, contagem dos $3N - 2$ ciclos de computação, drenagem de $C$, escrita de $C$ via DMA e sinalização de término).
* **Interface:**
  * *Com `coproc_regs`:* `start_pulse_i`, `soft_rst_i`, `busy_o`, `done_pulse_o`, `err_pulse_o`.
  * *Com `coproc_dma_ctrl`:* `dma_cmd_start_o`, `dma_cmd_dir_o`, `dma_cmd_mem_addr_o[31:0]`, `dma_cmd_axi_addr_o[31:0]`, `dma_cmd_len_o[15:0]`, `dma_cmd_done_i`, `dma_cmd_err_i`.
  * *Com Datapath:* `buf_clear_o`, `skew_en_o`, `array_en_o`, `array_clr_o`, `drain_en_o`.

### 4.3. `coproc_dma_ctrl` (Mestre de Configuração do DMA)
* **Papel:** Traduz os comandos de alto nível da `coproc_fsm` em uma sequência de escritas/leituras nativas nos registradores do `dma_controller` (`MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `CTRL`) e realiza o *polling* interno no registrador `STATUS` do DMA até detectar `DONE` (limpando o bit `DONE` do DMA via W1C ao final).
* **Interface:**
  * *Com `coproc_fsm`:* `cmd_start_i`, `cmd_dir_i`, `cmd_mem_addr_i[31:0]`, `cmd_axi_addr_i[31:0]`, `cmd_len_i[15:0]`, `cmd_done_o`, `cmd_err_o`.
  * *Externa (para `memory_front_end`):* `dma_cfg_req_o`, `dma_cfg_we_o`, `dma_cfg_be_o[3:0]`, `dma_cfg_addr_o[7:0]`, `dma_cfg_wdata_o[31:0]`, `dma_cfg_rdata_i[31:0]`, `dma_cfg_ready_i`.

### 4.4. `coproc_axi_slave` (Interface AXI4-Lite Slave)
* **Papel:** Decodifica as transações AXI4-Lite vindas do `dma_controller`. Escritas em `0x2000_0000` geram pulso `wr_a_en_o` para o buffer de $A$; escritas em `0x2000_0004` geram `wr_b_en_o` para o buffer de $B$; leituras em `0x2000_0008` geram `rd_c_en_o` para o `coproc_output_buf`. Endereços inválidos retornam `SLVERR` (`2'b10`).
* **Interface:**
  * *Externa:* Todos os sinais `s_axi_*_i` e `s_axi_*_o`.
  * *Interna:* `wr_a_en_o`, `wr_b_en_o`, `wr_data_o[31:0]`, `rd_c_en_o`, `rd_c_data_i[31:0]`.

### 4.5. `coproc_input_skew_buf` (Buffers de Entrada e Rede de *Skewing*)
* **Papel:** Armazena as matrizes $A$ e $B$ em bancos de registradores internos (`mem_a_r`, `mem_b_r` de `ARRAY_SIZE × ARRAY_SIZE × 32 bits`) conforme chegam linearmente pelo AXI4-Lite. Durante `ST_COMPUTE` (`skew_en_i == 1`), lê cada linha $i$ de $A$ e cada coluna $j$ de $B$ com atraso escalonado de $i$ e $j$ ciclos (injetando `0` fora da janela válida), alimentando a borda esquerda e a borda superior da malha sistólica.
* **Interface:**
  * `clear_i`, `wr_a_en_i`, `wr_b_en_i`, `wr_data_i[31:0]`, `skew_en_i`.
  * `a_edge_o[ARRAY_SIZE-1:0][31:0]` (vetor de entrada esquerda da malha), `b_edge_o[ARRAY_SIZE-1:0][31:0]` (vetor de entrada superior da malha).

### 4.6. `systolic_array` e `pe_mac` (Malha Sistólica e Elemento de Processamento)
* **Papel:**
  * `pe_mac`: Registra `a_reg_r <= a_in_i` e `b_reg_r <= b_in_i` (repassando-os para `a_out_o` e `b_out_o`), acumula `acc_r <= acc_r + a_in_i * b_in_i` quando `en_i == 1`, aplica a lógica sintetizada de truncamento/arredondamento e desloca o resultado de 32 bits para `c_out_o` (`c_shift_r <= c_in_i`) quando `drain_en_i == 1`.
  * `systolic_array`: Instancia uma grade 2D de `ARRAY_SIZE × ARRAY_SIZE` módulos `pe_mac` via `generate`, interconectando `a_out_w -> a_in_w` horizontalmente e `b_out_w -> b_in_w` / `c_out_w -> c_in_w` verticalmente.
* **Interface (`systolic_array`):**
  * `en_i`, `clr_i`, `drain_en_i`.
  * `a_edge_i[ARRAY_SIZE-1:0][31:0]`, `b_edge_i[ARRAY_SIZE-1:0][31:0]`.
  * `c_drain_o[ARRAY_SIZE-1:0][31:0]` (saída inferior da malha durante a drenagem).

### 4.7. `coproc_output_buf` (Buffer de Saída de $C$)
* **Papel:** Captura os vetores de `ARRAY_SIZE` palavras vindos de `c_drain_i` durante os `ARRAY_SIZE` ciclos do estado `ST_DRAIN_C` (armazenando-os em `mem_c_r`) e fornece uma palavra de 32 bits por ciclo em ordem *row-major* ao `coproc_axi_slave` a cada pulso `rd_c_en_i`.
* **Interface:**
  * `clear_i`, `drain_en_i`, `c_drain_i[ARRAY_SIZE-1:0][31:0]`.
  * `rd_c_en_i`, `rd_c_data_o[31:0]`.

---

## 5. Protocolos Definidos

### 5.1. Protocolo MMIO do Core (`coproc_cfg_*`)
* Barramento nativo síncrono de registradores vindo do `memory_decoder` (faixa `0x1000_0000` – `0x1000_00FF`), resposta em 1 ciclo (`coproc_cfg_ready_o = 1`).

### 5.2. Protocolo Mestre de Configuração do DMA (`dma_cfg_*`)
* Barramento nativo idêntico ao protocolo de configuração do `dma_controller`. O `coproc_dma_ctrl` inicia requisições com `dma_cfg_req_o = 1` e conclui cada leitura/escrita de registrador na borda de subida do clock em que `dma_cfg_ready_i == 1`.

### 5.3. Protocolo AXI4-Lite Slave (`s_axi_*`)
* **Mapeamento de Endereços AXI4-Lite:**
  * `0x2000_0000` (`COPROC_IN_A`): Escrita sequencial dos `ARRAY_SIZE²` elementos da Matriz $A$.
  * `0x2000_0004` (`COPROC_IN_B`): Escrita sequencial dos `ARRAY_SIZE²` elementos da Matriz $B$.
  * `0x2000_0008` (`COPROC_OUT_C`): Leitura sequencial dos `ARRAY_SIZE²` elementos da Matriz $C$.
* Respostas válidas retornam `2'b00` (`OKAY`); acessos a offsets não mapeados ou direção inválida (ex.: leitura em `COPROC_IN_A`) retornam `2'b10` (`SLVERR`).

### 5.4. Protocolo de Interrupção (`irq_o`)
* *Level-triggered*, ativo alto. Permanece em `1` após o término da escrita de $C$ na RAM (`STATUS.DONE == 1` e `CTRL.IRQ_EN == 1`) até que o firmware limpe `STATUS.DONE` escrevendo `1` no bit `[1]` de `STATUS` (W1C).

---

## 6. Registradores MMIO (Base: `0x1000_0000`)

| Offset | Nome | Acesso | Reset | Campos e Descrição |
| :---: | :--- | :---: | :---: | :--- |
| `0x00` | `CTRL` | R/W | `0x0` | `[0] START`: Escrever `1` inicia o ciclo completo ($A \rightarrow B \rightarrow \text{Calc} \rightarrow C$); auto-limpante.<br>`[1] IRQ_EN`: Habilita a saída `irq_o` quando `STATUS.DONE == 1`.<br>`[2] SOFT_RST`: Reinicia a FSM, buffers e acumuladores internos. |
| `0x04` | `STATUS` | R/W1C | `0x0` | `[0] BUSY` (R/O): `1` durante toda a operação (incluindo transferências DMA).<br>`[1] DONE` (R/W1C): `1` após o DMA concluir a escrita de $C$ na RAM; limpo escrevendo `1`.<br>`[2] ERR` (R/W1C): `1` se o DMA reportar erro AXI ou se `START` for escrito com `BUSY == 1`. |
| `0x08` | `ADDR_A` | R/W | `0x0` | Endereço base da Matriz $A$ na Dual-Port RAM (alinhado em 4 bytes). |
| `0x0C` | `ADDR_B` | R/W | `0x0` | Endereço base da Matriz $B$ na Dual-Port RAM (alinhado em 4 bytes). |
| `0x10` | `ADDR_C` | R/W | `0x0` | Endereço base da Matriz $C$ na Dual-Port RAM (alinhado em 4 bytes). |
| `0x14` | `DIM_M` | R/O | `ARRAY_SIZE` | Dimensão $M$ fixa na síntese (`ARRAY_SIZE`). |
| `0x18` | `DIM_N` | R/O | `ARRAY_SIZE` | Dimensão $N$ fixa na síntese (`ARRAY_SIZE`). |
| `0x1C` | `DIM_K` | R/O | `ARRAY_SIZE` | Dimensão $K$ fixa na síntese (`ARRAY_SIZE`). |

---

## 7. Interfaces Definidas (`systolic_coprocessor`)

### Parâmetros de Elaboração
* `ARRAY_SIZE = 4`: Dimensão $N \times N$ da malha sistólica (`2`, `4` ou `8`; máximo `8`).
* `DATA_WIDTH = 32`: Largura dos operandos com sinal (`INT32`).
* `ADDR_WIDTH = 32`: Largura dos barramentos de endereço.
* `ROUND_MODE = 1'b0`: Flag de síntese da redução de saída (`0` = Truncamento; `1` = Arredondamento *Round-Half-Up*).
* `SHIFT_BITS = 0`: Deslocamento à direita na redução do acumulador interno para 32 bits (`0` para inteiros puros; $>0$ para ponto fixo).

### Portas do Módulo

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `clk_i` | Input | 1 | Sistema | Clock principal do sistema (borda de subida). |
| `rst_n_i` | Input | 1 | Sistema | Reset ativo baixo. |
| `irq_o` | Output | 1 | Interrupção | Interrupção externa para o `core_rv32i` (ativa após gravação de $C$ na RAM). |
| `coproc_cfg_req_i` | Input | 1 | MMIO Slave (Core) | Requisição de acesso MMIO vinda do `memory_decoder`. |
| `coproc_cfg_we_i` | Input | 1 | MMIO Slave (Core) | Escrita (`1`) ou Leitura (`0`) nos registradores MMIO. |
| `coproc_cfg_be_i` | Input | 4 | MMIO Slave (Core) | Máscara de *byte-enable*. |
| `coproc_cfg_addr_i` | Input | 8 | MMIO Slave (Core) | Offset do registrador (`0x00` a `0x1C`). |
| `coproc_cfg_wdata_i` | Input | 32 | MMIO Slave (Core) | Dado de escrita vindo do Core. |
| `coproc_cfg_rdata_o` | Output | 32 | MMIO Slave (Core) | Dado lido dos registradores MMIO. |
| `coproc_cfg_ready_o` | Output | 1 | MMIO Slave (Core) | Confirmação de conclusão do acesso MMIO (`1`). |
| `dma_cfg_req_o` | Output | 1 | DMA Config Master | Requisição de acesso aos registradores do `dma_controller`. |
| `dma_cfg_we_o` | Output | 1 | DMA Config Master | Escrita (`1`) ou Leitura (`0`) nos registradores do DMA. |
| `dma_cfg_be_o` | Output | 4 | DMA Config Master | Máscara de bytes para escrita no DMA (`4'b1111`). |
| `dma_cfg_addr_o` | Output | 8 | DMA Config Master | Offset do registrador do DMA (`0x00` a `0x14`). |
| `dma_cfg_wdata_o` | Output | 32 | DMA Config Master | Dado de configuração enviado ao DMA. |
| `dma_cfg_rdata_i` | Input | 32 | DMA Config Master | Dado lido do DMA (ex.: `STATUS` para *polling*). |
| `dma_cfg_ready_i` | Input | 1 | DMA Config Master | Confirmação de conclusão do acesso de configuração do DMA. |
| `s_axi_awaddr_i` | Input | 32 | AXI4-Lite Slave | Endereço de escrita vindo do DMA. |
| `s_axi_awprot_i` | Input | 3 | AXI4-Lite Slave | Proteção de escrita AXI. |
| `s_axi_awvalid_i` | Input | 1 | AXI4-Lite Slave | Endereço de escrita válido. |
| `s_axi_awready_o` | Output | 1 | AXI4-Lite Slave | Coprocessador pronto para aceitar endereço de escrita. |
| `s_axi_wdata_i` | Input | 32 | AXI4-Lite Slave | Palavra de 32 bits escrita pelo DMA ($A$ ou $B$). |
| `s_axi_wstrb_i` | Input | 4 | AXI4-Lite Slave | Máscara de bytes de escrita. |
| `s_axi_wvalid_i` | Input | 1 | AXI4-Lite Slave | Dado de escrita válido. |
| `s_axi_wready_o` | Output | 1 | AXI4-Lite Slave | Coprocessador pronto para aceitar dado de escrita. |
| `s_axi_bresp_o` | Output | 2 | AXI4-Lite Slave | Resposta da escrita (`OKAY` / `SLVERR`). |
| `s_axi_bvalid_o` | Output | 1 | AXI4-Lite Slave | Resposta de escrita válida. |
| `s_axi_bready_i` | Input | 1 | AXI4-Lite Slave | DMA pronto para receber resposta de escrita. |
| `s_axi_araddr_i` | Input | 32 | AXI4-Lite Slave | Endereço de leitura vindo do DMA. |
| `s_axi_arprot_i` | Input | 3 | AXI4-Lite Slave | Proteção de leitura AXI. |
| `s_axi_arvalid_i` | Input | 1 | AXI4-Lite Slave | Endereço de leitura válido. |
| `s_axi_arready_o` | Output | 1 | AXI4-Lite Slave | Coprocessador pronto para aceitar endereço de leitura. |
| `s_axi_rdata_o` | Output | 32 | AXI4-Lite Slave | Palavra de 32 bits lida pelo DMA ($C$). |
| `s_axi_rresp_o` | Output | 2 | AXI4-Lite Slave | Resposta da leitura (`OKAY` / `SLVERR`). |
| `s_axi_rvalid_o` | Output | 1 | AXI4-Lite Slave | Dado de leitura válido. |
| `s_axi_rready_i` | Input | 1 | AXI4-Lite Slave | DMA pronto para receber dado de leitura. |