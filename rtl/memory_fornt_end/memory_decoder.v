`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// memory_decoder - decodificador combinacional de dados do Core (spec: Decodificador de Memoria)
//   0x0000_0000-0x0000_FFFF : Dual-Port RAM (via bus_arbiter, Porta A)
//   0x1000_0000-0x1000_00FF : MMIO do Coprocessador
//   demais                  : nao mapeado -> rdata=0, ready=1, addr_err=1 (sem deadlock)
// -----------------------------------------------------------------------------
module memory_decoder (
    input  wire        dmem_req_i,
    input  wire        dmem_we_i,
    input  wire [3:0]  dmem_be_i,
    input  wire [31:0] dmem_addr_i,
    input  wire [31:0] dmem_wdata_i,
    output reg  [31:0] dmem_rdata_o,
    output reg         dmem_ready_o,

    output wire        ram_req_o,
    output wire        ram_we_o,
    output wire [3:0]  ram_be_o,
    output wire [15:0] ram_addr_o,
    output wire [31:0] ram_wdata_o,
    input  wire [31:0] ram_rdata_i,
    input  wire        ram_ready_i,

    output wire        coproc_req_o,
    output wire        coproc_we_o,
    output wire [3:0]  coproc_be_o,
    output wire [7:0]  coproc_addr_o,
    output wire [31:0] coproc_wdata_o,
    input  wire [31:0] coproc_rdata_i,
    input  wire        coproc_ready_i,

    output wire        addr_err_o
);
    wire sel_ram    = (dmem_addr_i[31:16] == 16'h0000);
    wire sel_coproc = (dmem_addr_i[31:8]  == 24'h100000);
    wire sel_err    = dmem_req_i && !sel_ram && !sel_coproc;

    assign ram_req_o      = dmem_req_i && sel_ram;
    assign ram_we_o       = dmem_we_i;
    assign ram_be_o       = dmem_be_i;
    assign ram_addr_o     = dmem_addr_i[15:0];
    assign ram_wdata_o    = dmem_wdata_i;

    assign coproc_req_o   = dmem_req_i && sel_coproc;
    assign coproc_we_o    = dmem_we_i;
    assign coproc_be_o    = dmem_be_i;
    assign coproc_addr_o  = dmem_addr_i[7:0];
    assign coproc_wdata_o = dmem_wdata_i;

    assign addr_err_o     = sel_err;

    always @(*) begin
        if (!dmem_req_i)      begin dmem_rdata_o = 32'h0;           dmem_ready_o = 1'b1;           end
        else if (sel_ram)     begin dmem_rdata_o = ram_rdata_i;     dmem_ready_o = ram_ready_i;    end
        else if (sel_coproc)  begin dmem_rdata_o = coproc_rdata_i;  dmem_ready_o = coproc_ready_i; end
        else                  begin dmem_rdata_o = 32'h0;           dmem_ready_o = 1'b1;           end
    end
endmodule
