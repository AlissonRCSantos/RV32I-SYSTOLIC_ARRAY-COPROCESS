`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_input_skew_buf - bancos de A e B (row-major, na ordem em que o DMA entrega)
// e rede de alinhamento temporal (skewing).
//   Escrita : cada pulso wr_a_en_i / wr_b_en_i grava wr_data_i na próxima posição do banco.
//   Cálculo : com skew_en_i = 1, o contador t_r avança um ciclo por vez e
//             borda esquerda, linha i  : A[i][t-i]  (0 fora de 0 <= t-i < N)
//             borda superior, coluna j : B[t-j][j]  (0 fora de 0 <= t-j < N)
//             ou seja, a linha i de A atrasa i ciclos e a coluna j de B atrasa j ciclos.
//   clear_i : zera os ponteiros de escrita e o contador de skew.
// -----------------------------------------------------------------------------
module coproc_input_skew_buf #(
    parameter integer ARRAY_SIZE = 4,
    parameter integer DATA_WIDTH = 32
) (
    input  wire                             clk_i,
    input  wire                             rst_n_i,

    input  wire                             clear_i,
    input  wire                             wr_a_en_i,
    input  wire                             wr_b_en_i,
    input  wire [DATA_WIDTH-1:0]            wr_data_i,
    input  wire                             skew_en_i,

    output wire [ARRAY_SIZE*DATA_WIDTH-1:0] a_edge_o,
    output wire [ARRAY_SIZE*DATA_WIDTH-1:0] b_edge_o
);
    localparam integer N     = ARRAY_SIZE;
    localparam integer DW    = DATA_WIDTH;
    localparam integer DEPTH = N * N;
    localparam integer PW    = $clog2(DEPTH) + 1;   // comporta o valor DEPTH (banco cheio)
    localparam integer TW    = 8;                   // 3N-2 <= 22 para N = 8

    reg [DW-1:0] mem_a_r [0:DEPTH-1];
    reg [DW-1:0] mem_b_r [0:DEPTH-1];
    reg [PW-1:0] wr_ptr_a_r;
    reg [PW-1:0] wr_ptr_b_r;
    reg [TW-1:0] t_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            wr_ptr_a_r <= {PW{1'b0}};
            wr_ptr_b_r <= {PW{1'b0}};
            t_r        <= {TW{1'b0}};
        end else if (clear_i) begin
            wr_ptr_a_r <= {PW{1'b0}};
            wr_ptr_b_r <= {PW{1'b0}};
            t_r        <= {TW{1'b0}};
        end else begin
            // Palavras além de N*N são descartadas (banco cheio)
            if (wr_a_en_i && (wr_ptr_a_r < DEPTH)) begin
                mem_a_r[wr_ptr_a_r] <= wr_data_i;
                wr_ptr_a_r          <= wr_ptr_a_r + 1'b1;
            end
            if (wr_b_en_i && (wr_ptr_b_r < DEPTH)) begin
                mem_b_r[wr_ptr_b_r] <= wr_data_i;
                wr_ptr_b_r          <= wr_ptr_b_r + 1'b1;
            end
            if (skew_en_i)
                t_r <= t_r + 1'b1;
        end
    end

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_skew
            // k = t - i: índice do operando que entra na linha i de A / coluna i de B neste ciclo
            wire [TW-1:0] k_w     = t_r - i;
            wire          valid_w = skew_en_i && (t_r >= i) && (k_w < N);

            assign a_edge_o[i*DW +: DW] = valid_w ? mem_a_r[i*N + k_w] : {DW{1'b0}};
            assign b_edge_o[i*DW +: DW] = valid_w ? mem_b_r[k_w*N + i] : {DW{1'b0}};
        end
    endgenerate
endmodule
