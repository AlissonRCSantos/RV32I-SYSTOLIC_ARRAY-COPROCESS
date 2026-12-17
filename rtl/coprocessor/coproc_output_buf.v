`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_output_buf - buffer de saída da matriz C.
//   Drenagem : a cada ciclo com drain_en_i = 1 captura uma linha inteira de c_drain_i.
//              A malha entrega primeiro a linha N-1 e por último a linha 0, então a
//              captura número d vai para a linha N-1-d, deixando mem_c_r em row-major.
//   Leitura  : rd_c_data_o mostra a palavra apontada por rd_ptr_r; cada pulso rd_c_en_i
//              avança o ponteiro (leitura linear C[0][0], C[0][1], ...).
//   clear_i  : zera o contador de drenagem e o ponteiro de leitura.
// -----------------------------------------------------------------------------
module coproc_output_buf #(
    parameter integer ARRAY_SIZE = 4,
    parameter integer DATA_WIDTH = 32
) (
    input  wire                             clk_i,
    input  wire                             rst_n_i,

    input  wire                             clear_i,
    input  wire                             drain_en_i,
    input  wire [ARRAY_SIZE*DATA_WIDTH-1:0] c_drain_i,

    input  wire                             rd_c_en_i,
    output wire [DATA_WIDTH-1:0]            rd_c_data_o
);
    localparam integer N     = ARRAY_SIZE;
    localparam integer DW    = DATA_WIDTH;
    localparam integer DEPTH = N * N;
    localparam integer PW    = $clog2(DEPTH) + 1;
    localparam integer RW    = $clog2(N) + 1;

    reg [DW-1:0] mem_c_r [0:DEPTH-1];
    reg [RW-1:0] drain_cnt_r;
    reg [PW-1:0] rd_ptr_r;
    integer      j;

    wire [RW-1:0] row_w = (N - 1) - drain_cnt_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            drain_cnt_r <= {RW{1'b0}};
            rd_ptr_r    <= {PW{1'b0}};
        end else if (clear_i) begin
            drain_cnt_r <= {RW{1'b0}};
            rd_ptr_r    <= {PW{1'b0}};
        end else begin
            if (drain_en_i && (drain_cnt_r < N)) begin
                for (j = 0; j < N; j = j + 1)
                    mem_c_r[row_w*N + j] <= c_drain_i[j*DW +: DW];
                drain_cnt_r <= drain_cnt_r + 1'b1;
            end
            if (rd_c_en_i && (rd_ptr_r < DEPTH))
                rd_ptr_r <= rd_ptr_r + 1'b1;
        end
    end

    assign rd_c_data_o = (rd_ptr_r < DEPTH) ? mem_c_r[rd_ptr_r] : {DW{1'b0}};
endmodule
