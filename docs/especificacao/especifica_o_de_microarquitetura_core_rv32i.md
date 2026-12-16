# Especificação de Microarquitetura — Core RV32I

## 1. Visão Geral e Funcionalidade

O módulo `core_rv32i` é um processador RISC-V de 32 bits que implementa o conjunto base de instruções inteiras (**RV32I**) com suporte à extensão **Zicsr** e ao modo privilegiado **Machine Mode (M-Mode)** para tratamento de interrupções.

O núcleo adota uma **arquitetura Harvard** (barramentos independentes para memória de instruções e memória de dados) e um **pipeline clássico de 5 estágios** (*Fetch, Decode, Execute, Memory, Write-Back*) com resolução de conflitos de dados via *forwarding* e unidade dedicada de controle de *hazards*.

No contexto do sistema, o `core_rv32i` atua como mestre de controle: ele executa o firmware responsável por configurar os registradores mapeados em memória (MMIO) através do `memory_front_end`, iniciar a multiplicação matricial no coprocessador e tratar a interrupção de conclusão (ou realizar *polling* no registrador de status).

---

## 2. Requisitos Funcionais

* **RF01 — ISA RV32I Completo:** Suportar todas as instruções do conjunto base inteiro de 32 bits (aritméticas/lógicas tipo R e I, *loads/stores* de byte, *half-word* e *word*, desvios condicionais, saltos incondicionais `JAL`/`JALR`, `LUI`, `AUIPC`).
* **RF02 — Pipeline de 5 Estágios:** Implementar execução sobreposta nos estágios `IF`, `ID`, `EX`, `MEM` e `WB`, separados por registradores de pipeline com suporte a *stall* e *flush*.
* **RF03 — Arquitetura Harvard:** Manter interfaces físicas separadas para busca de instruções (`imem`) e acesso a dados/MMIO (`memory_front_end`).
* **RF04 — Resolução de Hazards de Dados:** Resolver dependências *Read-After-Write* (RAW) via caminhos de *forwarding* (`EX/MEM -> EX` e `MEM/WB -> EX`), inserindo 1 ciclo de bolha (*stall*) automaticamente em casos de *Load-Use Hazard*.
* **RF05 — Resolução de Hazards de Controle:** Descartar (*flush*) instruções especulativas no pipeline quando desvios condicionais forem tomados, saltos incondicionais ocorrerem ou interrupções forem atendidas.
* **RF06 — Extensão Zicsr e Machine Mode:** Suportar instruções de leitura e escrita nos registradores CSR (`MSTATUS`, `MIE`, `MIP`, `MTVEC`, `MCAUSE`, `MEPC`) e retorno de interrupção (`MRET`).
* **RF07 — Tratamento de Interrupção Externa:** Receber sinal de interrupção externa (`irq_i`), salvar o contexto mínimo (`MEPC`, `MCAUSE`, `MSTATUS`), desviar o fluxo de execução para o endereço em `MTVEC` e retornar corretamente via `MRET`.
* **RF08 — Suporte a Stall de Memória:** Congelar todo o pipeline quando o `memory_front_end` sinalizar indisponibilidade (`dmem_ready_i == 0`), garantindo integridade em conflitos de arbitragem com o DMA.

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos do Pipeline

```text
           +-------------------------------------------------------------------+
           |                        hazard_control                             |
           |  (Stall PC/IF_ID, Flush IF_ID/ID_EX, Freeze Global on dmem_ready) |
           +--------+-------------------+-------------------+------------------+
                    |                   |                   |
                    v                   v                   v
 [IMEM] <---> +-----------+       +-----------+       +-----------+       +-----------+       +-----------+
              |    IF     | ====> |    ID     | ====> |    EX     | ====> |    MEM    | ====> |    WB     |
              |  PC / +4  | IF/ID |  Decoder  | ID/EX |    ALU    |EX/MEM |    LSU    |MEM/WB |  WB Mux   |
              |  PC Mux   |       |  RegFile  |       |  Branch   |       | (Align/BE)|       |           |
              +-----------+       |  ImmGen   |       |  Fwd Mux  |       +-----+-----+       +-----+-----+
                    ^             |  CSR Unit |       +-----+-----+             |                   |
                    |             +-----+-----+             ^                   |                   |
                    |                   ^                   |                   v                   |
                    |   (mtvec / mepc)  |     [irq_i] ----> |          [memory_front_end]           |
                    +-------------------+                   |          (RAM Dual-Port / MMIO)       |
                                        |                   |                                       |
                                        |          +--------+---------+                             |
                                        |          |forwarding_control| <---------------------------+
                                        |          +------------------+     (EX/MEM & MEM/WB rd)
                                        +-----------------------------------------------------------+
                                                               (Write-Back para RegFile)
```

