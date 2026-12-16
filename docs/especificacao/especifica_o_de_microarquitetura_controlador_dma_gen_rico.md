# Especificação de Microarquitetura — Controlador DMA Genérico (`dma_controller`)

## 1. Visão Geral e Funcionalidade

O módulo `dma_controller` é um controlador de Acesso Direto à Memória **genérico, agnóstico à aplicação e reutilizável**, responsável pela transferência autônoma de blocos contíguos de palavras de 32 bits entre a **Dual-Port RAM** (memória de dados compartilhada) e um dispositivo periférico conectado via **AXI4-Lite** (neste sistema, o Coprocessador de Matriz Sistólica).

O `dma_controller` não possui registradores específicos de matrizes (`ADDR_A`, `ADDR_B`, `ADDR_C`). Em vez disso, ele opera sobre descritores genéricos de transferência (**Endereço Base na RAM**, **Endereço Alvo AXI4-Lite**, **Quantidade de Palavras** e **Direção da Transferência**), configurados e disparados pelo **Coprocessador** (ou pelo Core via barramento de configuração).

No fluxo do sistema:
1. O Coprocessador (que retém `ADDR_A`, `ADDR_B` e `ADDR_C`) configura o DMA para transferir o bloco de $A$ (`RAM -> AXI4-Lite`) e aguarda `DONE`.
2. Em seguida, o Coprocessador configura o DMA para transferir o bloco de $B$ (`RAM -> AXI4-Lite`) e aguarda `DONE`.
3. Após concluir o cálculo na malha sistólica, o Coprocessador configura o DMA para transferir o bloco de $C$ (`AXI4-Lite -> RAM`) e aguarda `DONE`.

## 2. Requisitos Funcionais

* **RF01 — Arquitetura Genérica e Reutilizável:** Implementar um motor de transferência de bloco único (`RAM <-> AXI4-Lite`) parametrizável (`DATA_WIDTH = 32`, `ADDR_WIDTH = 32`, `CNT_WIDTH`), sem acoplamento com dimensões ou endereços específicos de matrizes.
* **RF02 — Transferência Bidirecional Configurável:** Suportar dois modos de operação selecionáveis por registrador:
  * `DIR = 0` (**Memória $\rightarrow$ Periférico**): Lê `XFER_LEN` palavras contíguas da Dual-Port RAM a partir de `MEM_ADDR` e as escreve no endereço `AXI_ADDR` via AXI4-Lite.
  * `DIR = 1` (**Periférico $\rightarrow$ Memória**): Lê `XFER_LEN` palavras do endereço `AXI_ADDR` via AXI4-Lite e as grava contiguamente na Dual-Port RAM a partir de `MEM_ADDR`.
* **RF03 — Modo de Endereçamento AXI4-Lite Configurável:** Permitir manter o endereço `AXI_ADDR` fixo a cada palavra (ideal para FIFOs/portas de streaming no coprocessador) ou autoincrementá-lo (`+4` bytes por palavra), controlado pelo bit `CTRL.AXI_INC`.
* **RF04 — Interface Nativa de Memória (Alta Prioridade):** Comunicar-se com a Dual-Port RAM usando o mesmo protocolo nativo do `core_rv32i` (`req`, `we`, `be`, `addr`, `wdata`, `rdata`, `ready`), possuindo prioridade no árbitro em conflitos de escrita no mesmo endereço.
* **RF05 — Mestre AXI4-Lite Completo:** Implementar os 5 canais AXI4-Lite (`AW`, `W`, `B`, `AR`, `R`) para transferências *single-beat* de 32 bits, monitorando respostas `BRESP` e `RRESP`.
* **RF06 — Autonomia e Sinalização de Estado:** Executar todo o bloco de `XFER_LEN` palavras sem intervenção externa após `CTRL.START = 1`, sinalizando `STATUS.BUSY`, `STATUS.DONE` e `STATUS.ERR`, além de manter o contador em tempo real `XFER_CNT`.

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos Interno

