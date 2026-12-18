`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// imem - memória de instruções (Harvard), somente leitura pelo core_rv32i.
//   Leitura combinacional: rdata_o = palavra de addr_i (endereço em bytes, alinhado
//   em 4) no mesmo ciclo. Use com core_rv32i IMEM_SYNC = 0.
//   Em simulação é preenchida com NOP (addi x0,x0,0) e carregada de INIT_FILE
//   via $readmemh. Na síntese o bloco initial é ignorado (`ifndef SYNTHESIS).
// -----------------------------------------------------------------------------
module imem #(
    parameter integer IMEM_WORDS = 4096,
    parameter integer DATA_WIDTH = 32,
    parameter integer ADDR_WIDTH = 32,
    parameter         INIT_FILE  = ""
) (
    input  wire [ADDR_WIDTH-1:0] addr_i,
    output wire [DATA_WIDTH-1:0] rdata_o
);
    localparam integer WORD_AW = $clog2(IMEM_WORDS);
    localparam [DATA_WIDTH-1:0] NOP = 32'h0000_0013;

    reg [DATA_WIDTH-1:0] mem_r [0:IMEM_WORDS-1];

`ifndef SYNTHESIS
    integer idx;
    initial begin
        for (idx = 0; idx < IMEM_WORDS; idx = idx + 1) mem_r[idx] = NOP;
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem_r);
    end
`endif

    assign rdata_o = mem_r[addr_i[WORD_AW+1:2]];
endmodule
