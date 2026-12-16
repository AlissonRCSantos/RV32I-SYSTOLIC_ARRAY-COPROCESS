# Especificação de Microarquitetura — Árbitro de Barramento (`bus_arbiter`)

## 1. Visão Geral e Funcionalidade

O módulo `bus_arbiter` é um árbitro combinacional responsável por garantir a coerência de memória na **Dual-Port RAM** de 64 KB diante de acessos simultâneos provenientes do **Core RV32I** (via `memory_decoder`, conectado à Porta A) e do **Controlador DMA** (conectado à Porta B).

Como a memória de dados é uma *True Dual-Port RAM* (duas portas físicas independentes de leitura/escrita), acessos concorrentes em endereços distintos ou leituras simultâneas ocorrem em paralelo sem qualquer penalidade. O `bus_arbiter` atua **exclusivamente quando há tentativa de escrita concorrente no mesmo endereço de palavra** por ambos os mestres, concedendo **prioridade fixa ao DMA** e inserindo um *stall* de 1 ciclo no `core_rv32i` até que a escrita do DMA seja concluída.

---

## 2. Requisitos Funcionais

* **RF01 — Operação Paralela Livre de Conflitos:** Permitir que a Porta A (Core) e a Porta B (DMA) acessem a Dual-Port RAM simultaneamente sem *stall* sempre que não houver escrita concorrente no mesmo endereço de palavra de 32 bits.
* **RF02 — Detecção de Escrita Concorrente no Mesmo Endereço:** Identificar no mesmo ciclo de clock a condição em que tanto o Core quanto o DMA solicitam escrita (`req == 1` e `we == 1`) no mesmo índice de palavra (`addr[15:2]`).
* **RF03 — Prioridade Fixa ao DMA:** Quando o conflito de escrita ocorrer:
  * Conceder acesso imediato à **Porta B (DMA)**, mantendo `dma_ready_o = 1` e habilitando a escrita do DMA na RAM.
  * Bloquear a escrita da **Porta A (Core)** naquele ciclo (`ram_a_we_o = 4'b0000`) e reduzir `core_ready_o = 0` para congelar o pipeline do `core_rv32i`.
* **RF04 — Adaptação de Sinais para Dual-Port RAM:** Converter os sinais de requisição e máscara de *byte-enable* (`req`, `we`, `be[3:0]`) de cada mestre nos sinais nativos da RAM síncrona (`en`, `we[3:0]`, `addr[13:0]`, `wdata[31:0]`, `rdata[31:0]`).
* **RF05 — Latência Zero:** Operar de forma puramente combinacional para não adicionar ciclos extras de espera às transações da RAM.

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos Interno

```text
  core_req_i / core_we_i ---------+
  core_addr_i[15:2] --------------+---> +--------------------+
                                        | Detector de        |
  dma_req_i / dma_we_i -----------+---> | Conflito de Escrita| ---> write_conflict
  dma_addr_i[15:2] ---------------+     +---------+----------+
                                                  |
                        +-------------------------+-------------------------+
                        |                                                   |
                        v                                                   v
        +-------------------------------+                   +-------------------------------+
        |       Controle Porta A        |                   |       Controle Porta B        |
        |         (Core RV32I)          |                   |       (Controlador DMA)       |
        |                               |                   |                               |
        | ram_a_en   = core_req_i & ~c  |                   | ram_b_en   = dma_req_i        |
        | ram_a_we   = (core_we_i & ~c) |                   | ram_b_we   = dma_we_i ?       |
        |              ? core_be_i : 0  |                   |              dma_be_i : 0     |
        | core_ready = ~write_conflict  |                   | dma_ready  = 1'b1             |
        +---------------+---------------+                   +---------------+---------------+
                        |                                                   |
                        v                                                   v
               [Porta A Dual-Port RAM]                             [Porta B Dual-Port RAM]
```

### 3.2. Equações Booleanas da Arbitragem

Considerando o endereçamento de 64 KB ($16.384$ palavras de 32 bits, indexadas por `addr[15:2]`):

```verilog
// Condição exclusiva de escrita simultânea na mesma palavra de 32 bits
wire write_conflict = core_req_i && core_we_i &&
                      dma_req_i  && dma_we_i  &&
                      (core_addr_i[15:2] == dma_addr_i[15:2]);

// Porta A (Core RV32I) — bloqueada apenas durante write_conflict
assign ram_a_en_o    = core_req_i && !write_conflict;
assign ram_a_we_o    = (core_req_i && core_we_i && !write_conflict) ? core_be_i : 4'b0000;
assign ram_a_addr_o  = core_addr_i[15:2];
assign ram_a_wdata_o = core_wdata_i;
assign core_rdata_o  = ram_a_rdata_i;
assign core_ready_o  = !write_conflict;

// Porta B (DMA) — prioridade máxima, nunca sofre stall do árbitro
assign ram_b_en_o    = dma_req_i;
assign ram_b_we_o    = (dma_req_i && dma_we_i) ? dma_be_i : 4'b0000;
assign ram_b_addr_o  = dma_addr_i[15:2];
assign ram_b_wdata_o = dma_wdata_i;
assign dma_rdata_o   = ram_b_rdata_i;
assign dma_ready_o   = 1'b1;
```

### 3.3. Comportamento Temporal no Conflito (Exemplo)

