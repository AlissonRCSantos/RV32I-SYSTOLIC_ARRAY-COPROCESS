`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// csr_unit - CSRs de Machine Mode + logica de entrada/retorno de interrupcao
//   0x300 mstatus [3]=MIE [7]=MPIE | 0x304 mie [11]=MEIE | 0x305 mtvec
//   0x341 mepc | 0x342 mcause | 0x344 mip [11]=MEIP (RO, espelha irq_i)
// O acesso (leitura/escrita) ocorre quando a instrucao esta no estagio EX.
// Prioridade: trap > mret > escrita CSR (o chamador ja garante exclusividade).
// -----------------------------------------------------------------------------
module csr_unit (
    input  wire        clk_i,
    input  wire        rst_n_i,
    input  wire        irq_i,

    // Acesso Zicsr
    input  wire [11:0] csr_addr_i,
    input  wire [1:0]  csr_op_i,      // 01 = escrita (RW) | 10 = set de bits (RS)
    input  wire [31:0] csr_wsrc_i,    // rs1 (encaminhado) ou uimm
    input  wire        csr_we_i,      // escrita efetiva (ja qualificada)
    output reg  [31:0] csr_rdata_o,   // valor ANTIGO

    // Interrupcao / retorno
    input  wire        trap_i,        // entrada de interrupcao neste ciclo
    input  wire [31:0] trap_epc_i,    // PC da instrucao valida mais antiga nao concluida
    input  wire        mret_i,
    output wire        int_pending_o, // irq_i & mstatus.MIE & mie.MEIE
    output wire [31:0] mtvec_o,
    output wire [31:0] mepc_o
);
    reg        mstatus_mie, mstatus_mpie, mie_meie;
    reg [31:0] mtvec, mepc, mcause;

    assign int_pending_o = irq_i & mstatus_mie & mie_meie;
    assign mtvec_o       = {mtvec[31:2], 2'b00};   // MODE = Direct
    assign mepc_o        = mepc;

    wire [31:0] mstatus_r = {24'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0};
    wire [31:0] mie_r     = {20'b0, mie_meie, 11'b0};
    wire [31:0] mip_r     = {20'b0, irq_i, 11'b0};

    always @(*) begin
        case (csr_addr_i)
            12'h300: csr_rdata_o = mstatus_r;
            12'h304: csr_rdata_o = mie_r;
            12'h305: csr_rdata_o = {mtvec[31:2], 2'b00};
            12'h341: csr_rdata_o = mepc;
            12'h342: csr_rdata_o = mcause;
            12'h344: csr_rdata_o = mip_r;
            default: csr_rdata_o = 32'b0;
        endcase
    end

    wire [31:0] wval = (csr_op_i == 2'b10) ? (csr_rdata_o | csr_wsrc_i) : csr_wsrc_i;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            mstatus_mie <= 1'b0; mstatus_mpie <= 1'b0; mie_meie <= 1'b0;
            mtvec <= 32'b0; mepc <= 32'b0; mcause <= 32'b0;
        end else if (trap_i) begin
            mepc         <= {trap_epc_i[31:2], 2'b00};
            mcause       <= 32'h8000_000B;       // interrupcao externa de maquina
            mstatus_mpie <= mstatus_mie;
            mstatus_mie  <= 1'b0;
        end else if (mret_i) begin
            mstatus_mie  <= mstatus_mpie;
            mstatus_mpie <= 1'b1;
        end else if (csr_we_i) begin
            case (csr_addr_i)
                12'h300: begin mstatus_mie <= wval[3]; mstatus_mpie <= wval[7]; end
                12'h304: mie_meie <= wval[11];
                12'h305: mtvec    <= {wval[31:2], 2'b00};
                12'h341: mepc     <= {wval[31:2], 2'b00};
                12'h342: mcause   <= wval;
                default: ;   // mip e CSRs inexistentes: escrita ignorada
            endcase
        end
    end
endmodule
