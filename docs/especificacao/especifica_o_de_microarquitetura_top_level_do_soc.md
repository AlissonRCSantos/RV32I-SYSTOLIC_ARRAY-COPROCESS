# Especificação de Microarquitetura — Top-Level do SoC (`soc_top`)

## 1. Visão Geral e Funcionalidade

O módulo `soc_top` é o nível hierárquico superior (*top-level*) do System-on-Chip, responsável por instanciar, parametrizar e interconectar todos os subsistemas digitais do projeto: o processador `core_rv32i`, a memória de instruções (`imem`), o subsistema de memória e DMA (`memory_front_end`), a memória de dados compartilhada (`dual_port_ram`) e o acelerador `systolic_coprocessor`.

O SoC opera de forma completamente autônoma após o *reset*, expondo externamente apenas os sinais de clock (`clk_i`) e reset (`rst_n_i`). Em ambiente de simulação, tanto o firmware (em `imem`) quanto as matrizes de entrada $A$ e $B$ (em `dual_port_ram`) são carregados por meio da diretiva `$readmemh`, e a matriz resultante $C$ é verificada diretamente na memória de dados pelo ambiente UVM.

---

## 2. Requisitos Funcionais

* **RF01 — Integração Completa do SoC:** Interconectar sem lógica adicional de controle (*glue-logic free*) o `core_rv32i`, `imem`, `memory_front_end`, `dual_port_ram` e `systolic_coprocessor`, respeitando integralmente os protocolos e larguras definidas nas especificações individuais.
* **RF02 — Propagação Centralizada de Parâmetros:** Expor no `soc_top` os parâmetros de síntese (`ARRAY_SIZE`, `ROUND_MODE`, `SHIFT_BITS`, `IMEM_WORDS`, `DMEM_WORDS`) e propagá-los para os submódulos, permitindo sintetizar e comparar pelo menos três configurações distintas da malha sistólica ($2 \times 2$, $4 \times 4$ e $8 \times 8$) sem alterar o código RTL interno.
* **RF03 — Arquitetura Harvard Integrada:** Conectar a interface de busca de instruções do `core_rv32i` exclusivamente à `imem` e a interface de dados ao `memory_front_end`.
* **RF04 — Mapa de Memória Global Único:** Garantir o endereçamento unificado do espaço de dados (`0x0000_0000`–`0x0000_FFFF` para `dual_port_ram` e `0x1000_0000`–`0x1000_00FF` para registradores MMIO do `systolic_coprocessor`).
* **RF05 — Encaminhamento de Interrupção:** Conectar diretamente a saída `irq_o` do `systolic_coprocessor` à entrada `irq_i` do `core_rv32i`, disparada somente após o DMA concluir a gravação da matriz $C$ na `dual_port_ram`.
* **RF06 — Inicialização de Memórias para Simulação:** Suportar inicialização da `imem` e da `dual_port_ram` via `$readmemh` com arquivos configuráveis por parâmetro (`IMEM_INIT_FILE` e `DMEM_INIT_FILE`), protegidos por diretivas de compilação condicional para síntese lógica.
* **RF07 — Interface Externa Mínima:** Expor exclusivamente `clk_i` e `rst_n_i` nos pinos externos do `soc_top`.

---

## 3. Proposta de Microarquitetura

### 3.1. Diagrama de Blocos do Top-Level (`soc_top`)

```text
  clk_i ---+--------------------------------------------------------------------+
  rst_n_i -+--------------------------------------------------------------------+
           |                                                                    |
           v                                                                    v
  +-----------------+        imem_*_w         +-------------------+      +-------------------+
  |      imem       | <---------------------> |    core_rv32i     |      |                   |
  | (Instruções,    |                         | (Pipeline 5 est.  | <--- |  systolic_        |
  |  $readmemh)     |                         |  RV32I + Zicsr)   | irq_w|  coprocessor      |
  +-----------------+                         +---------+---------+      |  (NxN MAC,        |
                                                        |                |   Output-Stat.,   |
                                                    dmem_*_w             |   Skew + OutBuf)  |
                                                        |                +----+----+----+----+
                                                        v                     ^    |    ^
                                              +-------------------+ coproc_   |    |    |
                                              | memory_front_end  | cfg_*_w --+    |    |
                                              |  - memory_decoder |                |    |
                                              |  - bus_arbiter    | dma_cfg_*_w <--+    |
                                              |  - dma_controller |                     |
                                              +----+---------+----+ axi_*_w (AXI4-Lite)-+
                                                   |         |
                                       ram_porta_*_w         ram_portb_*_w
                                           (Core)                (DMA)
                                                   |         |
                                                   v         v
                                              +-------------------+
                                              |   dual_port_ram   |
                                              | (64 KB / 16K x 32b|
                                              |  $readmemh)       |
                                              +-------------------+
```

