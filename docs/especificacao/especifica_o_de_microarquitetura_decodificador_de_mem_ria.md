# Especificação de Microarquitetura — Decodificador de Memória (`memory_decoder`)

## 1. Visão Geral e Funcionalidade

O módulo `memory_decoder` é um bloco lógico puramente combinacional responsável por decodificar o endereço de dados emitido pelo `core_rv32i` durante o estágio `MEM` e rotear a transação para o destino correto no mapa de endereços do sistema:

1. **Dual-Port RAM (Memória de Dados — 64 KB):** Faixa `0x0000_0000` a `0x0000_FFFF`, roteada para a Porta A do `bus_arbiter`.
2. **Registradores MMIO do Coprocessador (256 B):** Faixa `0x1000_0000` a `0x1000_00FF`, roteada para a interface de configuração do Coprocessador de Matriz Sistólica.
3. **Espaço Reservado / Não Mapeado:** Qualquer outro endereço de 32 bits é ignorado de forma segura sem travar o processador.

Por ser inteiramente combinacional, o `memory_decoder` não adiciona ciclos extras de latência ao caminho crítico de acesso a dados do `core_rv32i`.

---

## 2. Requisitos Funcionais

* **RF01 — Decodificação Combinacional de Zero Latência:** Selecionar o barramento de destino (`RAM` ou `Coprocessador`) no mesmo ciclo de clock em que `dmem_req_i == 1`, repassando imediatamente os sinais de resposta (`rdata` e `ready`) de volta ao processador.
* **RF02 — Isolamento de Requisições:** Garantir que apenas um destino receba o sinal `req = 1` por vez, mantendo `ram_req_o = 0` quando o acesso for MMIO e `coproc_req_o = 0` quando o acesso for à RAM.
* **RF03 — Truncamento de Endereço Local:** Repassar apenas os bits significativos locais para cada escravo:
  * 16 bits (`dmem_addr_i[15:0]`) para a Dual-Port RAM de 64 KB.
  * 8 bits (`dmem_addr_i[7:0]`) para o banco de registradores MMIO do Coprocessador.
* **RF04 — Proteção contra Deadlock em Endereços Inválidos:** Caso o `core_rv32i` emita uma requisição para um endereço fora das faixas válidas, o decodificador deve manter `ram_req_o = 0` e `coproc_req_o = 0`, retornar `dmem_rdata_o = 32'h0000_0000`, ativar `dmem_ready_o = 1` (evitando *stall* infinito do pipeline) e sinalizar `addr_err_o = 1`.
* **RF05 — Repouso Seguro (`dmem_req_i == 0`):** Quando não houver requisição ativa do processador, desativar ambos os sinais `ram_req_o` e `coproc_req_o` e manter `dmem_ready_o = 1`.

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos Interno

```text
                       +---------------------------------------+
                       |            memory_decoder             |
                       |                                       |
                       |   +-------------------------------+   |
  dmem_addr_i[31:0] ---+-> |     Comparador de Faixas      |   |
                       |   |  sel_ram    = [31:16] == 0x0000|   |
                       |   |  sel_coproc = [31:8]  == 0x100000| |
                       |   +-------+---------------+-------+   |
                       |           |               |           |
                       |           v               v           |
  dmem_req_i ----------+---> (AND sel_ram)   (AND sel_coproc)  |
                       |           |               |           |
                       |           v               v           |
                       |     ram_req_o       coproc_req_o      |
                       |                                       |
  ram_rdata_i ---------+---\                                   |
  coproc_rdata_i ------+----+---> [ Mux 3:1 ] ---> dmem_rdata_o|
  32'h0000_0000 -------+---/                                   |
                       |                                       |
  ram_ready_i ---------+---\                                   |
  coproc_ready_i ------+----+---> [ Mux 3:1 ] ---> dmem_ready_o|
  1'b1 ----------------+---/                                   |
                       +---------------------------------------+
```

### 3.2. Lógica de Decodificação

```verilog
wire sel_ram    = (dmem_addr_i[31:16] == 16'h0000);
wire sel_coproc = (dmem_addr_i[31:8]  == 24'h1000_00);
wire sel_err    = dmem_req_i && !sel_ram && !sel_coproc;
```

* **Direcionamento de Requisição:**
  * `ram_req_o    = dmem_req_i && sel_ram;`
  * `coproc_req_o = dmem_req_i && sel_coproc;`
* **Multiplexação de Retorno:**
  * Se `!dmem_req_i`: `dmem_rdata_o = 32'h0`, `dmem_ready_o = 1'b1`.
  * Se `sel_ram`: `dmem_rdata_o = ram_rdata_i`, `dmem_ready_o = ram_ready_i`.
  * Se `sel_coproc`: `dmem_rdata_o = coproc_rdata_i`, `dmem_ready_o = coproc_ready_i`.
  * Caso contrário (`sel_err`): `dmem_rdata_o = 32'h0`, `dmem_ready_o = 1'b1`, `addr_err_o = 1'b1`.

