`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// lsu (estagio MEM) - gera req/we/be/wdata alinhados e trata o dado lido
//   funct3: 000 B | 001 H | 010 W | 100 BU | 101 HU   (mesmo codigo de LOAD/STORE)
//   Little-endian; acessos devem ser alinhados ao seu tamanho.
// -----------------------------------------------------------------------------
module lsu (
    input  wire        mem_we_i,       // store
    input  wire        mem_re_i,       // load
    input  wire [2:0]  funct3_i,
    input  wire [31:0] addr_i,
    input  wire [31:0] wdata_i,        // rs2 (nao alinhado)
    input  wire [31:0] rdata_i,        // dmem_rdata_i
    output wire        dmem_req_o,
    output wire        dmem_we_o,
    output reg  [3:0]  dmem_be_o,
    output wire [31:0] dmem_addr_o,
    output reg  [31:0] dmem_wdata_o,
    output reg  [31:0] load_data_o     // dado alinhado + extensao de sinal/zero
);
    wire [1:0] off = addr_i[1:0];

    assign dmem_req_o  = mem_we_i | mem_re_i;
    assign dmem_we_o   = mem_we_i;
    assign dmem_addr_o = addr_i;

    always @(*) begin
        case (funct3_i[1:0])
            2'b00:   begin dmem_be_o = 4'b0001 << off;               dmem_wdata_o = {4{wdata_i[7:0]}};  end
            2'b01:   begin dmem_be_o = off[1] ? 4'b1100 : 4'b0011;   dmem_wdata_o = {2{wdata_i[15:0]}}; end
            default: begin dmem_be_o = 4'b1111;                      dmem_wdata_o = wdata_i;            end
        endcase
    end

    reg [7:0]  b;
    wire [15:0] h = off[1] ? rdata_i[31:16] : rdata_i[15:0];
    always @(*) begin
        case (off)
            2'd0: b = rdata_i[7:0];
            2'd1: b = rdata_i[15:8];
            2'd2: b = rdata_i[23:16];
            default: b = rdata_i[31:24];
        endcase
        case (funct3_i)
            3'b000:  load_data_o = {{24{b[7]}}, b};      // LB
            3'b001:  load_data_o = {{16{h[15]}}, h};     // LH
            3'b100:  load_data_o = {24'b0, b};           // LBU
            3'b101:  load_data_o = {16'b0, h};           // LHU
            default: load_data_o = rdata_i;              // LW
        endcase
    end
endmodule
