# Memory Front-End

Subsistema que concentra o tráfego de dados entre o **core RV32I**, a **dual-port RAM** de 64 KB e o **coprocessador** de matriz sistólica. Ele reúne o decodificador de memória, o árbitro de barramento, o adaptador de latência de leitura e o controlador DMA.

## Visão geral

```mermaid
flowchart LR
    CORE[core_rv32i] -->|core_dmem_*| DEC
    subgraph MFE[memory_front_end]
        DEC[u_decoder<br/>memory_decoder] -->|dec_ram_*| ARB[u_arbiter<br/>bus_arbiter]
        ARB -.->|ready| LAT[u_rd_latency<br/>ram_read_latency_adapter]
        LAT -.->|ready| DEC
        DMA[u_dma<br/>dma_controller] -->|dma_mem_*| ARB
    end
    DEC -->|coproc_cfg_*| COP[Coprocessador]
    COP -->|dma_cfg_*| DMA
    DMA <-->|m_axi_* AXI4-Lite| COP
    ARB -->|ram_a_* Porta A| RAM[(Dual-port RAM)]
    ARB -->|ram_b_* Porta B| RAM
```

As setas indicam quem inicia o acesso. Nas leituras, o dado volta pelo mesmo caminho.

| Instância | Módulo | Arquivo | Tipo |
|---|---|---|---|
| Topo | `memory_front_end` | `rtl/memory_front_end.v` | Estrutural |
| `u_decoder` | `memory_decoder` | `rtl/memory_decoder.v` | Combinacional |
| `u_rd_latency` | `ram_read_latency_adapter` | `rtl/ram_read_latency_adapter.v` | Sequencial (1 bit) |
| `u_arbiter` | `bus_arbiter` | `rtl/memory_ram/bus_arbiter.v` | Combinacional |
| `u_dma` | `dma_controller` | `rtl/dma/*.sv` | Sequencial |

`memory_decoder` e `ram_read_latency_adapter` vieram sem alterações da branch `feat/core_integrado_parcial`. O `bus_arbiter` é idêntico ao da `develop`.

Os arquivos do front-end e seus testbenches são em Verilog-2001. Só o DMA está em arquivos `.sv`.

## Fluxo de uma multiplicação

1. O core grava a configuração no MMIO do coprocessador (`0x1000_00xx`), passando só pelo decodificador.
2. O coprocessador programa o DMA por `dma_cfg_*`.
3. O DMA lê A e B pela porta B da RAM e envia ao coprocessador por AXI4-Lite.
4. A malha calcula.
5. O DMA lê C por AXI4-Lite e grava na RAM pela porta B.

Durante a transferência, o core continua usando a porta A.

## memory_decoder

**Função:** escolher o destino de cada acesso do core pelo endereço.

| Faixa | Destino | Endereço repassado |
|---|---|---|
| `0x0000_0000` a `0x0000_FFFF` | RAM, via árbitro | `addr[15:0]` |
| `0x1000_0000` a `0x1000_00FF` | MMIO do coprocessador | `addr[7:0]` |
| Demais | Nenhum | `addr_err_o = 1` |

**Arquitetura:** combinacional, sem registradores. Dois comparadores de faixa geram `sel_ram` e `sel_coproc`, que habilitam o `req` de no máximo um destino. Um multiplexador devolve `rdata` e `ready` do destino escolhido.

**Casos especiais:** em repouso ou em endereço inválido, devolve `ready = 1` e `rdata = 0`, para nunca travar o pipeline.

## bus_arbiter

**Função:** ligar o core à porta A e o DMA à porta B, impedindo que os dois escrevam na mesma palavra no mesmo ciclo.

**Arquitetura:** combinacional, sem registradores. Um detector compara os índices de palavra (`addr[15:2]`):

```
write_conflict = core escreve && DMA escreve && mesma palavra
```

| Situação | Porta A (core) | Porta B (DMA) |
|---|---|---|
| Palavras diferentes | Acessa | Acessa |
| Duas leituras, ou leitura e escrita | Acessa | Acessa |
| Duas escritas na mesma palavra | Bloqueada, `core_ready_o = 0` | Escreve |

No conflito, o DMA grava no ciclo T e o core grava em T+1, quando o DMA já avançou. O valor final é o do core. O árbitro também converte `req/we/be` em `en/we[3:0]`, formato nativo da RAM.

## ram_read_latency_adapter

**Função:** conciliar a RAM, que entrega o dado um ciclo depois do endereço, com o core, que captura `rdata` no ciclo em que `ready = 1`.

**Arquitetura:** um flip-flop (`rd_phase`) marca o segundo ciclo da leitura.

| Acesso do core | `ready` | Duração sem conflito |
|---|---|---|
| Leitura da RAM | 0 no 1º ciclo, 1 no 2º | 2 ciclos |
| Escrita na RAM | O do árbitro | 1 ciclo |
| MMIO | Não passa por aqui | Definida pelo coprocessador |