### 3.2. Fluxo de Execução Integrado do Sistema

1. **Inicialização (Simulação):** No tempo $t = 0$, `u_imem` carrega o binário do firmware (`.hex`) e `u_dmem` carrega as matrizes $A$ e $B$ nos endereços esperados.
2. **Configuração pelo Firmware:** Após `rst_n_i` subir para `1`, o `u_core` inicia em `PC = 0x0000_0000`, habilita interrupções nos CSRs (`mtvec`, `mie.MEIE`, `mstatus.MIE`) e escreve `ADDR_A`, `ADDR_B`, `ADDR_C` e `CTRL` (`START = 1`, `IRQ_EN = 1`) na faixa MMIO `0x1000_0000` (roteados pelo `memory_decoder` dentro de `u_mem_fe` até `u_coproc`).
3. **Execução Autônoma:** O `u_coproc` assume o controle, programa o `dma_controller` interno ao `u_mem_fe` via `dma_cfg_*_w`, recebe $A$ e $B$ via `axi_*_w` (AXI4-Lite), executa a multiplicação na malha sistólica com *skewing*, drena $C$ para o buffer de saída e comanda o DMA para gravar $C$ na Porta B da `u_dmem`. Enquanto isso, caso o `u_core` tente escrever no mesmo endereço que o DMA na Porta A, o `bus_arbiter` garante prioridade ao DMA e aplica *stall* ao `u_core`.
4. **Conclusão e Interrupção:** Finalizada a escrita de $C$ na `u_dmem`, o `u_coproc` seta `STATUS.DONE = 1` e ativa `irq_w = 1`. O `u_core` desvia para a ISR em `mtvec`, limpa `STATUS.DONE` (W1C) e retorna via `MRET`.

---

## 4. Submódulos Presentes

| Instância | Módulo | Papel no `soc_top` |
| :--- | :--- | :--- |
| `u_core` | `core_rv32i` | Processador RISC-V RV32I + Zicsr (pipeline de 5 estágios) mestre de controle. |
| `u_imem` | `imem` | Memória de instruções somente leitura (ROM/RAM inicializada via `$readmemh`). |
| `u_mem_fe` | `memory_front_end` | Encapsula `memory_decoder`, `bus_arbiter` e `dma_controller` genérico. |
| `u_dmem` | `dual_port_ram` | Memória RAM *True Dual-Port* de 64 KB (16.384 palavras de 32 bits): Porta A (Core) e Porta B (DMA). |
| `u_coproc` | `systolic_coprocessor` | Acelerador matricial parametrizável (`ARRAY_SIZE` $\times$ `ARRAY_SIZE`), mestre de configuração do DMA e escravo AXI4-Lite. |

---

## 5. Protocolos e Mapa de Memória Consolidado

### 5.1. Fios Internos e Protocolos entre Instâncias

