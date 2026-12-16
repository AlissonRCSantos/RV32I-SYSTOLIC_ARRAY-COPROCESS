// -----------------------------------------------------------------------------
// alu.v - Unidade Logica e Aritmetica RV32I (puramente combinacional)
// -----------------------------------------------------------------------------
// Implementa as 10 operacoes do conjunto base RV32I de tipo R/I:
//   ADD SUB SLL SLT SLTU XOR SRL SRA OR AND
//
// Flags auxiliares (zero/negative/carry/overflow) sao exportadas para uso
// futuro pela unidade de desvio (BEQ/BNE/BLT/BGE/BLTU/BGEU).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module alu #(
  parameter WIDTH    = 32, // Largura do dado (RV32)
  parameter REG_N    = 32, // Numero de registradores arquiteturais
  parameter REG_ADDR = 5   // log2(REG_N)
) (
  input  wire [WIDTH-1:0] a_i,
  input  wire [WIDTH-1:0] b_i,
  input  wire [3:0]       alu_op_i,
  output reg  [WIDTH-1:0] result_o,
  output wire             zero_o,
  output wire             negative_o,
  output wire             carry_o,
  output wire             overflow_o
);


// ---------------------------------------------------------------------------
  // Codificacao das operacoes da ULA (Local Parameters)
  // ---------------------------------------------------------------------------
  localparam ALU_ADD  = 4'b0000;  // funct7[5]=0, funct3=000
  localparam ALU_SUB  = 4'b1000;  // funct7[5]=1, funct3=000
  localparam ALU_SLL  = 4'b0001;
  localparam ALU_SLT  = 4'b0010;  // comparacao com sinal
  localparam ALU_SLTU = 4'b0011;  // comparacao sem sinal
  localparam ALU_XOR  = 4'b0100;
  localparam ALU_SRL  = 4'b0101;
  localparam ALU_SRA  = 4'b1101;
  localparam ALU_OR   = 4'b0110;
  localparam ALU_AND  = 4'b0111;

  // ---------------------------------------------------------------------------
  // Somador/subtrator unico compartilhado por ADD, SUB, SLT e SLTU.
  // sub = 1 -> a + (~b) + 1 = a - b
  // ---------------------------------------------------------------------------
  wire             sub;
  wire [WIDTH-1:0] b_operand;
  wire [WIDTH:0]   add_ext;    // bit extra captura o carry-out
  wire [WIDTH-1:0] add_res;

  assign sub       = (alu_op_i == ALU_SUB)  ||
                     (alu_op_i == ALU_SLT)  ||
                     (alu_op_i == ALU_SLTU);
  assign b_operand = sub ? ~b_i : b_i;
  assign add_ext   = {1'b0, a_i} + {1'b0, b_operand} + {{WIDTH{1'b0}}, sub};
  assign add_res   = add_ext[WIDTH-1:0];

  // ---------------------------------------------------------------------------
  // Comparacoes
  // ---------------------------------------------------------------------------
  wire lt_signed;
  wire lt_unsigned;

  // Com sinal: sinal do resultado corrigido pelo overflow do subtrator.
  assign lt_signed   = add_res[WIDTH-1] ^ overflow_o;
  // Sem sinal: nao houve "emprestimo" => carry-out da subtracao e 0.
  assign lt_unsigned = ~add_ext[WIDTH];

  // ---------------------------------------------------------------------------
  // Deslocamentos: apenas os 5 bits inferiores de b sao usados (shamt, RV32).
  // ---------------------------------------------------------------------------
  wire [4:0] shamt;
  assign shamt = b_i[4:0];

  // ---------------------------------------------------------------------------
  // Multiplexador de resultado
  // ---------------------------------------------------------------------------
  always @(*) begin
    case (alu_op_i)
      ALU_ADD, ALU_SUB : result_o = add_res;
      ALU_SLL           : result_o = a_i << shamt;
      ALU_SLT           : result_o = {{WIDTH-1{1'b0}}, lt_signed};
      ALU_SLTU          : result_o = {{WIDTH-1{1'b0}}, lt_unsigned};
      ALU_XOR           : result_o = a_i ^ b_i;
      ALU_SRL           : result_o = a_i >> shamt;
      ALU_SRA           : result_o = $signed(a_i) >>> shamt;
      ALU_OR            : result_o = a_i | b_i;
      ALU_AND           : result_o = a_i & b_i;
      default            : result_o = {WIDTH{1'b0}};  // codificacoes nao usadas
    endcase
  end

  // ---------------------------------------------------------------------------
  // Flags
  // ---------------------------------------------------------------------------
  assign zero_o     = (result_o == {WIDTH{1'b0}});
  assign negative_o = result_o[WIDTH-1];
  assign carry_o    = add_ext[WIDTH];
  // Overflow com sinal: operandos de mesmo sinal produzindo sinal diferente.
  assign overflow_o = (a_i[WIDTH-1] == b_operand[WIDTH-1]) &&
                      (add_res[WIDTH-1] != a_i[WIDTH-1]);

endmodule
