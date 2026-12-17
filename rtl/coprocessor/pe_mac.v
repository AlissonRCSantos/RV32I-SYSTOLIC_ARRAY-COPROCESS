`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// pe_mac - Elemento de processamento Output-Stationary da malha sistólica.
//   * en_i       : registra a_in/b_in (repassados a a_out/b_out) e acumula a_in*b_in (com sinal).
//   * clr_i      : zera operandos, acumulador e registrador de drenagem.
//   * drain_en_i : c_shift_r <= c_in_i (deslocamento vertical do resultado).
//                  Fora da drenagem, c_shift_r carrega continuamente o resultado reduzido
//                  do próprio acumulador, então o 1º ciclo sem en_i nem drain_en_i
//                  o deixa pronto para ser deslocado.
// Redução para DATA_WIDTH bits selecionada em síntese (generate):
//   ROUND_MODE = 0 : truncamento   -> acc_r[SHIFT_BITS +: DATA_WIDTH]
//   ROUND_MODE = 1 : round-half-up -> acc_r[SHIFT_BITS +: DATA_WIDTH] + acc_r[SHIFT_BITS-1]
//                    (com SHIFT_BITS = 0 não há bits descartados e o hardware é o do truncamento)
// -----------------------------------------------------------------------------
module pe_mac #(
    parameter integer DATA_WIDTH = 32,
    parameter integer ACC_WIDTH  = 2*DATA_WIDTH + 2,
    parameter integer ROUND_MODE = 0,
    parameter integer SHIFT_BITS = 0
) (
    input  wire                  clk_i,
    input  wire                  rst_n_i,

    input  wire                  en_i,
    input  wire                  clr_i,
    input  wire                  drain_en_i,

    input  wire [DATA_WIDTH-1:0] a_in_i,
    input  wire [DATA_WIDTH-1:0] b_in_i,
    input  wire [DATA_WIDTH-1:0] c_in_i,

    output wire [DATA_WIDTH-1:0] a_out_o,
    output wire [DATA_WIDTH-1:0] b_out_o,
    output wire [DATA_WIDTH-1:0] c_out_o
);
    reg  [DATA_WIDTH-1:0]        a_reg_r;
    reg  [DATA_WIDTH-1:0]        b_reg_r;
    reg  [DATA_WIDTH-1:0]        c_shift_r;
    reg  signed [ACC_WIDTH-1:0]  acc_r;

    wire signed [DATA_WIDTH-1:0]   a_s_w      = a_in_i;
    wire signed [DATA_WIDTH-1:0]   b_s_w      = b_in_i;
    wire signed [2*DATA_WIDTH-1:0] prod_w     = a_s_w * b_s_w;
    wire signed [ACC_WIDTH-1:0]    prod_ext_w = prod_w;      // extensão de sinal

    wire [DATA_WIDTH-1:0] res_w;

    generate
        if (ROUND_MODE != 0 && SHIFT_BITS > 0) begin : g_round
            wire [DATA_WIDTH-1:0] trunc_w = acc_r[SHIFT_BITS +: DATA_WIDTH];
            assign res_w = trunc_w + {{(DATA_WIDTH-1){1'b0}}, acc_r[SHIFT_BITS-1]};
        end else begin : g_trunc
            assign res_w = acc_r[SHIFT_BITS +: DATA_WIDTH];
        end
    endgenerate

    assign a_out_o = a_reg_r;
    assign b_out_o = b_reg_r;
    assign c_out_o = c_shift_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            a_reg_r   <= {DATA_WIDTH{1'b0}};
            b_reg_r   <= {DATA_WIDTH{1'b0}};
            c_shift_r <= {DATA_WIDTH{1'b0}};
            acc_r     <= {ACC_WIDTH{1'b0}};
        end else if (clr_i) begin
            a_reg_r   <= {DATA_WIDTH{1'b0}};
            b_reg_r   <= {DATA_WIDTH{1'b0}};
            c_shift_r <= {DATA_WIDTH{1'b0}};
            acc_r     <= {ACC_WIDTH{1'b0}};
        end else begin
            if (en_i) begin
                a_reg_r <= a_in_i;
                b_reg_r <= b_in_i;
                acc_r   <= acc_r + prod_ext_w;
            end

            if (drain_en_i)
                c_shift_r <= c_in_i;
            else
                c_shift_r <= res_w;
        end
    end
endmodule
