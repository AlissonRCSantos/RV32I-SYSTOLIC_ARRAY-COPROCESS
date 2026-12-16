`timescale 1ns/1ps

// Árbitro combinacional entre Core RV32I (porta A) e DMA (porta B).
// Escrita simultânea na MESMA palavra de 32 bits => DMA vence, Core sofre stall de 1 ciclo.
// Qualquer outra combinação (leituras, endereços distintos, leitura+escrita) segue em paralelo.
module bus_arbiter #(
    parameter integer RAM_ADDR_WIDTH = 14,   // endereço de palavra (2^14 palavras = 64 KB)
    parameter integer DATA_WIDTH     = 32
) (
    // Core (via memory_decoder) - endereço em bytes, RAM_ADDR_WIDTH+2 bits (16 no default)
    input  wire                         core_req_i,
    input  wire                         core_we_i,
    input  wire [DATA_WIDTH/8-1:0]      core_be_i,
    input  wire [RAM_ADDR_WIDTH+1:0]    core_addr_i,
    input  wire [DATA_WIDTH-1:0]        core_wdata_i,
    output wire [DATA_WIDTH-1:0]        core_rdata_o,
    output wire                         core_ready_o,

    // DMA - endereço em bytes de 32 bits (apenas [RAM_ADDR_WIDTH+1:2] é usado)
    input  wire                         dma_req_i,
    input  wire                         dma_we_i,
    input  wire [DATA_WIDTH/8-1:0]      dma_be_i,
    input  wire [31:0]                  dma_addr_i,
    input  wire [DATA_WIDTH-1:0]        dma_wdata_i,
    output wire [DATA_WIDTH-1:0]        dma_rdata_o,
    output wire                         dma_ready_o,

    // Dual-Port RAM - porta A
    output wire                         ram_a_en_o,
    output wire [DATA_WIDTH/8-1:0]      ram_a_we_o,
    output wire [RAM_ADDR_WIDTH-1:0]    ram_a_addr_o,
    output wire [DATA_WIDTH-1:0]        ram_a_wdata_o,
    input  wire [DATA_WIDTH-1:0]        ram_a_rdata_i,

    // Dual-Port RAM - porta B
    output wire                         ram_b_en_o,
    output wire [DATA_WIDTH/8-1:0]      ram_b_we_o,
    output wire [RAM_ADDR_WIDTH-1:0]    ram_b_addr_o,
    output wire [DATA_WIDTH-1:0]        ram_b_wdata_o,
    input  wire [DATA_WIDTH-1:0]        ram_b_rdata_i
);
    localparam [DATA_WIDTH/8-1:0] NO_WE = {(DATA_WIDTH/8){1'b0}};

    // Índices de palavra de cada mestre (a comparação usa a mesma largura do endereço da RAM,
    // coerente com o parâmetro RAM_ADDR_WIDTH).
    wire [RAM_ADDR_WIDTH-1:0] core_word = core_addr_i[2 +: RAM_ADDR_WIDTH];
    wire [RAM_ADDR_WIDTH-1:0] dma_word  = dma_addr_i [2 +: RAM_ADDR_WIDTH];

    wire write_conflict = core_req_i && core_we_i &&
                          dma_req_i  && dma_we_i  &&
                          (core_word == dma_word);

    // Porta A (Core) - bloqueada somente durante write_conflict
    assign ram_a_en_o    = core_req_i && !write_conflict;
    assign ram_a_we_o    = (core_req_i && core_we_i && !write_conflict) ? core_be_i : NO_WE;
    assign ram_a_addr_o  = core_word;
    assign ram_a_wdata_o = core_wdata_i;
    assign core_rdata_o  = ram_a_rdata_i;
    assign core_ready_o  = !write_conflict;

    // Porta B (DMA) - prioridade máxima, nunca sofre stall do árbitro
    assign ram_b_en_o    = dma_req_i;
    assign ram_b_we_o    = (dma_req_i && dma_we_i) ? dma_be_i : NO_WE;
    assign ram_b_addr_o  = dma_word;
    assign ram_b_wdata_o = dma_wdata_i;
    assign dma_rdata_o   = ram_b_rdata_i;
    assign dma_ready_o   = 1'b1;
endmodule