* **Ciclo $T$:** Core tenta escrever na palavra `0x0400` enquanto o DMA também escreve na palavra `0x0400`.
  * `write_conflict` vai a `1`.
  * A Porta B efetiva a escrita do DMA na borda de subida do clock; `dma_ready_o = 1` permite que o DMA avance para o próximo estado.
  * A Porta A tem `ram_a_we_o = 4'b0000` e `core_ready_o = 0`; o `core_rv32i` congela o estágio `MEM` e mantém os sinais da escrita estáveis.
* **Ciclo $T+1$:** O DMA já avançou para outro endereço (ou finalizou a escrita).
  * `write_conflict` retorna a `0`.
  * A Porta A efetiva a escrita do Core na palavra `0x0400` e `core_ready_o = 1` libera o pipeline do processador.

---

## 4. Submódulos Presentes

Por ser um bloco combinacional compacto de comparação de endereços e *gating* de sinais de escrita/pronto, o `bus_arbiter` é implementado como um **módulo plano (sem submódulos hierárquicos)**.

---

## 5. Protocolos Definidos

### 5.1. Interface Lado Mestres (Core e DMA)
* Segue o protocolo nativo de memória com controle de fluxo (`req`, `we`, `be`, `addr`, `wdata`, `rdata`, `ready`).
* A transação é considerada aceita na borda de subida do clock em que `req == 1` e `ready == 1`.

### 5.2. Interface Lado Dual-Port RAM (Portas A e B)
* **Endereçamento por Palavra:** Converte o endereço em bytes de 16 bits (`addr[15:0]`) para endereço de palavra de 14 bits (`addr[15:2]`), cobrindo as $16.384$ palavras de 32 bits da RAM.
* **Byte-Write Enable:** Gera o vetor `we[3:0]` por porta, permitindo escritas parciais de byte (`SB`), meia-palavra (`SH`) ou palavra inteira (`SW`) na Porta A, e escritas completas (`4'b1111`) na Porta B.

---

## 6. Registradores

O módulo `bus_arbiter` é puramente combinacional e **não possui registradores internos**.

---

## 7. Interfaces Definidas (`bus_arbiter`)

### Parâmetros de Elaboração
* `RAM_ADDR_WIDTH = 14`: Largura do endereço de palavra na Dual-Port RAM ($2^{14} = 16.384$ palavras = 64 KB).
* `DATA_WIDTH = 32`: Largura da palavra de dados.

### Portas do Módulo

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `core_req_i` | Input | 1 | Core (via Decoder) | Requisição de acesso à RAM vinda do Core. |
| `core_we_i` | Input | 1 | Core (via Decoder) | Escrita (`1`) ou Leitura (`0`) do Core. |
| `core_be_i` | Input | 4 | Core (via Decoder) | Máscara de *byte-enable* do Core. |
| `core_addr_i` | Input | 16 | Core (via Decoder) | Endereço em bytes (64 KB) vindo do Decoder. |
| `core_wdata_i` | Input | 32 | Core (via Decoder) | Dado de escrita vindo do Core. |
| `core_rdata_o` | Output | 32 | Core (via Decoder) | Dado lido da Porta A retornado ao Core. |
| `core_ready_o` | Output | 1 | Core (via Decoder) | `1` quando o acesso do Core não sofre conflito; `0` durante *stall*. |
| `dma_req_i` | Input | 1 | DMA Controller | Requisição de acesso à RAM vinda do DMA. |
| `dma_we_i` | Input | 1 | DMA Controller | Escrita (`1`) ou Leitura (`0`) do DMA. |
| `dma_be_i` | Input | 4 | DMA Controller | Máscara de *byte-enable* do DMA (`4'b1111`). |
| `dma_addr_i` | Input | 32 | DMA Controller | Endereço em bytes emitido pelo DMA (usa `[15:2]`). |
| `dma_wdata_i` | Input | 32 | DMA Controller | Dado de escrita vindo do DMA. |
| `dma_rdata_o` | Output | 32 | DMA Controller | Dado lido da Porta B retornado ao DMA. |
| `dma_ready_o` | Output | 1 | DMA Controller | Sempre `1'b1` (DMA detém prioridade máxima). |
| `ram_a_en_o` | Output | 1 | Dual-Port RAM (Porta A) | Habilitação da Porta A da RAM. |
| `ram_a_we_o` | Output | 4 | Dual-Port RAM (Porta A) | Máscara de escrita por byte na Porta A (`0000` se bloqueado). |
| `ram_a_addr_o` | Output | 14 | Dual-Port RAM (Porta A) | Endereço de palavra (`core_addr_i[15:2]`) na Porta A. |
| `ram_a_wdata_o` | Output | 32 | Dual-Port RAM (Porta A) | Dado de escrita na Porta A. |
| `ram_a_rdata_i` | Input | 32 | Dual-Port RAM (Porta A) | Dado lido da Porta A. |
| `ram_b_en_o` | Output | 1 | Dual-Port RAM (Porta B) | Habilitação da Porta B da RAM. |
| `ram_b_we_o` | Output | 4 | Dual-Port RAM (Porta B) | Máscara de escrita por byte na Porta B. |
| `ram_b_addr_o` | Output | 14 | Dual-Port RAM (Porta B) | Endereço de palavra (`dma_addr_i[15:2]`) na Porta B. |
| `ram_b_wdata_o` | Output | 32 | Dual-Port RAM (Porta B) | Dado de escrita na Porta B. |
| `ram_b_rdata_i` | Input | 32 | Dual-Port RAM (Porta B) | Dado lido da Porta B. |