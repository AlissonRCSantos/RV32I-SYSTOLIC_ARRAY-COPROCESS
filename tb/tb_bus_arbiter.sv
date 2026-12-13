`timescale 1ns/1ps

module tb_bus_arbiter;
    reg         core_req, core_we;
    reg  [3:0]  core_be;
    reg  [15:0] core_addr;
    reg  [31:0] core_wdata;
    wire [31:0] core_rdata;
    wire        core_ready;

    reg         dma_req, dma_we;
    reg  [3:0]  dma_be;
    reg  [31:0] dma_addr, dma_wdata;
    wire [31:0] dma_rdata;
    wire        dma_ready;

    wire        ram_a_en, ram_b_en;
    wire [3:0]  ram_a_we, ram_b_we;
    wire [13:0] ram_a_addr, ram_b_addr;
    wire [31:0] ram_a_wdata, ram_b_wdata;
    reg  [31:0] ram_a_rdata, ram_b_rdata;

    bus_arbiter dut (
        .core_req_i(core_req), .core_we_i(core_we), .core_be_i(core_be),
        .core_addr_i(core_addr), .core_wdata_i(core_wdata),
        .core_rdata_o(core_rdata), .core_ready_o(core_ready),
        .dma_req_i(dma_req), .dma_we_i(dma_we), .dma_be_i(dma_be),
        .dma_addr_i(dma_addr), .dma_wdata_i(dma_wdata),
        .dma_rdata_o(dma_rdata), .dma_ready_o(dma_ready),
        .ram_a_en_o(ram_a_en), .ram_a_we_o(ram_a_we),
        .ram_a_addr_o(ram_a_addr), .ram_a_wdata_o(ram_a_wdata),
        .ram_a_rdata_i(ram_a_rdata),
        .ram_b_en_o(ram_b_en), .ram_b_we_o(ram_b_we),
        .ram_b_addr_o(ram_b_addr), .ram_b_wdata_o(ram_b_wdata),
        .ram_b_rdata_i(ram_b_rdata)
    );

    integer errors = 0;

    // Mensagem com 64 caracteres (o original, [255:0], truncava textos > 32 chars).
    task check(input condition, input [8*64-1:0] message);
        begin
            if (condition !== 1'b1) begin
                $display("[%0t] FAIL: %0s", $time, message);
                errors = errors + 1;
            end
        end
    endtask

    // Verifica TODAS as saídas contra a especificação para o estado atual das entradas.
    reg exp_conflict;
    task check_all(input [8*64-1:0] tag);
        begin
            exp_conflict = core_req && core_we && dma_req && dma_we &&
                           (core_addr[15:2] == dma_addr[15:2]);
            check(core_ready === !exp_conflict,                        tag);
            check(dma_ready  === 1'b1,                                 tag);
            check(ram_a_en   === (core_req && !exp_conflict),          tag);
            check(ram_a_we   === ((core_req && core_we && !exp_conflict) ? core_be : 4'b0), tag);
            check(ram_a_addr === core_addr[15:2],                      tag);
            check(ram_a_wdata=== core_wdata,                           tag);
            check(ram_b_en   === dma_req,                              tag);
            check(ram_b_we   === ((dma_req && dma_we) ? dma_be : 4'b0), tag);
            check(ram_b_addr === dma_addr[15:2],                       tag);
            check(ram_b_wdata=== dma_wdata,                            tag);
            check(core_rdata === ram_a_rdata,                          tag);
            check(dma_rdata  === ram_b_rdata,                          tag);
        end
    endtask

    integer i;
    reg [1:0] lowbits;

    initial begin
        $dumpfile("tb_bus_arbiter.vcd");
        $dumpvars(0, tb_bus_arbiter);
        core_req = 0; core_we = 0; core_be = 0; core_addr = 0; core_wdata = 0;
        dma_req  = 0; dma_we  = 0; dma_be  = 0; dma_addr  = 0; dma_wdata  = 0;
        ram_a_rdata = 32'h1234_5678; ram_b_rdata = 32'hCAFE_BABE;
        #10;
        check(dma_ready && core_ready, "ready deve ficar alto sem conflito");
        check(!ram_a_en && !ram_b_en,  "portas desabilitadas sem requisicoes");
        check_all("repouso");

        // Leitura simultânea na mesma palavra
        core_req = 1; core_we = 0; core_addr = 16'h004C;
        dma_req  = 1; dma_we  = 0; dma_addr  = 32'h0000_004C;
        #10;
        check(ram_a_en && ram_b_en, "leituras simultaneas habilitam ambas as portas");
        check(core_ready && dma_ready, "leituras simultaneas nao causam stall");
        check(ram_a_addr == 14'h0013 && ram_b_addr == 14'h0013,
              "enderecos em bytes convertidos para palavra");
        check(core_rdata == 32'h1234_5678 && dma_rdata == 32'hCAFE_BABE,
              "dados de leitura encaminhados aos mestres");
        check_all("leitura/leitura");

        // Conflito de escrita: DMA vence
        core_we = 1; core_be = 4'b1111; core_wdata = 32'h1111_2222;
        dma_we  = 1; dma_be  = 4'b0101; dma_wdata  = 32'hAAAA_5555;
        #10;
        check(!core_ready && dma_ready, "conflito de escrita trava somente o Core");
        check(!ram_a_en && ram_a_we == 4'b0000, "escrita do Core bloqueada");
        check(ram_b_en && ram_b_we == 4'b0101, "escrita do DMA mantida");
        check(ram_b_wdata == 32'hAAAA_5555, "dado do DMA encaminhado");
        check_all("conflito");

        // Conflito: palavras iguais com bytes diferentes dentro da palavra (addr[1:0])
        core_addr = 16'h004D; dma_addr = 32'h0000_004E;
        #10;
        check(!core_ready, "conflito e por palavra (addr[1:0] ignorado)");

        // Bits altos do endereço do DMA (>16) não participam do conflito
        core_addr = 16'h004C; dma_addr = 32'hABCD_004C;
        #10;
        check(!core_ready, "bits [31:16] do DMA ignorados na comparacao");
        check_all("bits altos DMA");

        // Palavras vizinhas não conflitam
        dma_addr = 32'h0000_0050;
        #10;
        check(core_ready && ram_a_en && ram_a_we == 4'b1111, "palavras vizinhas nao conflitam");

        // Core escreve, DMA lê na mesma palavra: sem stall
        dma_addr = 32'h0000_004C; dma_we = 0;
        #10;
        check(core_ready && ram_a_we == 4'b1111 && ram_b_we == 4'b0000,
              "Core escreve + DMA le na mesma palavra: sem stall");

        // Core lê, DMA escreve na mesma palavra: sem stall
        core_we = 0; dma_we = 1;
        #10;
        check(core_ready && ram_a_we == 4'b0000 && ram_b_we == 4'b0101,
              "Core le + DMA escreve na mesma palavra: sem stall");

        // DMA libera o endereço: escrita do Core prossegue
        core_we = 1; dma_we = 1; #10;
        check(!core_ready, "reestabelece conflito");
        dma_req = 0;
        #10;
        check(core_ready && ram_a_en && ram_a_we == 4'b1111, "Core prossegue apos liberar conflito");
        check(!ram_b_en && ram_b_we == 4'b0000, "porta B desabilitada sem req DMA");

        // Core sem req não conflita mesmo com we=1
        dma_req = 1; core_req = 0; core_we = 1;
        #10;
        check(core_ready && !ram_a_en && ram_a_we == 4'b0000, "core_req=0 nunca gera conflito");

        // Endereços diferentes em paralelo
        core_req = 1; dma_addr = 32'h0000_0080; core_addr = 16'h004C;
        #10;
        check(core_ready && ram_a_en && ram_b_en, "escritas em enderecos diferentes seguem em paralelo");
        check(ram_a_we == 4'b1111 && ram_b_we == 4'b0101, "mascaras independentes nas portas");

        // Varredura aleatória completa contra a especificação
        for (i = 0; i < 5000; i = i + 1) begin
            core_req = $urandom; core_we = $urandom; core_be = $urandom;
            dma_req  = $urandom; dma_we  = $urandom; dma_be  = $urandom;
            core_wdata = $urandom; dma_wdata = $urandom;
            ram_a_rdata = $urandom; ram_b_rdata = $urandom;
            dma_addr = $urandom;
            // 50% das vezes força a mesma palavra para exercitar o conflito
            lowbits   = $urandom;
            core_addr = $urandom_range(0,1) ? (dma_addr[15:0] ^ {14'b0, lowbits}) : $urandom;
            #5;
            check_all("aleatorio");
        end

        if (errors == 0) $display("PASS: tb_bus_arbiter");
        else             $display("FAIL: tb_bus_arbiter com %0d erro(s)", errors);
        $finish;
    end
endmodule