```
  [Coprocessador / Bus de Config]
           | (cfg_req, cfg_we, cfg_be, cfg_addr, cfg_wdata, cfg_rdata, cfg_ready)
           v
  +-----------------+     start / dir / inc   +-------------------+
  |    dma_regs     | ----------------------> |                   |
  | (CTRL, STATUS,  | <---------------------- |      dma_fsm      |
  |  MEM_ADDR,      |     status / xfer_cnt   | (Controle Genérico|
  |  AXI_ADDR,      |                         |  de Transferência)|
  |  XFER_LEN, CNT) |                         +----+---------+----+
  +-----------------+                              |         |
        |     |                                    |         |
  mem_base   axi_base                              v         v
        v     v                               +--------+ +----------------+
  +-----------------+  mem_addr / axi_addr    |dma_mem | | dma_axi_master |
  |  dma_addr_gen   | ----------------------> |  _if   | |  (AXI4-Lite)   |
  | (Contadores e   |                         +---+----+ +-------+--------+
  |  Ponteiros)     |                             |              |
  +-----------------+                             |              |
                                           +------v------+ +-----v----------+
                                           | Reg de Dado | |  AXI4-Lite Bus |
                                           |  (32 bits)  | | (AW/W/B/AR/R)  |
                                           +-------------+ +----------------+
                                                  ^                ^
                                                  |                |
                                                  v                v
                                           [Dual-Port RAM]   [Coprocessador]
                                            (via Árbitro)
```

### 3.2. Máquina de Estados Finitos (`dma_fsm`)

1. **`IDLE`:** Aguarda `CTRL.START == 1`. Se `XFER_LEN == 0`, vai direto para `DONE_STATE`. Caso contrário, inicializa `dma_addr_gen` com `MEM_ADDR` e `AXI_ADDR`, zera `XFER_CNT`, ativa `STATUS.BUSY = 1` e desvia conforme `CTRL.DIR`:
   * Se `DIR == 0` (`RAM -> AXI`): vai para `MEM_READ`.
   * Se `DIR == 1` (`AXI -> RAM`): vai para `AXI_READ`.
2. **`MEM_READ` (`DIR == 0`):** Ativa `mem_req_o = 1`, `mem_we_o = 0` no endereço atual de `dma_addr_gen`. Quando `mem_ready_i == 1`, captura `mem_rdata_i` no registrador de dado de 32 bits e avança para `AXI_WRITE`.
3. **`AXI_WRITE` (`DIR == 0`):** Envia o dado capturado nos canais `AW` e `W` do `dma_axi_master` para o endereço AXI atual. Aguarda `BVALID && BREADY`. Se `BRESP != OKAY`, seta `STATUS.ERR = 1` e vai para `DONE_STATE`; caso contrário, vai para `NEXT_WORD`.
4. **`AXI_READ` (`DIR == 1`):** Envia requisição de leitura no canal `AR` do `dma_axi_master` para o endereço AXI atual e aguarda `RVALID && RREADY`. Captura `RDATA` no registrador de dado. Se `RRESP != OKAY`, seta `STATUS.ERR = 1` e vai para `DONE_STATE`; caso contrário, avança para `MEM_WRITE`.
5. **`MEM_WRITE` (`DIR == 1`):** Ativa `mem_req_o = 1`, `mem_we_o = 1` escrevendo o dado capturado no endereço de RAM atual. Quando `mem_ready_i == 1` (prioridade garantida pelo árbitro), avança para `NEXT_WORD`.
6. **`NEXT_WORD`:** Incrementa `XFER_CNT` (`+1`), avança o ponteiro de memória (`+4` bytes) e, se `CTRL.AXI_INC == 1`, avança o ponteiro AXI (`+4` bytes).
   * Se `XFER_CNT < XFER_LEN`: retorna para `MEM_READ` (se `DIR == 0`) ou `AXI_READ` (se `DIR == 1`).
   * Se `XFER_CNT == XFER_LEN`: avança para `DONE_STATE`.
7. **`DONE_STATE`:** Desativa `STATUS.BUSY = 0`, ativa `STATUS.DONE = 1` (W1C) e retorna para `IDLE`.

## 4. Submódulos Presentes