### 3.2. Descrição dos Estágios do Pipeline

1. **IF (Instruction Fetch):**
   * Mantém o `PC` (Program Counter), inicializado em `0x0000_0000` no *reset*.
   * Seleciona o próximo `PC` entre: `PC + 4`, alvo de desvio/salto (`branch_target`), endereço de rotina de interrupção (`mtvec`) ou endereço de retorno de interrupção (`mepc`).
   * Busca a instrução de 32 bits na memória de instruções (`imem`).
2. **ID (Instruction Decode):**
   * Decodifica `opcode`, `funct3` e `funct7` gerando os sinais de controle da instrução.
   * Lê os operandos `rs1` e `rs2` do banco de registradores (`reg_file`) e estende o sinal do imediato (`imm_gen`).
   * Executa a leitura/decodificação de acessos CSR via `csr_unit` (para instruções `Zicsr` e `MRET`).
   * O `reg_file` implementa **bypass interno (*write-first*)**: caso o estágio `WB` escreva no mesmo registrador que `ID` está lendo no mesmo ciclo, o valor novo é encaminhado diretamente.
3. **EX (Execute):**
   * Seleciona os operandos da ALU através dos multiplexadores controlados pelo `forwarding_control`.
   * Executa operações lógicas/aritméticas (`alu`) e avalia condições de desvio (`branch_unit`), calculando o endereço alvo (`PC + imm` ou `rs1 + imm`).
   * Caso um desvio condicional seja tomado ou ocorra um `JAL`/`JALR`, sinaliza o `hazard_control` para realizar o *flush* dos registradores `IF/ID` e `ID/EX` (penalidade de 2 ciclos).
4. **MEM (Memory Access):**
   * Comunica-se com o `memory_front_end` para operações de *load* e *store* (tanto na Dual-Port RAM quanto nos registradores MMIO do DMA/Coprocessador).
   * A unidade `lsu` gera as máscaras de *byte-enable* (`dmem_be_o[3:0]`) para `SB`, `SH` e `SW` e realiza o alinhamento e extensão de sinal/zero na leitura para `LB`, `LBU`, `LH`, `LHU` e `LW`.
   * Monitora `dmem_ready_i`: se `0`, requisita *stall* global ao `hazard_control`.
5. **WB (Write-Back):**
   * Seleciona o dado final a ser gravado em `rd` (entre resultado da ALU, dado lido da memória, `PC + 4` para `JAL`/`JALR` ou valor antigo do CSR lido por instruções `Zicsr`).

### 3.3. Fluxo de Interrupção (Machine Mode)

* **Entrada na Interrupção (Trap Entry):** Quando `irq_i == 1`, `mstatus.MIE == 1` e `mie.MEIE == 1`:
  1. `mip.MEIP` reflete a pendência da interrupção.
  2. `mepc` recebe o `PC` da instrução válida mais antiga não concluída (evitando perda ou duplicação de instruções em voo).
  3. `mcause` recebe `0x8000_000B` (bit 31 = `1` indicando interrupção; código `11` = *Machine External Interrupt*).
  4. `mstatus.MPIE <= mstatus.MIE` e `mstatus.MIE <= 0` (desabilita interrupções aninhadas).
  5. Os estágios anteriores são limpos (*flush*) e o `PC` é carregado com `mtvec`.
* **Retorno da Interrupção (`MRET`):**
  1. `mstatus.MIE <= mstatus.MPIE` e `mstatus.MPIE <= 1`.
  2. O `PC` é carregado com `mepc` e o pipeline anterior sofre *flush*.

---

## 4. Submódulos Presentes

