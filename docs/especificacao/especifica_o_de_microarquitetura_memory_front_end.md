# Especificação de Microarquitetura — Memory Front-End (`memory_front_end`)

## 1. Visão Geral e Funcionalidade

O módulo `memory_front_end` é o subsistema estrutural de interconexão de dados e controle do sistema. Ele encapsula o **Decodificador de Memória (`memory_decoder`)**, o **Árbitro de Barramento (`bus_arbiter`)** e o **Controlador DMA Genérico (`dma_controller`)**, centralizando toda a comunicação entre:

* O **Core RV32I** (acesso a dados na RAM e acesso MMIO aos registradores do Coprocessador);
* A **Dual-Port RAM** de 64 KB (Porta A dedicada ao Core e Porta B dedicada ao DMA);
* O **Coprocessador de Matriz Sistólica** (recebendo configurações MMIO do Core, configurando o DMA e trocando dados das matrizes $A$, $B$ e $C$ via **AXI4-Lite**).

---

## 2. Requisitos Funcionais

* **RF01 — Encapsulamento Estrutural:** Instanciar e interconectar internamente `memory_decoder`, `bus_arbiter` e `dma_controller`, expondo ao nível superior (*Top-Level*) apenas as interfaces externas limpas para Core, Dual-Port RAM e Coprocessador.
* **RF02 — Roteamento de Acessos do Core:** Encaminhar requisições de dados do `core_rv32i` para a Porta A da Dual-Port RAM (`0x0000_0000`–`0x0000_FFFF`) ou para os registradores MMIO do Coprocessador (`0x1000_0000`–`0x1000_00FF`).
* **RF03 — Arbitragem Transparente da RAM:** Conectar a saída de RAM do decodificador e a saída de memória do DMA ao `bus_arbiter`, garantindo resolução automática de escrita concorrente no mesmo endereço com prioridade ao DMA.
* **RF04 — Canal de Configuração Dedicado Coprocessador $\rightarrow$ DMA:** Expor a interface de configuração nativa (`dma_cfg_*`) do `dma_controller` diretamente ao Coprocessador, permitindo que este programe e dispare transferências autônomas sem intervenção do Core.
* **RF05 — Canal de Dados AXI4-Lite DMA $\rightarrow$ Coprocessador:** Expor o barramento **AXI4-Lite Master** (`m_axi_*`) do `dma_controller` diretamente para a interface AXI4-Lite Slave do Coprocessador.
* **RF06 — Propagação de Parâmetros:** Propagar parâmetros de largura de dados (`DATA_WIDTH = 32`), largura de endereço (`ADDR_WIDTH = 32`) e largura de contadores do DMA (`DMA_CNT_WIDTH = 16`).

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos Interno e Interconexões

```text
  [core_rv32i]                                                 [Coprocessador]
       | (core_dmem_*)                                           ^         | (dma_cfg_*)
       v                                                         |         v
+-----------------------------------------------------------------------------------+
|                                 memory_front_end                                  |
|                                                                                   |
|  +------------------+   coproc_cfg_* (0x1000_0000..FF)         |         |        |
|  |   u_decoder      | -----------------------------------------+         |        |
|  | (memory_decoder) |                                                    |        |
|  +--------+---------+                                                    |        |
|           | dec_ram_* (0x0000_0000..FFFF)                                v        |
|           v                                                     +---------------+ |
|  +------------------+   dma_mem_*                               |     u_dma     | |
|  |    u_arbiter     | <---------------------------------------- | (dma_control- | |
|  |  (bus_arbiter)   |                                           |     ler)      | |
|  +---+----------+---+                                           +-------+-------+ |
|      |          |                                                       |         |
+------|----------|-------------------------------------------------------|---------+
       |          |                                                       | (m_axi_*)
       v          v                                                       v
  [Porta A]   [Porta B]                                            [Coprocessador]
  (Core)      (DMA)                                               (AXI4-Lite Slave)
   \             /
    v           v
  [Dual-Port RAM]
```

### 3.2. Fios Internos de Interconexão

1. **`dec_ram_*` (`u_decoder` $\rightarrow$ `u_arbiter`):** Conecta a porta Master 0 do decodificador à entrada `core_*` do árbitro (`dec_ram_req`, `dec_ram_we`, `dec_ram_be[3:0]`, `dec_ram_addr[15:0]`, `dec_ram_wdata[31:0]`, `dec_ram_rdata[31:0]`, `dec_ram_ready`).
2. **`dma_mem_*` (`u_dma` $\rightarrow$ `u_arbiter`):** Conecta a interface nativa de memória do DMA à entrada `dma_*` do árbitro (`dma_mem_req`, `dma_mem_we`, `dma_mem_be[3:0]`, `dma_mem_addr[31:0]`, `dma_mem_wdata[31:0]`, `dma_mem_rdata[31:0]`, `dma_mem_ready`).