| Submódulo | Responsabilidade |
| :--- | :--- |
| `dma_regs` | Banco de registradores genéricos (`CTRL`, `STATUS`, `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `XFER_CNT`) acessível via interface de configuração. |
| `dma_fsm` | Máquina de estados finitos de 7 estados que controla o fluxo bidirecional (`RAM -> AXI` e `AXI -> RAM`) e o tratamento de erros/conclusão. |
| `dma_addr_gen` | Mantém o ponteiro corrente da RAM (sempre autoincrementado em `+4`), o ponteiro corrente AXI (fixo ou autoincrementado conforme `CTRL.AXI_INC`) e o contador de palavras transferidas. |
| `dma_mem_if` | Adapta os comandos da `dma_fsm` para o protocolo nativo de memória (`mem_req_o`, `mem_we_o`, `mem_be_o`, `mem_addr_o`, `mem_wdata_o`, `mem_rdata_i`, `mem_ready_i`). |
| `dma_axi_master` | Controlador mestre AXI4-Lite de 32 bits que executa transações *single-beat* de escrita (`AW/W/B`) e leitura (`AR/R`) e valida `BRESP`/`RRESP`. |

## 5. Protocolos Definidos

### 5.1. Protocolo de Acesso à Memória (`dma_controller` $\leftrightarrow$ Árbitro / Dual-Port RAM)
* **Tipo:** Barramento nativo idêntico ao da interface de dados do `core_rv32i`.
* **Operação:** Acessos sempre em palavras completas de 32 bits (`mem_be_o = 4'b1111`, alinhados em 4 bytes). A transferência é concluída na borda de subida do clock em que `mem_ready_i == 1`. Em caso de escrita simultânea no mesmo endereço entre Core e DMA, o árbitro concede acesso imediato ao DMA (`mem_ready_i = 1`).

### 5.2. Protocolo AXI4-Lite Master (`dma_controller` $\leftrightarrow$ Coprocessador)
* **Largura:** `ADDR_WIDTH = 32`, `DATA_WIDTH = 32`, `WSTRB = 4'b1111`, `AWPROT = ARPROT = 3'b000`.
* **Handshake:** Conforme especificação AMBA AXI4-Lite, `VALID` não depende de `READY`, e os sinais de endereço/dados permanecem estáveis até a ocorrência do handshake (`VALID && READY`).

### 5.3. Protocolo da Interface de Configuração (`cfg_*`)
* **Tipo:** Barramento nativo síncrono de registradores (`cfg_req_i`, `cfg_we_i`, `cfg_be_i`, `cfg_addr_i`, `cfg_wdata_i`, `cfg_rdata_o`, `cfg_ready_o`), com resposta em 1 ciclo (`cfg_ready_o = 1`), permitindo que o **Coprocessador** (ou o Core via decodificador) programe e dispare o DMA.

## 6. Registradores Genéricos do DMA

| Offset | Nome | Acesso | Reset | Campos e Descrição |
| :---: | :--- | :---: | :---: | :--- |
| `0x00` | `CTRL` | R/W | `0x0` | `[0] START`: Escrever `1` inicia a transferência (auto-limpante).<br>`[1] DIR`: Direção (`0` = RAM $\rightarrow$ AXI4-Lite; `1` = AXI4-Lite $\rightarrow$ RAM).<br>`[2] AXI_INC`: Modo de endereço AXI (`0` = endereço fixo / FIFO; `1` = incrementa `+4` a cada palavra).<br>`[3] SOFT_RST`: Escrever `1` reinicia a FSM e os contadores internos. |
| `0x04` | `STATUS` | R/W1C | `0x0` | `[0] BUSY` (R/O): `1` enquanto há transferência em andamento.<br>`[1] DONE` (R/W1C): `1` ao finalizar todas as `XFER_LEN` palavras; limpo escrevendo `1`.<br>`[2] ERR` (R/W1C): `1` em caso de falha AXI4-Lite (`BRESP`/`RRESP != 0`) ou disparo com `BUSY == 1`. |
| `0x08` | `MEM_ADDR` | R/W | `0x0` | Endereço inicial na Dual-Port RAM (alinhado em palavra de 32 bits). |
| `0x0C` | `AXI_ADDR` | R/W | `0x0` | Endereço inicial no barramento AXI4-Lite (porta de dados do coprocessador). |
| `0x10` | `XFER_LEN` | R/W | `0x0` | Quantidade total de palavras de 32 bits a transferir neste bloco (ex.: `ARRAY_SIZE²`). |
| `0x14` | `XFER_CNT` | R/O | `0x0` | Contador em tempo real de palavras já transferidas na transação atual (`0` até `XFER_LEN`). |

## 7. Interfaces Definidas (`dma_controller`)

### Parâmetros de Elaboração
* `ADDR_WIDTH = 32`: Largura dos barramentos de endereço.
* `DATA_WIDTH = 32`: Largura das palavras transferidas.
* `CNT_WIDTH  = 16`: Largura dos registradores `XFER_LEN` e `XFER_CNT` (suporta até $65.535$ palavras, cobrindo integralmente a RAM de 64 KB).

### Portas do Módulo

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `clk_i` | Input | 1 | Sistema | Clock principal do sistema (borda de subida). |
| `rst_n_i` | Input | 1 | Sistema | Reset ativo baixo. |
| `cfg_req_i` | Input | 1 | Config (Slave) | Requisição de acesso aos registradores do DMA. |
| `cfg_we_i` | Input | 1 | Config (Slave) | Escrita (`1`) ou Leitura (`0`) nos registradores. |
| `cfg_be_i` | Input | 4 | Config (Slave) | Máscara de *byte-enable* para escrita nos registradores. |
| `cfg_addr_i` | Input | 8 | Config (Slave) | Offset do registrador (`0x00` a `0x14`). |
| `cfg_wdata_i` | Input | 32 | Config (Slave) | Dado de configuração recebido. |
| `cfg_rdata_o` | Output | 32 | Config (Slave) | Dado lido dos registradores do DMA. |
| `cfg_ready_o` | Output | 1 | Config (Slave) | Confirmação de conclusão do acesso de configuração. |
| `mem_req_o` | Output | 1 | Memória (Nativo) | Requisição de leitura/escrita na Dual-Port RAM (para o Árbitro). |
| `mem_we_o` | Output | 1 | Memória (Nativo) | Escrita (`1`) ou Leitura (`0`) na RAM. |
| `mem_be_o` | Output | 4 | Memória (Nativo) | Máscara de bytes (`4'b1111`). |
| `mem_addr_o` | Output | 32 | Memória (Nativo) | Endereço corrente na Dual-Port RAM. |
| `mem_wdata_o` | Output | 32 | Memória (Nativo) | Palavra de 32 bits a ser escrita na RAM (`DIR == 1`). |
| `mem_rdata_i` | Input | 32 | Memória (Nativo) | Palavra de 32 bits lida da RAM (`DIR == 0`). |
| `mem_ready_i` | Input | 1 | Memória (Nativo) | Sinal de conclusão da operação de memória vindo do Árbitro. |
| `m_axi_awaddr` | Output | 32 | AXI4-Lite Master | Endereço de escrita no barramento AXI4-Lite. |
| `m_axi_awprot` | Output | 3 | AXI4-Lite Master | Proteção de acesso (`3'b000`). |
| `m_axi_awvalid` | Output | 1 | AXI4-Lite Master | Endereço de escrita válido. |
| `m_axi_awready` | Input | 1 | AXI4-Lite Master | Escravo pronto para receber endereço de escrita. |
| `m_axi_wdata` | Output | 32 | AXI4-Lite Master | Palavra de 32 bits escrita no barramento AXI4-Lite (`DIR == 0`). |
| `m_axi_wstrb` | Output | 4 | AXI4-Lite Master | Máscara de bytes de escrita (`4'b1111`). |
| `m_axi_wvalid` | Output | 1 | AXI4-Lite Master | Dado de escrita válido. |
| `m_axi_wready` | Input | 1 | AXI4-Lite Master | Escravo pronto para receber dado de escrita. |
| `m_axi_bresp` | Input | 2 | AXI4-Lite Master | Resposta da transação de escrita (`2'b00` = OKAY). |
| `m_axi_bvalid` | Input | 1 | AXI4-Lite Master | Resposta de escrita válida. |
| `m_axi_bready` | Output | 1 | AXI4-Lite Master | DMA pronto para receber resposta de escrita. |
| `m_axi_araddr` | Output | 32 | AXI4-Lite Master | Endereço de leitura no barramento AXI4-Lite. |
| `m_axi_arprot` | Output | 3 | AXI4-Lite Master | Proteção de acesso (`3'b000`). |
| `m_axi_arvalid` | Output | 1 | AXI4-Lite Master | Endereço de leitura válido. |
| `m_axi_arready` | Input | 1 | AXI4-Lite Master | Escravo pronto para receber endereço de leitura. |
| `m_axi_rdata` | Input | 32 | AXI4-Lite Master | Palavra de 32 bits lida do barramento AXI4-Lite (`DIR == 1`). |
| `m_axi_rresp` | Input | 2 | AXI4-Lite Master | Resposta da transação de leitura (`2'b00` = OKAY). |
| `m_axi_rvalid` | Input | 1 | AXI4-Lite Master | Dado de leitura válido. |
| `m_axi_rready` | Output | 1 | AXI4-Lite Master | DMA pronto para receber dado de leitura. |