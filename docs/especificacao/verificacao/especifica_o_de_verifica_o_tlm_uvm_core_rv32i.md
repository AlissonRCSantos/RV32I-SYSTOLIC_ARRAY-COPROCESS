# Especificação de Verificação TLM+UVM — Processador RISC-V (`core_rv32i_env`)

## 1. Visão Geral e Estratégia de Verificação

O ambiente `core_rv32i_env` verifica de forma isolada o módulo `core_rv32i` (pipeline clássico de 5 estágios `IF/ID/EX/MEM/WB`, arquitetura Harvard, *forwarding*, *hazard control*, extensão `Zicsr`, modo privilegiado *Machine Mode* e interrupção externa `irq_i`).

Como não há memória de instruções (`imem`) instanciada neste testbench, as instruções são geradas por meio de **transações UVM estruturadas (`core_imem_seq_item`)** que sorteiam campos válidos da ISA (formato, `opcode`, `rd`, `rs1`, `rs2`, `funct3`, `funct7`, `imm`, `csr_addr`) e empacotam a palavra de 32 bits entregue ao estágio `IF`. Do lado de dados, reutiliza-se o `core_dmem_agent` em modo *Slave Responder* (com injeção de *stalls* em `dmem_ready_i`). A validação de cada instrução executada ocorre de forma *lockstep* comparando um monitor de *commit/retire* no estágio `WB` contra um **ISS (*Instruction Set Simulator*) em Python integrado via DPI-C**.

> **Nota sobre Nomenclatura de Campos da ISA:**
> Diferentemente de extensões vetoriais (que possuem `funct6`), o conjunto base **RV32I** utiliza **`funct7`** (`instr[31:25]`) em conjunto com **`funct3`** (`instr[14:12]`) para diferenciar operações como `ADD`/`SUB`, `SRL`/`SRA` e `SRLI`/`SRAI`. Os *covergroups* e *constraints* deste documento seguem exatamente essa codificação.

---

## 2. Top-Level do Testbench (`core_rv32i_uvm_tb`)