| Submódulo | Estágio | Responsabilidade |
| :--- | :---: | :--- |
| `pc_reg` | IF | Registrador do Program Counter com sinais `pc_en` (stall) e `rst_n`. |
| `control_unit` | ID | Decodificador principal de instruções RV32I, `Zicsr` e `MRET`. |
| `reg_file` | ID / WB | Banco de 32 registradores de 32 bits (`x0` fixo em 0), 2 portas de leitura, 1 de escrita com *bypass* interno. |
| `imm_gen` | ID | Gerador e extensor de sinal de imediatos para formatos I, S, B, U, J e Zicsr (`uimm`). |
| `csr_unit` | ID / EX | Implementa o banco de CSRs, lógica de leitura/escrita atômica (`Zicsr`) e máquina de controle de interrupções. |
| `alu` | EX | Unidade Lógica e Aritmética de 32 bits (`ADD`, `SUB`, `AND`, `OR`, `XOR`, `SLT`, `SLTU`, `SLL`, `SRL`, `SRA`). |
| `alu_control` | EX | Decodifica `ALUOp`, `funct3` e `funct7[5]` para o código de operação da `alu`. |
| `branch_unit` | EX | Avalia condições de desvio (`BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`) e calcula `branch_taken`. |
| `lsu` | MEM | Alinhamento de bytes/half-words, geração de `dmem_be_o[3:0]` e extensão de sinal/zero em *loads*. |
| `forwarding_control` | EX | Detecta dependências RAW (`EX/MEM.rd` e `MEM/WB.rd` vs. `ID/EX.rs1`/`rs2`) e controla os muxes da ALU. |
| `hazard_control` | Global | Detecta *Load-Use Hazard* (bolha de 1 ciclo), *flush* de desvios/interrupções e *stall* global por `dmem_ready_i`. |
| `pipe_regs` | Entre estágios | Registradores `IF/ID`, `ID/EX`, `EX/MEM` e `MEM/WB` com entradas independentes de `en` (*stall*) e `clr` (*flush*). |

---

## 5. Protocolos Definidos

### 5.1. Protocolo da Memória de Instruções (IMEM)
* **Tipo:** Leitura simples síncrona/combinacional de 32 bits, alinhada em palavra (`imem_addr_o[1:0] == 2'b00`).
* **Operação:** O core apresenta `imem_addr_o` e `imem_en_o = 1` (mantido em `0` durante *stall* para preservar a instrução atual); a memória retorna `imem_rdata_i` no mesmo ciclo (leitura assíncrona/combinacional) ou no ciclo seguinte (BRAM síncrona — neste caso, `imem_addr_o` recebe o `next_pc` antes do registrador de PC para manter latência de 1 ciclo no estágio IF).

### 5.2. Protocolo da Interface de Dados (`core_rv32i` $\leftrightarrow$ `memory_front_end`)
* **Tipo:** Barramento nativo de memória com controle de fluxo (*request/ready*) e máscara de bytes (*byte-enable*).
* **Escrita (`Store`):** Core ativa `dmem_req_o = 1`, `dmem_we_o = 1`, define `dmem_be_o[3:0]`, `dmem_addr_o` e `dmem_wdata_o`. A transação é concluída na borda de subida do clock em que `dmem_ready_i == 1`.
* **Leitura (`Load`):** Core ativa `dmem_req_o = 1`, `dmem_we_o = 0`, define `dmem_be_o[3:0]` e `dmem_addr_o`. O dado `dmem_rdata_i` é amostrado quando `dmem_ready_i == 1`.
* **Tratamento de Conflito:** Se o árbitro do `memory_front_end` detectar escrita concorrente do Core e do DMA no mesmo endereço e priorizar o DMA, `dmem_ready_i` vai a `0`. O core mantém todos os sinais de requisição estáveis e congela o pipeline até `dmem_ready_i` retornar a `1`.

### 5.3. Protocolo de Interrupção
* **Tipo:** *Level-triggered*, ativo alto (`irq_i == 1`).
* **Limpeza:** O sinal permanece em nível alto enquanto a causa da interrupção estiver pendente no periférico (DMA/Coprocessador). O firmware limpa a interrupção escrevendo `1` no bit `DONE` (W1C) do registrador `STATUS` via MMIO antes de executar `MRET`.

---

## 6. Registradores

### 6.1. Banco de Registradores de Propósito Geral (GPR)
* 32 registradores de 32 bits (`x0` a `x31`).
* `x0` é permanentemente aterrado em `0x0000_0000` (escritas são ignoradas).