---

## 4. Submódulos Presentes

Por se tratar de uma lógica combinacional enxuta de decodificação de endereços e multiplexação de sinais, o `memory_decoder` é implementado como um **módulo plano (sem submódulos hierárquicos)**, facilitando a otimização de *timing* pela ferramenta de síntese.

---

## 5. Protocolos Definidos

### 5.1. Mapa de Endereços Decodificado

| Faixa de Endereços | Tamanho | Máscara de Decodificação | Destino |
| :--- | :---: | :---: | :--- |
| `0x0000_0000` – `0x0000_FFFF` | 64 KB | `addr[31:16] == 16'h0000` | Dual-Port RAM (via `bus_arbiter`) |
| `0x1000_0000` – `0x1000_00FF` | 256 B | `addr[31:8] == 24'h100000` | Coprocessador (Registradores MMIO) |
| Demais endereços | — | *Default* | Não mapeado (`addr_err_o = 1`) |

### 5.2. Protocolo de Barramento Nativo (Pass-Through)
O decodificador preserva integralmente a semântica do protocolo nativo (`req`, `we`, `be`, `addr`, `wdata`, `rdata`, `ready`). Quando `dmem_ready_o == 0` (por exemplo, durante um *stall* gerado pelo `bus_arbiter` em conflito de escrita), o `core_rv32i` mantém `dmem_req_o` e `dmem_addr_o` estáveis, garantindo que a seleção do decodificador permaneça inalterada até a conclusão da transação.

---

## 6. Registradores

O módulo `memory_decoder` é puramente combinacional e **não possui registradores internos** mapeados em memória ou de estado.

---

## 7. Interfaces Definidas (`memory_decoder`)

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `dmem_req_i` | Input | 1 | Core (Slave) | Requisição de acesso vinda do `core_rv32i`. |
| `dmem_we_i` | Input | 1 | Core (Slave) | Tipo de acesso (`1` = Escrita, `0` = Leitura). |
| `dmem_be_i` | Input | 4 | Core (Slave) | Máscara de *byte-enable* vinda do Core. |
| `dmem_addr_i` | Input | 32 | Core (Slave) | Endereço completo de 32 bits emitido pelo Core. |
| `dmem_wdata_i` | Input | 32 | Core (Slave) | Dado de escrita de 32 bits vindo do Core. |
| `dmem_rdata_o` | Output | 32 | Core (Slave) | Dado de leitura multiplexado retornado ao Core. |
| `dmem_ready_o` | Output | 1 | Core (Slave) | Sinal de conclusão multiplexado retornado ao Core. |
| `ram_req_o` | Output | 1 | RAM / Árbitro (Master 0) | Requisição ativa quando o endereço pertence à faixa da RAM. |
| `ram_we_o` | Output | 1 | RAM / Árbitro (Master 0) | Repasse de `dmem_we_i` para o Árbitro. |
| `ram_be_o` | Output | 4 | RAM / Árbitro (Master 0) | Repasse de `dmem_be_i` para o Árbitro. |
| `ram_addr_o` | Output | 16 | RAM / Árbitro (Master 0) | Endereço local de 16 bits (`dmem_addr_i[15:0]`) na RAM de 64 KB. |
| `ram_wdata_o` | Output | 32 | RAM / Árbitro (Master 0) | Repasse de `dmem_wdata_i` para o Árbitro. |
| `ram_rdata_i` | Input | 32 | RAM / Árbitro (Master 0) | Dado lido da Porta A da Dual-Port RAM. |
| `ram_ready_i` | Input | 1 | RAM / Árbitro (Master 0) | Sinal `core_ready_o` vindo do `bus_arbiter`. |
| `coproc_req_o` | Output | 1 | Coprocessador (Master 1) | Requisição ativa quando o endereço pertence à faixa MMIO (`0x1000_00xx`). |
| `coproc_we_o` | Output | 1 | Coprocessador (Master 1) | Repasse de `dmem_we_i` para o Coprocessador. |
| `coproc_be_o` | Output | 4 | Coprocessador (Master 1) | Repasse de `dmem_be_i` para o Coprocessador. |
| `coproc_addr_o` | Output | 8 | Coprocessador (Master 1) | Offset de 8 bits (`dmem_addr_i[7:0]`) do registrador MMIO. |
| `coproc_wdata_o` | Output | 32 | Coprocessador (Master 1) | Repasse de `dmem_wdata_i` para o Coprocessador. |
| `coproc_rdata_i` | Input | 32 | Coprocessador (Master 1) | Dado lido dos registradores MMIO do Coprocessador. |
| `coproc_ready_i` | Input | 1 | Coprocessador (Master 1) | Confirmação de conclusão vinda do Coprocessador. |
| `addr_err_o` | Output | 1 | Diagnóstico | Pulso/nível alto indicando tentativa de acesso a endereço fora do mapa. |