O módulo `core_rv32i_uvm_tb` é o topo não sintetizável responsável por:
1. Gerar `clk_i` e `rst_n_i`.
2. Instanciar o DUT (`core_rv32i`) e as interfaces virtuais `core_imem_if`, `core_dmem_if` e `core_irq_if`.
3. Acoplar o `core_commit_if` aos sinais internos do estágio `WB` e dos CSRs via diretiva `bind` (protegida por `` `ifndef SYNTHESIS ``), sem alterar as portas externas do DUT.
4. Registrar todas as interfaces no `uvm_config_db` e invocar `run_test()`.

```text
+--------------------------------------------------------------------------------------+
|                             core_rv32i_uvm_tb (module)                               |
|                                                                                      |
|  clk_gen / rst_gen ---> clk_i, rst_n_i                                               |
|                                                                                      |
|  +-----------------+   core_imem_if   +--------------------+   core_dmem_if          |
|  |  core_imem_agt  | <--------------> |                    | -------------->         |
|  | (Slave Reativo  |                  |     core_rv32i     |   +-----------------+   |
|  |  ao PC / PASS   |   core_irq_if    |       (DUT)        |   |  core_dmem_agt  |   |
|  |  no Top)        | ---------------> | (5 est. + Zicsr +  |   | (Slave Responder|   |
|  +-----------------+  (irq_agt ACT)   |  Forward/Hazard)   |   |  64KB + Stalls) |   |
|                                       +---------+----------+   +-----------------+   |
|                                                 | bind (`ifndef SYNTHESIS)           |
|                                                 v core_commit_if                     |
|                                       +--------------------+                         |
|                                       |  core_commit_mon   |                         |
|                                       |  (Estágio WB/CSRs) |                         |
|                                       +--------------------+                         |
|                                                                                      |
|  initial: uvm_config_db::set(interfaces) + run_test();                               |
+--------------------------------------------------------------------------------------+
```

---

## 3. Arquitetura do Ambiente (`core_rv32i_env`)

```text
                       +------------------------------------------------------------+
                       |                 core_rv32i_env (uvm_env)                   |
                       |                                                            |
   +---------------+   |   +-----------------------+     +----------------------+   |
   | core_imem_agt |---+-->| ap_imem               |---->|                      |   |
   | (Slave ACT /  |   |   +-----------------------+     |                      |   |
   |  PASS no Top) |   |                                 | core_rv32i_scoreboard|   |
   +---------------+   |   +-----------------------+     | (ISS Python DPI-C    |   |
   +---------------+   |   | ap_dmem               |---->|  Lockstep WB Check + |   |
   | core_dmem_agt |---+-->+-----------------------+     |  CSR & IRQ Check)    |   |
   | (Slave ACT /  |   |               |                 +----------^-----------+   |
   |  PASS no Top) |   |               v                            |               |
   +---------------+   |   +-----------------------+                |               |
   +---------------+   |   | ap_irq / ap_commit    |----------------+               |
   | core_irq_agt  |---+-->+-----------+-----------+                                |
   | (Master ACT)  |   |               |               +------------------------+   |
   +---------------+   |               +-------------->|  core_rv32i_coverage   |   |
   +---------------+   |                               |  (ISA, funct3/funct7,  |   |
   |core_commit_mon|---+                               |   Hazards, CSRs, IRQ)  |   |
   | (Passivo)     |                                   +------------------------+   |
   +---------------+                                                                |
                       +------------------------------------------------------------+
```

### 3.1. Configuração de Modos Ativo/Passivo e Verbosidade

```systemverilog
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.imem_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.dmem_agt", "is_active", UVM_ACTIVE);
uvm_config_db#(uvm_active_passive_enum)::set(null, "uvm_test_top.env.irq_agt",  "is_active", UVM_ACTIVE);
```

* **No `core_rv32i_env` isolado:** `imem_agt` e `dmem_agt` atuam como escravos reativos em `UVM_ACTIVE`, `irq_agt` atua como mestre de estímulo em `UVM_ACTIVE`, e `core_commit_mon` é sempre passivo.
* **No `soc_top_env`:** os agentes são chaveados para `UVM_PASSIVE` para depuração controlada por verbosidade (`UVM_LOW`/`UVM_MEDIUM`/`UVM_HIGH`).

### 3.2. Comportamento Reativo ao PC do `core_imem_agt`
Como não existe memória de instruções fixa, o driver do `core_imem_agt` monitora `imem_addr_o` (`PC`) a cada requisição:
* **Fluxo sequencial:** entrega a próxima palavra `instr_word` fornecida pela *sequence* (gerada dinamicamente ou proveniente de um bloco de inicialização dirigido).
* **Desvio / Salto (`BRANCH`, `JAL`, `JALR`):** quando `imem_addr_o` muda de forma não sequencial para um alvo válido, o driver passa a indexar um *cache* interno de instruções associativo (`logic [31:0] instr_hist[logic [31:0]]`) se o PC já tiver sido visitado (permitindo laços e reexecuções determinísticas) ou solicita novo item ao *sequencer*.
* **Entrada de Interrupção (`mtvec`):** quando `imem_addr_o` salta para o endereço configurado em `mtvec` (`mtvec_base_r`), o driver aciona automaticamente uma **sub-sequência de ISR** pré-cadastrada (por exemplo: `CSRRW`/`CSRRS` para ler `mcause` e `mepc`, atualização opcional de contador de ISRs e `MRET` `32'h3020_0073`), validando o ciclo completo de entrada, execução da rotina e retorno ao fluxo interrompido.
* **Bolhas / *Stall* de `IF`:** se `imem_en_o == 0` (pipeline congelado por *load-use hazard* ou *stall* de memória no estágio `MEM`), o driver mantém a palavra atual estável sem avançar a fila de instruções.

---

## 4. Modelagem das Transactions e Sequence Items

> **Observação Arquitetural (1 Transação para Instruções + 1 Separada para IRQ):**
> Dividiu-se o estímulo em **duas transações distintas**: `core_imem_seq_item` (exclusiva para compor e entregar instruções de 32 bits) e `core_irq_seq_item` (exclusiva para injetar eventos em `irq_i`). Essa separação permite que interrupções cheguem de forma assíncrona em qualquer ciclo do pipeline (independentemente do tipo de instrução sendo buscada em `IF`) e mantém os *items* compatíveis com reuso passivo no `soc_top_env`.

### 4.1. `core_imem_seq_item` (Composição da Instrução Enviada ao Core)

A transação representa uma instrução RV32I / `Zicsr` / `MRET` enviada pelo `core_imem_agt` em resposta à busca em `imem_addr_o`. Os campos lógicos são randomizados com restrições válidas e empacotados em `instr_word` dentro de `post_randomize()`.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `instr_kind` | `rv32i_kind_e` | `rand` | Enum de alto nível: `ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND`, `ADDI`, `SLTI`, `SLTIU`, `XORI`, `ORI`, `ANDI`, `SLLI`, `SRLI`, `SRAI`, `LB`, `LH`, `LW`, `LBU`, `LHU`, `SB`, `SH`, `SW`, `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`, `LUI`, `AUIPC`, `JAL`, `JALR`, `CSRRW`, `CSRRS`, `CSRRC`, `CSRRWI`, `CSRRSI`, `CSRRCI`, `MRET`, `NOP`. |
| `fmt` | `rv32i_fmt_e` | derivado | Formato da instrução (`FMT_R`, `FMT_I`, `FMT_S`, `FMT_B`, `FMT_U`, `FMT_J`, `FMT_CSR`, `FMT_SYS`). |
| `opcode` | `logic [6:0]` | derivado | Bits `[6:0]` (`0x33`, `0x13`, `0x03`, `0x23`, `0x63`, `0x37`, `0x17`, `0x6F`, `0x67`, `0x73`). |
| `rd` | `logic [4:0]` | `rand` | Registrador destino (`x0`..`x31`). |
| `rs1` | `logic [4:0]` | `rand` | Registrador fonte 1 (`x0`..`x31`) ou `zimm[4:0]` em `CSRRWI`/`CSRRSI`/`CSRRCI`. |
| `rs2` | `logic [4:0]` | `rand` | Registrador fonte 2 (`x0`..`x31`). |
| `funct3` | `logic [2:0]` | derivado | Sub-operação em `[14:12]`. |
| `funct7` | `logic [6:0]` | derivado | Diferenciador em `[31:25]` (`7'h00` ou `7'h20` para `SUB`/`SRA`/`SRAI`). |
| `imm` | `logic signed [31:0]` | `rand` | Imediato (alinhado e limitado conforme o formato I/S/B/U/J). |
| `shamt` | `logic [4:0]` | `rand` | Quantidade de deslocamento para `SLLI`/`SRLI`/`SRAI`. |
| `csr_addr` | `logic [11:0]` | `rand` | Endereço do CSR (`12'h300` `mstatus`, `12'h304` `mie`, `12'h305` `mtvec`, `12'h341` `mepc`, `12'h342` `mcause`, `12'h344` `mip`). |
| `instr_word` | `logic [31:0]` | derivado | Palavra final de 32 bits entregue em `imem_rdata_i` (montada em `post_randomize()`). |
| `pc_obs` | `logic [31:0]` | observado | Endereço `imem_addr_o` capturado no ciclo da entrega. |
| `is_isr_instr` | `bit` | controle | Marca se a instrução pertence à rotina de atendimento de interrupção (`mtvec`). |

**Montagem de `instr_word` em `post_randomize()`:**

```systemverilog
function void post_randomize();
  case (fmt)
    FMT_R:   instr_word = {funct7, rs2, rs1, funct3, rd, opcode};
    FMT_I:   instr_word = (instr_kind inside {SLLI, SRLI, SRAI}) ?
                          {funct7, shamt, rs1, funct3, rd, opcode} :
                          {imm[11:0], rs1, funct3, rd, opcode};
    FMT_S:   instr_word = {imm[11:5], rs2, rs1, funct3, imm[4:0], opcode};
    FMT_B:   instr_word = {imm[12], imm[10:5], rs2, rs1, funct3, imm[4:1], imm[11], opcode};
    FMT_U:   instr_word = {imm[31:12], rd, opcode};
    FMT_J:   instr_word = {imm[20], imm[10:1], imm[11], imm[19:12], rd, opcode};
    FMT_CSR: instr_word = {csr_addr, rs1, funct3, rd, 7'b1110011};
    FMT_SYS: instr_word = 32'h3020_0073; // MRET
    default: instr_word = 32'h0000_0013; // NOP (ADDI x0, x0, 0)
  endcase
endfunction
```

* **Constraints principais:**
  * `c_branch_align`: para `FMT_B`, `imm[1:0] == 2'b00;` e deslocamentos positivos curtos em testes aleatórios (ex.: `imm inside {[8:32]}`), evitando *loops* infinitos e mantendo o fluxo avançando.
  * `c_jal_align`: para `FMT_J`, `imm[1:0] == 2'b00;` e `imm inside {[4:64]};`.
  * `c_csr_valid`: `csr_addr inside {12'h300, 12'h304, 12'h305, 12'h341, 12'h342, 12'h344};`.
  * `c_mem_range`: em *sequences* de `Load/Store`, restringir a soma base+offset à janela válida do `core_dmem_agent` (`0x0000_0000`–`0x0000_FFFF`) e alinhar `LW/SW` em 4 bytes e `LH/LHU/SH` em 2 bytes.
  * `c_hazard_bias` *(habilitada em testes de hazard)*: aumenta a probabilidade de `rs1`/`rs2` da instrução $k$ coincidirem com `rd` da instrução $k-1$ ou $k-2$ (com `rd != 0`), estressando *forwarding* (`EX->EX`, `MEM->EX`) e *load-use stall*.

---

### 4.2. `core_irq_seq_item` (Estímulo e Monitoramento de `irq_i`)

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `irq_assert` | `logic` | `rand` | Nível desejado em `irq_i` (`1` = ativa, `0` = limpa). |
| `hold_cycles` | `int unsigned` | `rand` | Duração mantendo o nível (ex.: pulso curto de 1–2 ciclos vs. sustentação até `MRET`/leitura CSR). |
| `delay_before` | `int unsigned` | `rand` | Ciclos de espera antes da transição, permitindo atingir diferentes estágios do pipeline. |
| `timestamp` | `time` | observado | Instante exato da transição para análise de causalidade no scoreboard. |

---

### 4.3. `core_dmem_seq_item` (Reutilizado do `mfe_env`)
Reutiliza integralmente o `core_dmem_seq_item` (`we`, `addr`, `be`, `wdata`, `rdata`, `stall_cycles`), agora com o `core_dmem_agent` operando em modo *Slave Responder* (retorna palavras de uma RAM comportamental de 64 KB e injeta `stall_cycles` aleatórios em `dmem_ready_i = 0`).

---

### 4.4. `core_commit_seq_item` (Capturado no Estágio `WB` via `bind`)
Representa uma instrução efetivamente aposentada (*retired*) ou uma tomada de interrupção no estágio `WB` do DUT.

| Campo | Tipo | Direção / Rand | Descrição |
| :--- | :--- | :---: | :--- |
| `valid` | `logic` | observado | `1` quando uma instrução real completa no estágio `WB` (exclui bolhas de *stall*/*flush*). |
| `pc` | `logic [31:0]` | observado | PC da instrução aposentada. |
| `instr` | `logic [31:0]` | observado | Palavra de 32 bits executada. |
| `rd_we` | `logic` | observado | Habilitação de escrita no banco de registradores. |
| `rd_addr` | `logic [4:0]` | observado | Índice de `rd`. |
| `rd_wdata` | `logic [31:0]` | observado | Valor gravado em `rd`. |
| `is_mem` | `logic` | observado | Indica instrução de `Load` ou `Store`. |
| `mem_rdata` | `logic [31:0]` | observado | Palavra lida do barramento `dmem` (para alimentação do ISS em instruções de `Load`). |
| `csr_we` / `csr_addr` / `csr_wdata` | `logic` / `[11:0]` / `[31:0]` | observado | Escrita efetiva em CSR, quando houver. |
| `trap_taken` | `logic` | observado | `1` no ciclo em que o core desvia para `mtvec` por `irq_i`. |
| `trap_cause` / `trap_epc` | `logic [31:0]` | observado | Valores de `mcause` e `mepc` salvos na entrada do *trap*. |
| `mret_taken` | `logic` | observado | `1` quando uma instrução `MRET` conclui. |

---

## 5. Monitor de Commit/Retire no Estágio WB e Comparação Lockstep

Em um processador *pipelined* de 5 estágios com *forwarding* e *hazard control*, observar apenas os pinos externos (`imem_*` e `dmem_*`) costuma mascarar erros em instruções aritméticas/lógicas cujos resultados permanecem nos registradores internos sem serem gravados na memória. Para obter visibilidade completa sem poluir a síntese lógica, o ambiente adota um **monitor acoplado via `bind` ao estágio `WB`**.

### 5.1. Interface `core_commit_if` e Acoplamento via `bind`
Os sinais internos do estágio `WB` e do módulo de CSRs são conectados a uma instância passiva da interface `core_commit_if` exclusivamente fora de síntese:

```systemverilog
`ifndef SYNTHESIS
  bind core_rv32i core_commit_if u_commit_if (
    .clk_i      (clk_i),
    .rst_n_i    (rst_n_i),
    .valid_i    (wb_valid_r),       // 1 apenas para instrução real (não bolha/flush)
    .pc_i       (wb_pc_r),
    .instr_i    (wb_instr_r),
    .rd_we_i    (wb_reg_we_r),
    .rd_addr_i  (wb_rd_r),
    .rd_wdata_i (wb_wdata_w),
    .mem_en_i   (wb_is_mem_r),
    .mem_rdata_i(wb_mem_rdata_r),
    .csr_we_i   (wb_csr_we_r),
    .csr_addr_i (wb_csr_addr_r),
    .csr_wdata_i(wb_csr_wdata_r),
    .trap_i     (trap_taken_w),
    .mcause_i   (csr_mcause_r),
    .mepc_i     (csr_mepc_r),
    .mret_i     (wb_mret_w)
  );
`endif
```

*(Os nomes exatos dos sinais internos `_r`/`_w` devem ser mapeados durante a implementação RTL do `core_rv32i` ou expostos por uma pequena estrutura de sinais de `commit` no módulo de WB/CSRs.)*

### 5.2. Fluxo de Filtragem e Sincronização *Lockstep*
1. **Filtragem de Bolhas e *Flushes*:** Em cada borda de subida de `clk_i`, o `core_commit_mon` ignora ciclos em que `valid_i == 0` e `trap_i == 0` (evitando disparar o ISS durante *load-use stalls*, *stalls* de `dmem_ready_i == 0` ou instruções anuladas após desvio tomado).
2. **Ordem de Eventos em `trap_i == 1`:** O scoreboard verifica o evento de *trap* antes da primeira instrução da ISR (em `mtvec`), validando `mcause = 32'h8000_000B` (interrupção externa em *Machine Mode*), `mepc` igual ao PC da próxima instrução não executada, `mstatus.MPIE <= mstatus.MIE` e `mstatus.MIE <= 0`.
3. **Execução *Lockstep* no Scoreboard:** Para cada `core_commit_seq_item` recebido em `ap_commit`, o `core_rv32i_scoreboard`:
   * Compara `item.pc` com o `expected_pc` atual do ISS Python.
   * Chama `dpi_rv32i_step(...)`, enviando `item.instr`, `item.mem_rdata` (em caso de `Load`) e o estado amostrado de `irq_i`.
   * Compara bit a bit `rd_we`, `rd_addr`, `rd_wdata` (garantindo que `x0` nunca seja alterado) e eventual escrita em CSR (`mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mip`).
   * Em paralelo, cruza eventos de `ap_dmem` para confirmar que `Store` (`SB`/`SH`/`SW`) gravou exatamente o endereço, `be` e `wdata` calculados pelo ISS.

> **Observação Arquitetural (Fronteira Exata de Interrupção no Pipeline):**
> Em um pipeline de 5 estágios, o ponto de amostragem de `irq_i` (ex.: `ID`, `EX` ou `MEM`) determina qual instrução ainda completa antes do desvio e qual PC é salvo em `mepc`. O `core_commit_mon` deve registrar a entrada do *trap* no mesmo ciclo em que a instrução anterior ao corte é aposentada (e `mepc` é capturado), ou o scoreboard deve passar o evento `trap_taken` diretamente para `dpi_rv32i_take_irq(item.trap_epc)` dentro da janela válida definida pela microarquitetura — evitando falsos erros de *off-by-one* em `mepc`.

---

## 6. Integração com o Golden Model e Guia de Construção em Python (ISS via DPI-C)

Abaixo está um guia prático para implementar o ISS em Python (`rv32i_ref_model.py`), integrá-lo via wrapper em C (`rv32i_dpi_wrapper.c`) e chamá-lo a partir do `core_rv32i_scoreboard` em SystemVerilog.

### 6.1. Estrutura Recomendada de Arquivos

```text
verif/core_rv32i/ref_model/
├── rv32i_ref_model.py     # ISS RV32I + Zicsr + Machine Mode
├── rv32i_dpi_wrapper.c    # Ponte C (CPython Python.h) <-> DPI-C
└── rv32i_dpi_pkg.sv       # Declarações import "DPI-C" e structs
```

### 6.2. Passo 1 — Helpers de Aritmética 32 Bits e Estado do ISS (`rv32i_ref_model.py`)
Em Python os inteiros têm precisão arbitrária; por isso, **todos** os valores de registradores, PC e somas de endereço precisam ser mascarados para 32 bits (`MASK32`) e convertidos explicitamente para *signed* quando a instrução exigir (`SLT`, `BLT`, `SRA`, extensão de sinal de imediatos e `LB`/`LH`).

```python
MASK32 = 0xFFFFFFFF

def u32(val: int) -> int:
    return val & MASK32

def s32(val: int) -> int:
    val &= MASK32
    return val - 0x100000000 if (val & 0x80000000) else val

def sext(val: int, bits: int) -> int:
    mask = (1 << bits) - 1
    sign = 1 << (bits - 1)
    val &= mask
    return (val ^ sign) - sign

class RV32IModel:
    # Endereços CSR (Machine Mode)
    CSR_MSTATUS = 0x300
    CSR_MIE     = 0x304
    CSR_MTVEC   = 0x305
    CSR_MEPC    = 0x341
    CSR_MCAUSE  = 0x342
    CSR_MIP     = 0x344

    def __init__(self):
        self.reset()

    def reset(self):
        self.pc = 0x00000000
        self.regs = [0] * 32
        self.csrs = {
            self.CSR_MSTATUS: 0x00000000,
            self.CSR_MIE:     0x00000000,
            self.CSR_MTVEC:   0x00000000,
            self.CSR_MEPC:    0x00000000,
            self.CSR_MCAUSE:  0x00000000,
            self.CSR_MIP:     0x00000000,
        }
        self.mem = {}  # Espelho byte-addressable (addr -> byte) para checar Loads/Stores

    def _set_reg(self, rd: int, val: int):
        if rd != 0:  # x0 é sempre zero
            self.regs[rd] = u32(val)
```

### 6.3. Passo 2 — Decodificação de Imediatos e Execução (`step` + `take_irq`)
Separe o método `step(instr, mem_rdata, irq_level)` em funções curtas por `opcode` para facilitar leitura e depuração:

```python
    def _imm_i(self, ins): return sext((ins >> 20) & 0xFFF, 12)
    def _imm_s(self, ins): return sext(((ins >> 25) << 5) | ((ins >> 7) & 0x1F), 12)
    def _imm_b(self, ins):
        raw = (((ins >> 31) & 0x1) << 12) | (((ins >> 7) & 0x1) << 11) \
            | (((ins >> 25) & 0x3F) << 5) | (((ins >> 8) & 0xF) << 1)
        return sext(raw, 13)
    def _imm_u(self, ins): return u32(ins & 0xFFFFF000)
    def _imm_j(self, ins):
        raw = (((ins >> 31) & 0x1) << 20) | (((ins >> 12) & 0xFF) << 12) \
            | (((ins >> 20) & 0x1) << 11) | (((ins >> 21) & 0x3FF) << 1)
        return sext(raw, 21)

    def can_take_irq(self, irq_level: int) -> bool:
        mstatus_mie = (self.csrs[self.CSR_MSTATUS] >> 3) & 1
        mie_meie    = (self.csrs[self.CSR_MIE] >> 11) & 1
        return bool(irq_level and mstatus_mie and mie_meie)

    def take_irq(self, epc: int) -> dict:
        self.csrs[self.CSR_MEPC]   = u32(epc)
        self.csrs[self.CSR_MCAUSE] = 0x8000000B  # Machine External Interrupt
        mstatus = self.csrs[self.CSR_MSTATUS]
        old_mie = (mstatus >> 3) & 1
        mstatus = (mstatus & ~((1 << 7) | (1 << 3))) | (old_mie << 7)  # MPIE=MIE, MIE=0
        self.csrs[self.CSR_MSTATUS] = u32(mstatus)
        self.pc = u32(self.csrs[self.CSR_MTVEC] & ~0x3)
        return {"next_pc": self.pc, "mcause": self.csrs[self.CSR_MCAUSE], "mepc": self.csrs[self.CSR_MEPC]}

    def step(self, instr: int, mem_rdata: int = 0, irq_level: int = 0) -> dict:
        # Atualiza mip.MEIP (bit 11) conforme irq_i
        if irq_level:
            self.csrs[self.CSR_MIP] |= (1 << 11)
        else:
            self.csrs[self.CSR_MIP] &= ~(1 << 11)

        opcode = instr & 0x7F
        rd     = (instr >> 7) & 0x1F
        funct3 = (instr >> 12) & 0x7
        rs1    = (instr >> 15) & 0x1F
        rs2    = (instr >> 20) & 0x1F
        funct7 = (instr >> 25) & 0x7F

        v1, v2 = self.regs[rs1], self.regs[rs2]
        cur_pc = self.pc
        next_pc = u32(cur_pc + 4)
        out = {"exp_pc": cur_pc, "rd_we": 0, "rd_addr": rd, "rd_wdata": 0,
               "mem_we": 0, "mem_addr": 0, "mem_be": 0, "mem_wdata": 0,
               "csr_we": 0, "csr_addr": 0, "csr_wdata": 0}

        if opcode == 0x33:  # R-type
            res = self._exec_r(funct3, funct7, v1, v2)
            self._set_reg(rd, res)
            out.update(rd_we=int(rd != 0), rd_wdata=u32(res))

        elif opcode == 0x13:  # I-type ALU
            res = self._exec_i(funct3, funct7, v1, self._imm_i(instr), rs2)
            self._set_reg(rd, res)
            out.update(rd_we=int(rd != 0), rd_wdata=u32(res))

        elif opcode == 0x03:  # Loads (usa mem_rdata capturado no monitor)
            addr = u32(v1 + self._imm_i(instr))
            byte_off = addr & 0x3
            shifted = u32(mem_rdata) >> (8 * byte_off)
            if funct3 == 0:   res = sext(shifted & 0xFF, 8)     # LB
            elif funct3 == 1: res = sext(shifted & 0xFFFF, 16)  # LH
            elif funct3 == 2: res = u32(mem_rdata)              # LW
            elif funct3 == 4: res = shifted & 0xFF              # LBU
            elif funct3 == 5: res = shifted & 0xFFFF            # LHU
            self._set_reg(rd, res)
            out.update(rd_we=int(rd != 0), rd_wdata=u32(res), mem_addr=addr)

        elif opcode == 0x23:  # Stores (calcula byte-enable e wdata alinhado)
            addr = u32(v1 + self._imm_s(instr))
            byte_off = addr & 0x3
            if funct3 == 0:   be, wd = (1 << byte_off), u32((v2 & 0xFF) << (8 * byte_off))
            elif funct3 == 1: be, wd = (3 << byte_off), u32((v2 & 0xFFFF) << (8 * byte_off))
            elif funct3 == 2: be, wd = 0xF, u32(v2)
            out.update(mem_we=1, mem_addr=addr, mem_be=be, mem_wdata=wd)

        elif opcode == 0x63:  # Branches
            take = {
                0: v1 == v2,              1: v1 != v2,
                4: s32(v1) < s32(v2),     5: s32(v1) >= s32(v2),
                6: v1 < v2,               7: v1 >= v2,
            }[funct3]
            if take:
                next_pc = u32(cur_pc + self._imm_b(instr))

        elif opcode == 0x37:  # LUI
            res = self._imm_u(instr)
            self._set_reg(rd, res)
            out.update(rd_we=int(rd != 0), rd_wdata=res)

        elif opcode == 0x17:  # AUIPC
            res = u32(cur_pc + self._imm_u(instr))
            self._set_reg(rd, res)
            out.update(rd_we=int(rd != 0), rd_wdata=res)

        elif opcode == 0x6F:  # JAL
            self._set_reg(rd, next_pc)
            out.update(rd_we=int(rd != 0), rd_wdata=next_pc)
            next_pc = u32(cur_pc + self._imm_j(instr))

        elif opcode == 0x67:  # JALR
            ret_pc = next_pc
            next_pc = u32((v1 + self._imm_i(instr)) & ~1)  # limpa bit 0
            self._set_reg(rd, ret_pc)
            out.update(rd_we=int(rd != 0), rd_wdata=ret_pc)

        elif opcode == 0x73:  # SYSTEM (Zicsr + MRET)
            if instr == 0x30200073:  # MRET
                mstatus = self.csrs[self.CSR_MSTATUS]
                mpie = (mstatus >> 7) & 1
                mstatus = (mstatus & ~(1 << 3)) | (mpie << 3) | (1 << 7)  # MIE=MPIE, MPIE=1
                self.csrs[self.CSR_MSTATUS] = u32(mstatus)
                next_pc = self.csrs[self.CSR_MEPC]
            else:
                csr_addr = (instr >> 20) & 0xFFF
                src = rs1 if (funct3 & 0x4) else v1  # imediato zimm vs rs1
                old_val = self.csrs.get(csr_addr, 0)
                do_write = True
                if (funct3 & 0x3) == 1:   new_val = src                # CSRRW(I)
                elif (funct3 & 0x3) == 2: new_val, do_write = old_val | src, (rs1 != 0)
                elif (funct3 & 0x3) == 3: new_val, do_write = old_val & ~src, (rs1 != 0)
                if do_write and csr_addr in self.csrs and csr_addr != self.CSR_MIP:
                    self.csrs[csr_addr] = u32(new_val)
                    out.update(csr_we=1, csr_addr=csr_addr, csr_wdata=u32(new_val))
                self._set_reg(rd, old_val)
                out.update(rd_we=int(rd != 0), rd_wdata=u32(old_val))

        self.pc = next_pc
        out["next_pc"] = next_pc
        return out
```

*(Dica de organização: mantenha `_exec_r` e `_exec_i` como métodos auxiliares mapeados por `(funct3, funct7)`, lembrando que `SRA`/`SRAI` usam `u32(s32(v1) >> shamt)` e `SRL`/`SRLI` usam `u32(v1 >> shamt)`.)*

### 6.4. Passo 3 — Ponte DPI-C (`rv32i_dpi_pkg.sv` + `rv32i_dpi_wrapper.c`)
O wrapper em C (`rv32i_dpi_wrapper.c`) inicializa o interpretador CPython uma única vez (`Py_Initialize()`), instancia `RV32IModel()` e expõe funções escalares simples para o SystemVerilog:

```systemverilog
package rv32i_dpi_pkg;
  import "DPI-C" function void dpi_rv32i_reset();
  import "DPI-C" function void dpi_rv32i_step(
    input  int unsigned instr,
    input  int unsigned mem_rdata,
    input  int unsigned irq_level,
    output int unsigned exp_pc,
    output int unsigned next_pc,
    output int unsigned rd_we,
    output int unsigned rd_addr,
    output int unsigned rd_wdata,
    output int unsigned csr_we,
    output int unsigned csr_addr,
    output int unsigned csr_wdata
  );
  import "DPI-C" function void dpi_rv32i_take_irq(
    input  int unsigned epc,
    output int unsigned next_pc,
    output int unsigned exp_mcause,
    output int unsigned exp_mepc
  );
endpackage
```

### 6.5. Dicas Práticas de Validação do Próprio Modelo Python
* **Teste unitário rápido em `pytest` antes de ligar ao UVM:** valide o `RV32IModel` isoladamente contra casos conhecidos de `SUB`, `SLT`/`SLTU`, `SRA`/`SRAI`, `JALR` com bit 0 ímpar, `LB`/`LH` negativos, `CSRRS`/`CSRRC` com `rs1 = x0` (não deve escrever no CSR) e entrada/retorno de `irq_i` (`MRET`).
* **Reuso em `soc_top_env`:** esse mesmo `rv32i_ref_model.py` pode servir de base para depurar execuções de programa no topo quando o `core_commit_mon` estiver ativo em modo passivo.

---

## 7. Plano de Cobertura Funcional (`core_rv32i_coverage`)

A cobertura é coletada diretamente sobre cada instrução aposentada em `ap_commit`, cruzando os campos reais de decodificação da ISA (`opcode`, `funct3`, `funct7`, `csr_addr`), cenários de pipeline (*forwarding* / *hazards*) e interrupções.

| Covergroup | Coverpoint / Cross | Bins / Cenários Obrigatórios | Meta |
| :--- | :--- | :--- | :---: |
| **`cg_isa_groups`** | `cp_opcode` | `OP_R (0x33)`, `OP_I (0x13)`, `OP_LOAD (0x03)`, `OP_STORE (0x23)`, `OP_BRANCH (0x63)`, `OP_LUI (0x37)`, `OP_AUIPC (0x17)`, `OP_JAL (0x6F)`, `OP_JALR (0x67)`, `OP_SYS (0x73)` | 100% |
| | `cp_r_ops` | Todos os pares `(funct3, funct7)`: `ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND` | 100% |
| | `cp_i_alu_ops` | `ADDI`, `SLTI`, `SLTIU`, `XORI`, `ORI`, `ANDI`, `SLLI`, `SRLI`, `SRAI` | 100% |
| | `cp_mem_ops` | `LB`, `LH`, `LW`, `LBU`, `LHU`, `SB`, `SH`, `SW` + offsets de byte `addr[1:0]` $\in \{0, 1, 2, 3\}$ | 100% |
| | `cp_branch_ops` | `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` cruzados com `taken (1)` e `not_taken (0)` | 100% |
| | `cp_csr_ops` | `CSRRW`, `CSRRS`, `CSRRC`, `CSRRWI`, `CSRRSI`, `CSRRCI` e `MRET` | 100% |
| | `cp_csr_addr` | `mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mip` | 100% |
| **`cg_operands`** | `cp_rd_zero` | Instruções de escrita com `rd == x0` (confirmando descarte) e `rd != x0` | 100% |
| | `cp_alu_corners` | `0`, `1`, `-1`, `MAX_POS (0x7FFF_FFFF)`, `MIN_NEG (0x8000_0000)` e `shamt` $\in \{0, 1, 15, 31\}$ | 100% |
| **`cg_hazards`** | `cp_fwd_paths` | Dependência `RAW` em `rs1` e `rs2` a distância de 1 ciclo (`EX->EX`) e 2 ciclos (`MEM->EX`) | 100% |
| | `cp_load_use` | `Load` seguido imediatamente por instrução dependente em `rs1`/`rs2` (forçando bolha) | 100% |
| | `cp_dmem_stall` | `dmem_ready_i == 0` por `1..5` ciclos durante `Load` e durante `Store` | 100% |
| **`cg_irq_zicsr`** | `cp_irq_state` | `irq_i = 1` com `MIE=1 & MEIE=1` (atendida), `MIE=0` (mascarada), `MEIE=0` (mascarada) | 100% |
| | `cp_irq_cycle` | `irq_i` durante instrução ALU, durante `Load`/`Store` (inclusive com *stall*), e logo após `BRANCH`/`JAL` | 100% |

---

## 8. Lista de Testes Planejados

1. **`core_rv32i_sanity_test`:** Sequência dirigida curta inicializando registradores (`ADDI`/`LUI`), somas simples e `SW`/`LW`, validando o fluxo *lockstep* com o ISS Python.
2. **`core_rv32i_isa_directed_test`:** Percorre sistematicamente todas as instruções R, I, S, B, U, J, `Load/Store` (com valores negativos e offsets `0..3` para `LB/LH/LBU/LHU/SB/SH`) e cantos aritméticos (`0`, `-1`, `MAX_POS`, `MIN_NEG`, `shamt = 0/31`).
3. **`core_rv32i_branch_jump_test`:** Testa todos os 6 ramos (`taken`/`not_taken`), `JAL`, `JALR` (incluindo bit 0 ímpar na soma `rs1 + imm`) e *flushes* corretos das instruções que estavam atrás no pipeline.
4. **`core_rv32i_hazard_fwd_test`:** Sequência dirigida com cadeias `RAW` densas (`EX->EX`, `MEM->EX`), *load-use hazards* consecutivos, escrita/leitura em `x0` e *stalls* aleatórios em `dmem_ready_i = 0`.
5. **`core_rv32i_zicsr_test`:** Testa leitura/escrita/set/clear em todos os CSRs (`mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mip`), incluindo `CSRRS`/`CSRRC` com `rs1 = x0` / `zimm = 0` e tentativa de escrita no campo *read-only* `mip.MEIP`.
6. **`core_rv32i_irq_test`:** Configura `mtvec`, `mie.MEIE` e `mstatus.MIE`, injeta `irq_i` via `core_irq_agt` (cenários atendidos e mascarados) em meio a instruções ALU, `Load/Store` com *stall* e saltos, validando `mcause`, `mepc`, execução da ISR reativa e retorno limpo via `MRET`.
7. **`core_rv32i_random_test`:** Regressão *constrained-random* com viés de *hazards*, mistura de instruções RV32I + `Zicsr`, *stalls* de `dmem` e injeções esporádicas de `irq_i`, visando atingir as metas de cobertura funcional no Cadence IMC.