| Conexão | Protocolo | Prefixo de Fios Internos |
| :--- | :--- | :--- |
| `u_core` $\leftrightarrow$ `u_imem` | Leitura nativa de instrução (32 bits, alinhada em 4 B) | `imem_*_w` |
| `u_core` $\leftrightarrow$ `u_mem_fe` | Barramento nativo de dados (`req/we/be/addr/wdata/rdata/ready`) | `core_dmem_*_w` |
| `u_mem_fe` $\leftrightarrow$ `u_dmem` (Porta A) | Interface nativa de RAM (*byte-enable*, dedicada ao Core) | `ram_porta_*_w` |
| `u_mem_fe` $\leftrightarrow$ `u_dmem` (Porta B) | Interface nativa de RAM (*byte-enable*, dedicada ao DMA) | `ram_portb_*_w` |
| `u_mem_fe` $\leftrightarrow$ `u_coproc` (MMIO) | Barramento nativo de registradores (Core $\rightarrow$ Coprocessador) | `coproc_cfg_*_w` |
| `u_coproc` $\leftrightarrow$ `u_mem_fe` (DMA Cfg) | Barramento nativo de registradores (Coprocessador $\rightarrow$ DMA) | `dma_cfg_*_w` |
| `u_mem_fe` $\leftrightarrow$ `u_coproc` (Dados) | **AMBA AXI4-Lite** (DMA Master $\rightarrow$ Coprocessador Slave) | `axi_*_w` |
| `u_coproc` $\rightarrow$ `u_core` | Interrupção externa *level-triggered*, ativa alto | `irq_w` |

### 5.2. Mapa Global de Endereços

| Espaço | Faixa de Endereços | Tamanho | Módulo Alvo |
| :--- | :--- | :--- | :--- |
| Instruções (Harvard) | `0x0000_0000` – `0x0000_3FFF` (padrão 16 KB) | `IMEM_WORDS` $\times$ 4 B | `u_imem` |
| Dados — RAM | `0x0000_0000` – `0x0000_FFFF` | 64 KB ($16.384 \times 32\text{ b}$) | `u_dmem` |
| Dados — MMIO Core | `0x1000_0000` – `0x1000_00FF` | 256 B | `u_coproc` (`coproc_regs`) |
| Barramento AXI4-Lite | `0x2000_0000` – `0x2000_0008` | 3 portas de 32 bits | `u_coproc` (`IN_A`, `IN_B`, `OUT_C`) |

---

## 6. Registradores

O módulo `soc_top` é puramente estrutural e **não possui registradores próprios**. Todos os registradores visíveis por software ou hardware residem nos submódulos:
* **CSRs (`mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mip`):** internos ao `u_core`.
* **MMIO do Coprocessador (`CTRL`, `STATUS`, `ADDR_A`, `ADDR_B`, `ADDR_C`, `DIM_M`, `DIM_N`, `DIM_K`):** internos ao `u_coproc` (base `0x1000_0000`).
* **Configuração do DMA Genérico (`CTRL`, `STATUS`, `MEM_ADDR`, `AXI_ADDR`, `XFER_LEN`, `XFER_CNT`):** internos ao `dma_controller` dentro de `u_mem_fe`.

---

## 7. Interfaces Definidas (`soc_top`)

### 7.1. Parâmetros de Elaboração

| Parâmetro | Valor Padrão | Descrição |
| :--- | :---: | :--- |
| `ARRAY_SIZE` | `4` | Dimensão $N \times N$ da malha sistólica (`2`, `4` ou `8`; máximo `8`). |
| `ROUND_MODE` | `1'b0` | Redução do acumulador na síntese (`0` = Truncamento; `1` = Arredondamento). |
| `SHIFT_BITS` | `0` | Deslocamento à direita na saída da malha sistólica (`0` para `INT32` puro). |
| `DATA_WIDTH` | `32` | Largura do barramento de dados e palavras de memória. |
| `ADDR_WIDTH` | `32` | Largura dos endereços do sistema. |
| `IMEM_WORDS` | `4096` | Profundidade da memória de instruções em palavras de 32 bits (16 KB). |
| `DMEM_WORDS` | `16384` | Profundidade da `dual_port_ram` em palavras de 32 bits (64 KB). |
| `IMEM_INIT_FILE` | `""` | Caminho do arquivo `.hex` para inicializar `u_imem` via `$readmemh`. |
| `DMEM_INIT_FILE` | `""` | Caminho do arquivo `.hex` para inicializar `u_dmem` via `$readmemh`. |

### 7.2. Portas Externas do Módulo

| Sinal | Direção | Largura | Descrição |
| :--- | :---: | :---: | :--- |
| `clk_i` | Input | 1 | Clock principal do SoC (borda de subida). |
| `rst_n_i` | Input | 1 | Reset global ativo baixo. |

---

## 8. Diretrizes de Implementação para Simulação e Síntese Lógica (Cadence Genus)

