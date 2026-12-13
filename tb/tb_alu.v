// -----------------------------------------------------------------------------
// tb_alu.v - Testbench autochecking da ULA (Verilog-2001)
// -----------------------------------------------------------------------------
// Estrategia:
//   1) vetores dirigidos nos casos de borda (zero, -1, INT_MIN, shamt=0/31);
//   2) teste aleatorio contra um modelo de referencia.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_alu;

  parameter WIDTH    = 32;
  parameter REG_N    = 32;
  parameter REG_ADDR = 5;
  parameter N_RANDOM = 2000;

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

  reg  [WIDTH-1:0] a;
  reg  [WIDTH-1:0] b;
  reg  [3:0]       op;
  wire [WIDTH-1:0] result;
  wire             zero;
  wire             negative;
  wire             carry;
  wire             overflow;

  integer errors;
  integer checks;
  integer i;
  integer k;

  reg [3:0] op_list [0:9];

  // Instancia do DUT com os parametros atualizados
  alu #(
    .WIDTH(WIDTH),
    .REG_N(REG_N),
    .REG_ADDR(REG_ADDR)
  ) dut (
    .a_i(a),
    .b_i(b),
    .alu_op_i(op),
    .result_o(result),
    .zero_o(zero),
    .negative_o(negative),
    .carry_o(carry),
    .overflow_o(overflow)
  );

  // ---------------------------------------------------------------------------
  // Modelo de referencia (golden model)
  // ---------------------------------------------------------------------------
  function [WIDTH-1:0] ref_alu;
    input [WIDTH-1:0] ra;
    input [WIDTH-1:0] rb;
    input [3:0]       rop;
    reg   [4:0]       sh;
    begin
      sh = rb[4:0];
      case (rop)
        ALU_ADD  : ref_alu = ra + rb;
        ALU_SUB  : ref_alu = ra - rb;
        ALU_SLL  : ref_alu = ra << sh;
        ALU_SLT  : ref_alu = ($signed(ra) < $signed(rb)) ? 32'd1 : 32'd0;
        ALU_SLTU : ref_alu = (ra < rb) ? 32'd1 : 32'd0;
        ALU_XOR  : ref_alu = ra ^ rb;
        ALU_SRL  : ref_alu = ra >> sh;
        ALU_SRA  : ref_alu = $signed(ra) >>> sh;
        ALU_OR   : ref_alu = ra | rb;
        ALU_AND  : ref_alu = ra & rb;
        default  : ref_alu = {WIDTH{1'b0}};
      endcase
    end
  endfunction

  // Nome da operacao como vetor de bytes (4 caracteres)
  function [31:0] op_name;
    input [3:0] rop;
    begin
      case (rop)
        ALU_ADD  : op_name = "ADD";
        ALU_SUB  : op_name = "SUB";
        ALU_SLL  : op_name = "SLL";
        ALU_SLT  : op_name = "SLT";
        ALU_SLTU : op_name = "SLTU";
        ALU_XOR  : op_name = "XOR";
        ALU_SRL  : op_name = "SRL";
        ALU_SRA  : op_name = "SRA";
        ALU_OR   : op_name = "OR";
        ALU_AND  : op_name = "AND";
        default  : op_name = "????";
      endcase
    end
  endfunction

  // ---------------------------------------------------------------------------
  // Tarefa de verificacao
  // ---------------------------------------------------------------------------
  task check;
    input [WIDTH-1:0] ta;
    input [WIDTH-1:0] tb_val;
    input [3:0]       top;
    reg   [WIDTH-1:0] expected;
    begin
      a  = ta;
      b  = tb_val;
      op = top;
      #1;
      expected = ref_alu(ta, tb_val, top);
      checks   = checks + 1;
      if (result !== expected) begin
        errors = errors + 1;
        $display("[ERRO] %0s a=0x%08h b=0x%08h -> obtido=0x%08h esperado=0x%08h",
                 op_name(top), ta, tb_val, result, expected);
      end
      // Flag zero deve ser coerente com o resultado em qualquer operacao.
      if (zero !== (result == {WIDTH{1'b0}})) begin
        errors = errors + 1;
        $display("[ERRO] flag zero incoerente: result=0x%08h zero=%0b",
                 result, zero);
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // Estimulos
  // ---------------------------------------------------------------------------
  initial begin
    errors = 0;
    checks = 0;

    op_list[0] = ALU_ADD;  op_list[1] = ALU_SUB;  op_list[2] = ALU_SLL;
    op_list[3] = ALU_SLT;  op_list[4] = ALU_SLTU; op_list[5] = ALU_XOR;
    op_list[6] = ALU_SRL;  op_list[7] = ALU_SRA;  op_list[8] = ALU_OR;
    op_list[9] = ALU_AND;

    $display("=== tb_alu ===");

    // --- 1) Vetores dirigidos ------------------------------------------------
    for (i = 0; i < 10; i = i + 1) begin
      check(32'h0000_0000, 32'h0000_0000, op_list[i]);
      check(32'hFFFF_FFFF, 32'h0000_0001, op_list[i]);  // -1 e 1
      check(32'h8000_0000, 32'h0000_0001, op_list[i]);  // INT_MIN
      check(32'h7FFF_FFFF, 32'h0000_0001, op_list[i]);  // INT_MAX
      check(32'h8000_0000, 32'hFFFF_FFFF, op_list[i]);  // INT_MIN - 1
      check(32'hDEAD_BEEF, 32'h0000_0000, op_list[i]);  // shamt = 0
      check(32'hDEAD_BEEF, 32'h0000_001F, op_list[i]);  // shamt = 31
      check(32'hDEAD_BEEF, 32'h0000_0020, op_list[i]);  // shamt trunca para 0
    end

    // Casos de comparacao com e sem sinal divergindo
    check(32'hFFFF_FFFF, 32'h0000_0001, ALU_SLT);   // -1 < 1  -> 1
    check(32'hFFFF_FFFF, 32'h0000_0001, ALU_SLTU);  // 4e9 < 1 -> 0
    check(32'h0000_0005, 32'h0000_0005, ALU_SLT);   // igual   -> 0

    // Overflow com sinal: INT_MAX + 1
    a = 32'h7FFF_FFFF; b = 32'h0000_0001; op = ALU_ADD; #1;
    checks = checks + 1;
    if (!overflow) begin
      errors = errors + 1;
      $display("[ERRO] overflow nao sinalizado em INT_MAX + 1");
    end

    // Carry (sem sinal): 0xFFFFFFFF + 1 deve gerar carry-out
    a = 32'hFFFF_FFFF; b = 32'h0000_0001; op = ALU_ADD; #1;
    checks = checks + 1;
    if (!carry) begin
      errors = errors + 1;
      $display("[ERRO] carry nao sinalizado em 0xFFFFFFFF + 1");
    end

    // --- 2) Teste aleatorio --------------------------------------------------
    for (i = 0; i < N_RANDOM; i = i + 1) begin
      k = {$random} % 10;
      check($random, $random, op_list[k]);
    end

    // --- Resultado -----------------------------------------------------------
    $display("tb_alu: %0d verificacoes, %0d erros", checks, errors);
    if (errors == 0) $display("tb_alu: PASSOU");
    else             $display("tb_alu: FALHOU");
    $finish;
  end

  /*
  initial begin
    $dumpfile("sim/tb_alu.vcd");
    $dumpvars(0, tb_alu);
  end */

endmodule