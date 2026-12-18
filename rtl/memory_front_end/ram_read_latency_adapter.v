`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// ram_read_latency_adapter
// A dual_port_ram tem leitura SINCRONA (dado so no ciclo seguinte ao da requisicao),
// enquanto o protocolo do core amostra rdata no ciclo em que ready=1. Este adaptador
// concilia os dois: LOAD  -> 1 ciclo de espera (ready=0), depois ready=1 com rdata valido
//                   STORE -> ready = ready do bus_arbiter (0 so em conflito de escrita)
// O core mantem req/addr estaveis enquanto ready=0, entao a RAM le o mesmo endereco
// nos dois ciclos. Nenhum modulo das specs e alterado.
// -----------------------------------------------------------------------------
module ram_read_latency_adapter (
    input  wire clk_i,
    input  wire rst_n_i,
    input  wire req_i,
    input  wire we_i,
    input  wire arb_ready_i,   // core_ready_o do bus_arbiter
    output wire ready_o
);
    reg rd_phase;
    always @(posedge clk_i or negedge rst_n_i)
        if (!rst_n_i) rd_phase <= 1'b0;
        else          rd_phase <= req_i && !we_i && !rd_phase;

    assign ready_o = !req_i ? 1'b1 : (we_i ? arb_ready_i : rd_phase);
endmodule