**Desvio da especificação:** o documento do front-end lista só três submódulos e nenhum registrador fora do DMA. Sem este bloco, porém, o core lê dados errados da RAM síncrona.

## dma_controller

**Função:** mover blocos de palavras de 32 bits entre a RAM e o coprocessador sem usar o core.

| Submódulo | Papel |
|---|---|
| `dma_regs` | Registradores de configuração e status |
| `dma_fsm` | Sequencia cada transferência |
| `dma_addr_gen` | Endereços correntes e contagem de palavras |
| `dma_mem_if` | Acesso à RAM, com a espera da leitura síncrona |
| `dma_axi_master` | Transações AXI4-Lite |

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> MEM_READ: START, DIR=0
    IDLE --> AXI_READ: START, DIR=1
    IDLE --> DONE_STATE: XFER_LEN=0
    MEM_READ --> AXI_WRITE
    AXI_WRITE --> NEXT_WORD
    AXI_READ --> MEM_WRITE
    MEM_WRITE --> NEXT_WORD
    NEXT_WORD --> MEM_READ: falta palavra, DIR=0
    NEXT_WORD --> AXI_READ: falta palavra, DIR=1
    NEXT_WORD --> DONE_STATE: última palavra
    AXI_WRITE --> DONE_STATE: erro
    AXI_READ --> DONE_STATE: erro
    DONE_STATE --> IDLE
```

| Offset | Registrador | Conteúdo |
|---|---|---|
| `0x00` | `CTRL` | [0] START, [1] DIR (0: RAM→AXI, 1: AXI→RAM), [2] AXI_INC, [3] SOFT_RST |
| `0x04` | `STATUS` | [0] BUSY, [1] DONE, [2] ERR. DONE e ERR são limpos escrevendo 1 |
| `0x08` | `MEM_ADDR` | Endereço-base na RAM, em bytes |
| `0x0C` | `AXI_ADDR` | Endereço-base no coprocessador |
| `0x10` | `XFER_LEN` | Quantidade de palavras |
| `0x14` | `XFER_CNT` | Palavras já transferidas (somente leitura) |

Com `AXI_INC = 0`, o endereço AXI fica fixo (modo FIFO). Com 1, avança 4 bytes por palavra.

## memory_front_end

Topo puramente estrutural: só instâncias e fios.

| Parâmetro | Padrão | Significado |
|---|---|---|
| `ADDR_WIDTH` | 32 | Largura de endereço |
| `DATA_WIDTH` | 32 | Largura de dados |
| `RAM_ADDR_WIDTH` | 14 | Índice de palavra da RAM (64 KB) |
| `DMA_CNT_WIDTH` | 16 | Largura dos contadores do DMA |

O mapa do decodificador é fixo em 64 KB e 32 bits. Mudar `RAM_ADDR_WIDTH`, `ADDR_WIDTH` ou `DATA_WIDTH` exige alterar também o `memory_decoder`.

## Protocolos

- **Nativo** (`req`, `we`, `be`, `addr`, `wdata`, `rdata`, `ready`): o acesso é aceito na borda de subida com `req = 1` e `ready = 1`. O mestre mantém os sinais estáveis enquanto `ready = 0`.
- **RAM** (`en`, `we[3:0]`, `addr`, `wdata`, `rdata`): uma máscara de escrita por byte.
- **AXI4-Lite** (`m_axi_*`): canais AW, W, B, AR e R independentes.

## Verificação

```bash
scripts/sim_memory_front_end.sh
```

Requer Icarus Verilog. O script termina com erro se algum teste falhar e gera a waveform em `build/tb_memory_front_end.vcd`.

| Testbench | Cobre |
|---|---|
| `tb_memory_decoder` | Limites das faixas, repouso, endereço inválido e estímulos aleatórios |
| `tb_memory_front_end` | Com o DMA real: byte-enable, latência de leitura, MMIO com espera, DMA nos dois sentidos, core em paralelo, erro AXI e conflito de escrita |

O árbitro tem testbench próprio na `develop`, em `tb/memory_ram/tb_bus_arbiter.sv`.

## Pontos de atenção na integração

1. **Fim da transferência.** O front-end não tem saída de interrupção do DMA. O coprocessador precisa consultar `STATUS` por `dma_cfg_*` e, se for o caso, gerar a interrupção para o core.
2. **Leitura e escrita simultâneas na mesma palavra** não são arbitradas. Com a `dual_port_ram` do projeto, a leitura devolve o valor antigo. O software deve esperar o fim da operação antes de ler C.
3. **Endereço do DMA acima de 64 KB** não gera erro: só `addr[15:2]` é usado, e o acesso dá a volta na RAM.
4. **`riscv_subsystem`**, em `feat/core_integrado_parcial`, instancia decodificador, adaptador e árbitro por conta própria. Na integração final, essas instâncias devem ser trocadas pelo `memory_front_end`, para não duplicar os blocos.
