`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// systolic_array - grade ARRAY_SIZE x ARRAY_SIZE de pe_mac (Output-Stationary).
//   A entra pela borda esquerda (a_edge_i, linha i em [i*DW +: DW]) e anda para a direita.
//   B entra pela borda superior (b_edge_i, coluna j em [j*DW +: DW]) e desce.
//   Na drenagem, os resultados descem pelas colunas; a linha inferior sai em c_drain_o
//   (linha N-1 no 1º ciclo de drain_en_i, linha 0 no último).
// Barramentos achatados (Verilog-2001): elemento x em [x*DW +: DW].
// -----------------------------------------------------------------------------
module systolic_array #(
    parameter integer ARRAY_SIZE = 4,
    parameter integer DATA_WIDTH = 32,
    parameter integer ACC_WIDTH  = 2*DATA_WIDTH + 2,
    parameter integer ROUND_MODE = 0,
    parameter integer SHIFT_BITS = 0
) (
    input  wire                             clk_i,
    input  wire                             rst_n_i,

    input  wire                             en_i,
    input  wire                             clr_i,
    input  wire                             drain_en_i,

    input  wire [ARRAY_SIZE*DATA_WIDTH-1:0] a_edge_i,
    input  wire [ARRAY_SIZE*DATA_WIDTH-1:0] b_edge_i,
    output wire [ARRAY_SIZE*DATA_WIDTH-1:0] c_drain_o
);
    localparam integer N  = ARRAY_SIZE;
    localparam integer DW = DATA_WIDTH;

    // a_w: N linhas x (N+1) pontos  -> índice i*(N+1)+j (j = N é a saída da última coluna)
    // b_w, c_w: (N+1) linhas x N    -> índice i*N+j     (i = N é a saída da última linha)
    wire [N*(N+1)*DW-1:0] a_w;
    wire [(N+1)*N*DW-1:0] b_w;
    wire [(N+1)*N*DW-1:0] c_w;

    genvar i, j;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_edge_a
            assign a_w[(i*(N+1))*DW +: DW] = a_edge_i[i*DW +: DW];
        end

        for (j = 0; j < N; j = j + 1) begin : g_edge_bc
            assign b_w[j*DW +: DW]         = b_edge_i[j*DW +: DW];
            assign c_w[j*DW +: DW]         = {DW{1'b0}};
            assign c_drain_o[j*DW +: DW]   = c_w[(N*N + j)*DW +: DW];
        end

        for (i = 0; i < N; i = i + 1) begin : g_row
            for (j = 0; j < N; j = j + 1) begin : g_col
                pe_mac #(
                    .DATA_WIDTH (DW),
                    .ACC_WIDTH  (ACC_WIDTH),
                    .ROUND_MODE (ROUND_MODE),
                    .SHIFT_BITS (SHIFT_BITS)
                ) u_pe (
                    .clk_i      (clk_i),
                    .rst_n_i    (rst_n_i),
                    .en_i       (en_i),
                    .clr_i      (clr_i),
                    .drain_en_i (drain_en_i),
                    .a_in_i     (a_w[(i*(N+1) + j    )*DW +: DW]),
                    .b_in_i     (b_w[(i*N     + j    )*DW +: DW]),
                    .c_in_i     (c_w[(i*N     + j    )*DW +: DW]),
                    .a_out_o    (a_w[(i*(N+1) + j + 1)*DW +: DW]),
                    .b_out_o    (b_w[((i+1)*N + j    )*DW +: DW]),
                    .c_out_o    (c_w[((i+1)*N + j    )*DW +: DW])
                );
            end
        end
    endgenerate
endmodule
