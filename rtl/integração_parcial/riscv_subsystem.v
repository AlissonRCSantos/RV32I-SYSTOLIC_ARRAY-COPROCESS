`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// riscv_subsystem - core_rv32i + memory_decoder + bus_arbiter + dual_port_ram (64 KB)
//   Porta A da RAM : core (via decoder/arbiter)      Porta B : DMA (porta nativa exposta)
//   MMIO 0x1000_00xx : porta do Coprocessador exposta (nativa req/we/be/addr/wdata/rdata/ready)
//   IMEM (Harvard) : portas imem_* expostas (ROM de firmware fica fora)
// -----------------------------------------------------------------------------
module riscv_subsystem #(
    parameter IMEM_SYNC = 0,
    parameter RAM_INIT_FILE = ""
) (
    input  wire        clk_i,
    input  wire        rst_n_i,

    output wire        imem_en_o,
    output wire [31:0] imem_addr_o,
    input  wire [31:0] imem_rdata_i,

    input  wire        irq_i,

    // DMA (mestre da Porta B)
    input  wire        dma_req_i,
    input  wire        dma_we_i,
    input  wire [3:0]  dma_be_i,
    input  wire [31:0] dma_addr_i,
    input  wire [31:0] dma_wdata_i,
    output wire [31:0] dma_rdata_o,
    output wire        dma_ready_o,

    // MMIO do coprocessador (core -> coproc)
    output wire        coproc_req_o,
    output wire        coproc_we_o,
    output wire [3:0]  coproc_be_o,
    output wire [7:0]  coproc_addr_o,
    output wire [31:0] coproc_wdata_o,
    input  wire [31:0] coproc_rdata_i,
    input  wire        coproc_ready_i,

    output wire        addr_err_o
);
    // core <-> decoder
    wire        dmem_req, dmem_we, dmem_ready;
    wire [3:0]  dmem_be;
    wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;
    // decoder <-> arbiter
    wire        dec_req, dec_we, dec_ready, arb_core_ready;
    wire [3:0]  dec_be;
    wire [15:0] dec_addr;
    wire [31:0] dec_wdata, dec_rdata;
    // arbiter <-> RAM
    wire        a_en, b_en;
    wire [3:0]  a_we, b_we;
    wire [13:0] a_addr, b_addr;
    wire [31:0] a_wdata, b_wdata, a_rdata, b_rdata;

    core_rv32i #(.IMEM_SYNC(IMEM_SYNC)) u_core (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .imem_en_o(imem_en_o), .imem_addr_o(imem_addr_o), .imem_rdata_i(imem_rdata_i),
        .dmem_req_o(dmem_req), .dmem_we_o(dmem_we), .dmem_be_o(dmem_be),
        .dmem_addr_o(dmem_addr), .dmem_wdata_o(dmem_wdata),
        .dmem_rdata_i(dmem_rdata), .dmem_ready_i(dmem_ready), .irq_i(irq_i));

    memory_decoder u_decoder (
        .dmem_req_i(dmem_req), .dmem_we_i(dmem_we), .dmem_be_i(dmem_be),
        .dmem_addr_i(dmem_addr), .dmem_wdata_i(dmem_wdata),
        .dmem_rdata_o(dmem_rdata), .dmem_ready_o(dmem_ready),
        .ram_req_o(dec_req), .ram_we_o(dec_we), .ram_be_o(dec_be), .ram_addr_o(dec_addr),
        .ram_wdata_o(dec_wdata), .ram_rdata_i(dec_rdata), .ram_ready_i(dec_ready),
        .coproc_req_o(coproc_req_o), .coproc_we_o(coproc_we_o), .coproc_be_o(coproc_be_o),
        .coproc_addr_o(coproc_addr_o), .coproc_wdata_o(coproc_wdata_o),
        .coproc_rdata_i(coproc_rdata_i), .coproc_ready_i(coproc_ready_i),
        .addr_err_o(addr_err_o));

    ram_read_latency_adapter u_lat (.clk_i(clk_i), .rst_n_i(rst_n_i),
        .req_i(dec_req), .we_i(dec_we), .arb_ready_i(arb_core_ready), .ready_o(dec_ready));

    bus_arbiter #(.RAM_ADDR_WIDTH(14), .DATA_WIDTH(32)) u_arbiter (
        .core_req_i(dec_req), .core_we_i(dec_we), .core_be_i(dec_be),
        .core_addr_i(dec_addr), .core_wdata_i(dec_wdata),
        .core_rdata_o(dec_rdata), .core_ready_o(arb_core_ready),
        .dma_req_i(dma_req_i), .dma_we_i(dma_we_i), .dma_be_i(dma_be_i),
        .dma_addr_i(dma_addr_i), .dma_wdata_i(dma_wdata_i),
        .dma_rdata_o(dma_rdata_o), .dma_ready_o(dma_ready_o),
        .ram_a_en_o(a_en), .ram_a_we_o(a_we), .ram_a_addr_o(a_addr),
        .ram_a_wdata_o(a_wdata), .ram_a_rdata_i(a_rdata),
        .ram_b_en_o(b_en), .ram_b_we_o(b_we), .ram_b_addr_o(b_addr),
        .ram_b_wdata_o(b_wdata), .ram_b_rdata_i(b_rdata));

    dual_port_ram #(.ADDR_WIDTH(14), .DATA_WIDTH(32), .INIT_FILE(RAM_INIT_FILE)) u_ram (
        .clk_i(clk_i),
        .a_en_i(a_en), .a_we_i(a_we), .a_addr_i(a_addr), .a_wdata_i(a_wdata), .a_rdata_o(a_rdata),
        .b_en_i(b_en), .b_we_i(b_we), .b_addr_i(b_addr), .b_wdata_i(b_wdata), .b_rdata_o(b_rdata));
endmodule