### 8.1. Proteção de `$readmemh` com `` `ifndef SYNTHESIS ``

O **Cadence Genus** define automaticamente a macro `SYNTHESIS` durante a leitura do RTL (`read_hdl`). Para garantir que os blocos `initial` com `$readmemh` sejam executados na simulação (Xcelium / Icarus Verilog) e ignorados sem erro na síntese lógica, recomenda-se a seguinte estrutura nos módulos `imem` e `dual_port_ram`:

```systemverilog
// Exemplo para dual_port_ram (e estrutura análoga para imem)
reg [DATA_WIDTH-1:0] mem_r [0:MEM_WORDS-1];

`ifndef SYNTHESIS
    integer idx;
    initial begin
        // Inicializa com zeros para evitar propagação de 'X' em simulação
        for (idx = 0; idx < MEM_WORDS; idx = idx + 1) begin
            mem_r[idx] = {DATA_WIDTH{1'b0}};
        end
        // Carrega o arquivo .hex se informado via parâmetro
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem_r);
        end
    end
`endif
```

> **Dica para Verificação:** Caso deseje controlar explicitamente via linha de comando do simulador (`+define+SIMULATION`), pode-se usar `` `if defined(SIMULATION) && !defined(SYNTHESIS) ``. O uso de `` `ifndef SYNTHESIS `` já funciona nativamente tanto no Genus quanto no Xcelium/Icarus sem flags extras.

### 8.2. Prevenção de Remoção de Lógica (*Dead Logic Elimination*) no Cadence Genus

Como o `soc_top` possui apenas pinos de entrada (`clk_i` e `rst_n_i`) e **nenhum pino de saída primário**, o Cadence Genus, por padrão, identifica que nenhum registrador ou célula combinacional dirige uma saída observável e remove praticamente toda a lógica do circuito durante as etapas de `elaborate` / `syn_generic` / `syn_map`.

Para evitar a remoção da lógica e obter relatórios fidedignos de **área**, **células** e **frequência máxima ($F_{\text{max}}$)** para as 3 configurações de `ARRAY_SIZE`, adote no script TCL do Genus (Common UI / Stylus):

1. **Preservar registradores e lógica sem carga (*unloaded*) antes de `elaborate`:**
   ```tcl
   set_db hdl_preserve_unused_registers true
   set_db delete_unloaded_seqs false
   set_db optimize_constant_0_flops false
   set_db optimize_constant_1_flops false
   ```
2. **Preservar a hierarquia das instâncias principais após `elaborate` (para extrair área detalhada por módulo — Core, DMA, Coprocessador):**
   ```tcl
   set_db [get_db hinsts u_core]   .ungroup_ok false
   set_db [get_db hinsts u_mem_fe] .ungroup_ok false
   set_db [get_db hinsts u_coproc] .ungroup_ok false
   set_db [get_db designs soc_top] .boundary_opto false
   ```
   *(Opcionalmente, para impedir remoção de qualquer submódulo específico, pode-se aplicar `set_db [get_db hinsts u_coproc] .preserve true` — sabendo que `preserve true` também trava otimizações internas de área/timing naquela instância, então prefira `delete_unloaded_seqs false` + `ungroup_ok false` para permitir otimização normal de síntese sem apagar o design).*
3. **Atenção ao tamanho das memórias (`u_imem` e `u_dmem`) no Genus:**
   * Sintetizar 64 KB ($16.384 \times 32\text{ bits} = 524.288$ flip-flops) diretamente em *standard cells* no Genus gera tempo de síntese elevado e domina 99% da área do relatório, mascarando a comparação entre `ARRAY_SIZE = 2, 4, 8`.
   * **Recomendação prática para síntese no Genus:** Caso o projeto não utilize macros de SRAM compiladas (*memory compiler* `.lib`/`.lef`), substitua `u_imem` e `u_dmem` por *blackboxes* durante a síntese do `soc_top` (via `set_db [get_db modules dual_port_ram] .blackbox true` ou `` `ifdef SYNTHESIS ``) **ou** sintetize os relatórios comparativos de área/$F_{\text{max}}$ com `DMEM_WORDS` reduzido/isolado para evidenciar claramente o impacto do `ARRAY_SIZE`.