### 6.2. Registradores de Controle e Status (CSR — Machine Mode)

| Endereço CSR | Nome | Acesso | Campos Relevantes | Descrição |
| :---: | :--- | :---: | :--- | :--- |
| `0x300` | `mstatus` | R/W | `[3] MIE`, `[7] MPIE` | Habilitação global de interrupções em M-Mode (`MIE`) e valor salvo antes da interrupção (`MPIE`). |
| `0x304` | `mie` | R/W | `[11] MEIE` | Habilita interrupção externa de máquina (*Machine External Interrupt Enable*). |
| `0x305` | `mtvec` | R/W | `[31:2] BASE`, `[1:0] MODE` | Endereço base da rotina de tratamento de interrupção (ISR). `MODE = 2'b00` (Direct). |
| `0x341` | `mepc` | R/W | `[31:2] EPC` | Armazena o `PC` da instrução interrompida para retorno via `MRET`. |
| `0x342` | `mcause` | R/W | `[31] INT`, `[30:0] CODE` | Indica a causa da interrupção (`0x8000_000B` para interrupção externa). |
| `0x344` | `mip` | R/O | `[11] MEIP` | Indica interrupção externa pendente (*Machine External Interrupt Pending*, espelha `irq_i`). |

### 6.3. Instruções Zicsr e Sistema Suportadas
Na especificação RISC-V, as instruções `Zicsr` realizam operações atômicas de leitura e escrita simultâneas (lê-se o valor antigo para `rd` e escreve-se o novo valor a partir de `rs1` ou `uimm`):

| Mnemonic | `funct3` | Operação | Uso Típico |
| :--- | :---: | :--- | :--- |
| `CSRRW` | `001` | `rd = CSR; CSR = rs1` | Escrita completa em CSR (com `rd = x0` para apenas escrever). |
| `CSRRS` | `010` | `rd = CSR; CSR = CSR \| rs1` | Leitura de CSR (com `rs1 = x0`) ou *set* de bits (ex: habilitar `MIE`). |
| `CSRRWI` | `101` | `rd = CSR; CSR = zext(uimm)` | Escrita imediata de 5 bits em CSR. |
| `CSRRSI` | `110` | `rd = CSR; CSR = CSR \| zext(uimm)` | *Set* imediato de bits (ou leitura com `uimm = 0`). |
| `MRET` | `000` | `PC = mepc; mstatus.MIE = MPIE` | Retorno da rotina de tratamento de interrupção (`funct12 = 0x302`). |

---

## 7. Interfaces Definidas (`core_rv32i`)

| Sinal | Direção | Largura | Grupo | Descrição |
| :--- | :---: | :---: | :--- | :--- |
| `clk_i` | Input | 1 | Sistema | Clock principal do sistema (borda de subida). |
| `rst_n_i` | Input | 1 | Sistema | Reset síncrono/assíncrono ativo baixo. |
| `imem_en_o` | Output | 1 | IMEM | Habilita leitura na memória de instruções. |
| `imem_addr_o` | Output | 32 | IMEM | Endereço da instrução (alinhado em 4 bytes). |
| `imem_rdata_i` | Input | 32 | IMEM | Instrução de 32 bits retornada pela IMEM. |
| `dmem_req_o` | Output | 1 | Data / Front-End | Requisição válida de leitura ou escrita para o `memory_front_end`. |
| `dmem_we_o` | Output | 1 | Data / Front-End | Tipo de acesso (`1` = Escrita, `0` = Leitura). |
| `dmem_be_o` | Output | 4 | Data / Front-End | Máscara de *byte-enable* (`be[0]` = byte 0 / LSB até `be[3]` = byte 3 / MSB). |
| `dmem_addr_o` | Output | 32 | Data / Front-End | Endereço de dados (RAM ou MMIO). |
| `dmem_wdata_o` | Output | 32 | Data / Front-End | Dado de 32 bits a ser escrito (já alinhado pelo `lsu`). |
| `dmem_rdata_i` | Input | 32 | Data / Front-End | Dado de 32 bits lido da RAM ou de registradores MMIO. |
| `dmem_ready_i` | Input | 1 | Data / Front-End | Indica conclusão do acesso (`0` congela o pipeline). |
| `irq_i` | Input | 1 | Interrupção | Sinal de interrupção externa vindo do DMA/Coprocessador (ativo alto). |