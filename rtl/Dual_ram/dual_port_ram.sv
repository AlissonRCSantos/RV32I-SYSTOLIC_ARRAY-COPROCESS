`timescale 1ns/1ps

// True dual-port RAM síncrona inferida (64 KiB nos parâmetros default).
//  - Porta A: Core RV32I (via memory_decoder + bus_arbiter)
//  - Porta B: Controlador DMA (via bus_arbiter)
// Cada porta tem enable e byte-write-enable independentes.
// Comportamento por porta (READ-FIRST):
//   * Com en=1, a_rdata_o/b_rdata_o recebe, na borda de subida, o conteúdo ANTIGO
//     da palavra (inclusive se houver escrita no mesmo ciclo).
//   * Com en=0 a porta é totalmente ignorada (nem lê, nem escreve) e rdata mantém o valor.
// Colisão de escrita na mesma palavra pelas duas portas: o bus_arbiter impede isso no
// sistema; caso ocorra, a porta B (DMA) vence byte a byte, de forma determinística.
module dual_port_ram #(
    parameter integer ADDR_WIDTH = 14,
    parameter integer DATA_WIDTH = 32,
    parameter         INIT_FILE  = ""      // opcional: arquivo .hex (readmemh) para pré-carga
) (
    input  wire                      clk_i,

    input  wire                      a_en_i,
    input  wire [DATA_WIDTH/8-1:0]   a_we_i,
    input  wire [ADDR_WIDTH-1:0]     a_addr_i,
    input  wire [DATA_WIDTH-1:0]     a_wdata_i,
    output reg  [DATA_WIDTH-1:0]     a_rdata_o,

    input  wire                      b_en_i,
    input  wire [DATA_WIDTH/8-1:0]   b_we_i,
    input  wire [ADDR_WIDTH-1:0]     b_addr_i,
    input  wire [DATA_WIDTH-1:0]     b_wdata_i,
    output reg  [DATA_WIDTH-1:0]     b_rdata_o
);
    localparam integer BYTE_LANES = DATA_WIDTH / 8;
    localparam integer DEPTH      = 1 << ADDR_WIDTH;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    integer lane;

`ifndef SYNTHESIS
    // Somente simulação: evita propagação de 'x' para Core/DMA ao ler posição nunca escrita.
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) mem[i] = {DATA_WIDTH{1'b0}};
        a_rdata_o = {DATA_WIDTH{1'b0}};
        b_rdata_o = {DATA_WIDTH{1'b0}};
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end
`endif

    always @(posedge clk_i) begin
        // Leituras (read-first): usam o valor antigo, pois as escritas abaixo são não-bloqueantes.
        if (a_en_i) a_rdata_o <= mem[a_addr_i];
        if (b_en_i) b_rdata_o <= mem[b_addr_i];

        // Escritas: A primeiro, B depois -> em colisão, B (DMA) sobrescreve.
        if (a_en_i)
            for (lane = 0; lane < BYTE_LANES; lane = lane + 1)
                if (a_we_i[lane])
                    mem[a_addr_i][lane*8 +: 8] <= a_wdata_i[lane*8 +: 8];

        if (b_en_i)
            for (lane = 0; lane < BYTE_LANES; lane = lane + 1)
                if (b_we_i[lane])
                    mem[b_addr_i][lane*8 +: 8] <= b_wdata_i[lane*8 +: 8];
    end
endmodule