---

## 4. Submódulos Presentes

| Instância | Módulo | Especificação de Referência | Função no Front-End |
| :--- | :--- | :--- | :--- |
| `u_decoder` | `memory_decoder` | `especificacao_memory_decoder.md` | Separa acessos do Core entre Dual-Port RAM e MMIO do Coprocessador. |
| `u_arbiter` | `bus_arbiter` | `especificacao_bus_arbiter.md` | Resolve conflitos de escrita concorrente no mesmo endereço entre Core e DMA. |
| `u_dma` | `dma_controller` | `especificacao_dma_controller.md` | Executa transferências autônomas `RAM <-> AXI4-Lite` sob comando do Coprocessador. |

---

## 5. Protocolos Definidos

O `memory_front_end` atua como agregador de três protocolos distintos já especificados nos submódulos:

1. **Protocolo Nativo de Memória (`core_dmem_*`, `coproc_cfg_*`, `dma_cfg_*`):** Barramento síncrono com `req`, `we`, `be[3:0]`, `addr`, `wdata`, `rdata` e `ready`.
2. **Protocolo Nativo Dual-Port RAM (`ram_a_*`, `ram_b_*`):** Sinais diretos de habilitação, *byte-write enable* (`we[3:0]`), endereço de palavra de 14 bits (`[13:0]`) e barramentos de leitura/escrita de 32 bits.
3. **Protocolo AMBA AXI4-Lite Master (`m_axi_*`):** Canais independentes `AW`, `W`, `B`, `AR` e `R` de 32 bits conectando o DMA interno ao Coprocessador externo.

---

## 6. Registradores

O `memory_front_end` não adiciona registradores próprios no nível superior; os únicos registradores internos residem dentro da instância `u_dma` (`CTRL`, `STATUS`, `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `XFER_CNT`), acessíveis exclusivamente pela interface `dma_cfg_*` ligada ao Coprocessador.

---

## 7. Interfaces Definidas (`memory_front_end`)

### Parâmetros de Elaboração
* `ADDR_WIDTH = 32`
* `DATA_WIDTH = 32`
* `RAM_ADDR_WIDTH = 14` (64 KB = $16.384$ palavras de 32 bits)
* `DMA_CNT_WIDTH = 16`

### Portas do Módulo

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `clk_i` | Input | 1 | Sistema | Clock principal do sistema. |
| `rst_n_i` | Input | 1 | Sistema | Reset ativo baixo. |
| `core_dmem_req_i` | Input | 1 | Core RV32I | Requisição de dados vinda do `core_rv32i`. |
| `core_dmem_we_i` | Input | 1 | Core RV32I | Escrita (`1`) ou Leitura (`0`) vinda do Core. |
| `core_dmem_be_i` | Input | 4 | Core RV32I | Máscara de *byte-enable* vinda do Core. |
| `core_dmem_addr_i` | Input | 32 | Core RV32I | Endereço de dados de 32 bits vindo do Core. |
| `core_dmem_wdata_i` | Input | 32 | Core RV32I | Dado de escrita vindo do Core. |
| `core_dmem_rdata_o` | Output | 32 | Core RV32I | Dado de leitura retornado ao Core (RAM ou MMIO). |
| `core_dmem_ready_o` | Output | 1 | Core RV32I | Confirmação de transação retornada ao Core. |
| `addr_err_o` | Output | 1 | Diagnóstico | Indica acesso do Core a endereço não mapeado. |
| `ram_a_en_o` | Output | 1 | Dual-Port RAM (Porta A) | Habilitação da Porta A (Core). |
| `ram_a_we_o` | Output | 4 | Dual-Port RAM (Porta A) | *Byte-write enable* da Porta A. |
| `ram_a_addr_o` | Output | 14 | Dual-Port RAM (Porta A) | Endereço de palavra da Porta A. |
| `ram_a_wdata_o` | Output | 32 | Dual-Port RAM (Porta A) | Dado de escrita da Porta A. |
| `ram_a_rdata_i` | Input | 32 | Dual-Port RAM (Porta A) | Dado de leitura da Porta A. |
| `ram_b_en_o` | Output | 1 | Dual-Port RAM (Porta B) | Habilitação da Porta B (DMA). |
| `ram_b_we_o` | Output | 4 | Dual-Port RAM (Porta B) | *Byte-write enable* da Porta B. |
| `ram_b_addr_o` | Output | 14 | Dual-Port RAM (Porta B) | Endereço de palavra da Porta B. |
| `ram_b_wdata_o` | Output | 32 | Dual-Port RAM (Porta B) | Dado de escrita da Porta B. |
| `ram_b_rdata_i` | Input | 32 | Dual-Port RAM (Porta B) | Dado de leitura da Porta B. |
| `coproc_cfg_req_o` | Output | 1 | Coproc MMIO (Core->Coproc) | Requisição MMIO do Core para o Coprocessador. |
| `coproc_cfg_we_o` | Output | 1 | Coproc MMIO (Core->Coproc) | Escrita (`1`) ou Leitura (`0`) MMIO. |
| `coproc_cfg_be_o` | Output | 4 | Coproc MMIO (Core->Coproc) | Máscara de bytes MMIO. |
| `coproc_cfg_addr_o` | Output | 8 | Coproc MMIO (Core->Coproc) | Offset do registrador MMIO (`0x00`–`0xFF`). |
| `coproc_cfg_wdata_o` | Output | 32 | Coproc MMIO (Core->Coproc) | Dado de configuração enviado pelo Core. |
| `coproc_cfg_rdata_i` | Input | 32 | Coproc MMIO (Core->Coproc) | Dado lido dos registradores do Coprocessador. |
| `coproc_cfg_ready_i` | Input | 1 | Coproc MMIO (Core->Coproc) | Confirmação de acesso MMIO vinda do Coprocessador. |
| `dma_cfg_req_i` | Input | 1 | DMA Config (Coproc->DMA) | Requisição de configuração do DMA vinda do Coprocessador. |
| `dma_cfg_we_i` | Input | 1 | DMA Config (Coproc->DMA) | Escrita (`1`) ou Leitura (`0`) nos registradores do DMA. |
| `dma_cfg_be_i` | Input | 4 | DMA Config (Coproc->DMA) | Máscara de bytes para registradores do DMA. |
| `dma_cfg_addr_i` | Input | 8 | DMA Config (Coproc->DMA) | Offset do registrador interno do DMA (`0x00`–`0x14`). |
| `dma_cfg_wdata_i` | Input | 32 | DMA Config (Coproc->DMA) | Dado de configuração enviado pelo Coprocessador ao DMA. |
| `dma_cfg_rdata_o` | Output | 32 | DMA Config (Coproc->DMA) | Dado de leitura dos registradores do DMA (ex.: `STATUS`). |
| `dma_cfg_ready_o` | Output | 1 | DMA Config (Coproc->DMA) | Confirmação de acesso aos registradores do DMA. |
| `m_axi_awaddr` | Output | 32 | AXI4-Lite Master (DMA->Coproc) | Endereço de escrita AXI4-Lite. |
| `m_axi_awprot` | Output | 3 | AXI4-Lite Master (DMA->Coproc) | Proteção AXI4-Lite (`3'b000`). |
| `m_axi_awvalid` | Output | 1 | AXI4-Lite Master (DMA->Coproc) | Endereço de escrita válido. |
| `m_axi_awready` | Input | 1 | AXI4-Lite Master (DMA->Coproc) | Escravo pronto para endereço de escrita. |
| `m_axi_wdata` | Output | 32 | AXI4-Lite Master (DMA->Coproc) | Dado de escrita AXI4-Lite ($A$ ou $B$). |
| `m_axi_wstrb` | Output | 4 | AXI4-Lite Master (DMA->Coproc) | *Write strobes* (`4'b1111`). |
| `m_axi_wvalid` | Output | 1 | AXI4-Lite Master (DMA->Coproc) | Dado de escrita válido. |
| `m_axi_wready` | Input | 1 | AXI4-Lite Master (DMA->Coproc) | Escravo pronto para dado de escrita. |
| `m_axi_bresp` | Input | 2 | AXI4-Lite Master (DMA->Coproc) | Resposta de escrita AXI4-Lite. |
| `m_axi_bvalid` | Input | 1 | AXI4-Lite Master (DMA->Coproc) | Resposta de escrita válida. |
| `m_axi_bready` | Output | 1 | AXI4-Lite Master (DMA->Coproc) | DMA pronto para resposta de escrita. |
| `m_axi_araddr` | Output | 32 | AXI4-Lite Master (DMA->Coproc) | Endereço de leitura AXI4-Lite. |
| `m_axi_arprot` | Output | 3 | AXI4-Lite Master (DMA->Coproc) | Proteção AXI4-Lite (`3'b000`). |
| `m_axi_arvalid` | Output | 1 | AXI4-Lite Master (DMA->Coproc) | Endereço de leitura válido. |
| `m_axi_arready` | Input | 1 | AXI4-Lite Master (DMA->Coproc) | Escravo pronto para endereço de leitura. |
| `m_axi_rdata` | Input | 32 | AXI4-Lite Master (DMA->Coproc) | Dado de leitura AXI4-Lite ($C$). |
| `m_axi_rresp` | Input | 2 | AXI4-Lite Master (DMA->Coproc) | Resposta de leitura AXI4-Lite. |
| `m_axi_rvalid` | Input | 1 | AXI4-Lite Master (DMA->Coproc) | Dado de leitura válido. |
| `m_axi_rready` | Output | 1 | AXI4-Lite Master (DMA->Coproc) | DMA pronto para dado de leitura. |