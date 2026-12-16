`timescale 1ns/1ps

module tb_dual_port_ram;
    reg clk = 0;
    always #5 clk = ~clk;

    reg         a_en, b_en;
    reg  [3:0]  a_we, b_we;
    reg  [13:0] a_addr, b_addr;
    reg  [31:0] a_wdata, b_wdata;
    wire [31:0] a_rdata, b_rdata;

    dual_port_ram dut (
        .clk_i(clk),
        .a_en_i(a_en), .a_we_i(a_we), .a_addr_i(a_addr),
        .a_wdata_i(a_wdata), .a_rdata_o(a_rdata),
        .b_en_i(b_en), .b_we_i(b_we), .b_addr_i(b_addr),
        .b_wdata_i(b_wdata), .b_rdata_o(b_rdata)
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

    // Aplica um ciclo: sinais já setados em negedge; amostra 1 ns após a borda de subida.
    task tick;
        begin @(posedge clk); #1; end
    endtask

    task idle;
        begin a_en = 0; a_we = 0; b_en = 0; b_we = 0; end
    endtask

    // ---------------- modelo de referência para o teste aleatório ----------------
    reg [31:0] model [0:63];
    reg [31:0] exp_a, exp_b;
    integer k, n, lane;

    initial begin
        $dumpfile("tb_dual_port_ram.vcd");
        $dumpvars(0, tb_dual_port_ram);
        a_addr = 0; a_wdata = 0; b_addr = 0; b_wdata = 0;
        idle();

        // 1) Memória inicia zerada (sem 'x' propagando para Core/DMA)
        @(negedge clk);
        a_en = 1; a_addr = 14'h0005;
        tick();
        check(a_rdata === 32'h0000_0000, "posicao nunca escrita le 0 (memoria inicializada)");

        // 2) Escrita pela A, leitura pela B no ciclo seguinte
        @(negedge clk);
        a_en = 1; a_we = 4'b1111; a_addr = 14'h0005; a_wdata = 32'h1122_3344;
        tick();
        check(a_rdata === 32'h0000_0000, "read-first: escrita na A retorna dado antigo na propria porta");
        @(negedge clk);
        idle(); b_en = 1; b_addr = 14'h0005;
        tick();
        check(b_rdata === 32'h1122_3344, "porta B le escrita feita pela porta A");

        // 3) Escrita parcial (bytes 0 e 2)
        @(negedge clk);
        idle(); a_en = 1; a_we = 4'b0101; a_addr = 14'h0005; a_wdata = 32'hAABB_CCDD;
        tick();
        @(negedge clk);
        idle(); b_en = 1; b_addr = 14'h0005;
        tick();
        check(b_rdata === 32'h11BB_33DD, "byte enables preservam bytes desabilitados");

        // 4) Cada lane individualmente pela porta B
        for (k = 0; k < 4; k = k + 1) begin
            @(negedge clk);
            idle(); b_en = 1; b_we = 4'b0001 << k; b_addr = 14'h0100; b_wdata = 32'hFFFF_FFFF;
            tick();
        end
        @(negedge clk);
        idle(); a_en = 1; a_addr = 14'h0100;
        tick();
        check(a_rdata === 32'hFFFF_FFFF, "4 escritas de byte pela B compoem a palavra");

        // 5) Enable=0 com we=1 NAO pode escrever
        @(negedge clk);
        idle(); a_en = 0; a_we = 4'b1111; a_addr = 14'h0100; a_wdata = 32'h0;
        b_en = 0; b_we = 4'b1111; b_addr = 14'h0100; b_wdata = 32'h0;
        tick();
        @(negedge clk);
        idle(); a_en = 1; a_addr = 14'h0100;
        tick();
        check(a_rdata === 32'hFFFF_FFFF, "escrita com en=0 e ignorada");

        // 6) Portas simultâneas em endereços distintos
        @(negedge clk);
        idle();
        a_en = 1; a_we = 4'b1111; a_addr = 14'h0010; a_wdata = 32'hAAAA_0001;
        b_en = 1; b_we = 4'b1111; b_addr = 14'h0020; b_wdata = 32'hBBBB_0002;
        tick();
        @(negedge clk);
        a_we = 0; a_addr = 14'h0020; b_we = 0; b_addr = 14'h0010;
        tick();
        check(a_rdata === 32'hBBBB_0002, "porta A acessa dado escrito pela porta B");
        check(b_rdata === 32'hAAAA_0001, "porta B acessa dado escrito pela porta A");

        // 7) Sem enable, saídas mantêm valor
        @(negedge clk);
        idle();
        tick();
        check(a_rdata === 32'hBBBB_0002 && b_rdata === 32'hAAAA_0001,
              "saidas mantidas quando as portas estao desabilitadas");

        // 8) Limites do espaço de endereços (0 e 0x3FFF)
        @(negedge clk);
        idle();
        a_en = 1; a_we = 4'b1111; a_addr = 14'h0000; a_wdata = 32'h0000_BEEF;
        b_en = 1; b_we = 4'b1111; b_addr = 14'h3FFF; b_wdata = 32'hDEAD_0000;
        tick();
        @(negedge clk);
        a_we = 0; a_addr = 14'h3FFF; b_we = 0; b_addr = 14'h0000;
        tick();
        check(a_rdata === 32'hDEAD_0000, "ultima palavra (0x3FFF) acessivel");
        check(b_rdata === 32'h0000_BEEF, "primeira palavra (0x0000) acessivel");

        // 9) Leitura de A durante escrita de B na mesma palavra: retorna dado antigo
        @(negedge clk);
        idle();
        a_en = 1; a_we = 0; a_addr = 14'h0010;
        b_en = 1; b_we = 4'b1111; b_addr = 14'h0010; b_wdata = 32'h1234_ABCD;
        tick();
        check(a_rdata === 32'hAAAA_0001, "leitura A durante escrita B (mesma palavra) retorna dado antigo");
        @(negedge clk);
        idle(); a_en = 1; a_addr = 14'h0010;
        tick();
        check(a_rdata === 32'h1234_ABCD, "escrita da B persistiu");

        // 10) Colisão de escrita (o árbitro evita isso): B vence byte a byte
        @(negedge clk);
        idle();
        a_en = 1; a_we = 4'b1111; a_addr = 14'h0030; a_wdata = 32'hAAAA_AAAA;
        b_en = 1; b_we = 4'b0011; b_addr = 14'h0030; b_wdata = 32'hBBBB_BBBB;
        tick();
        @(negedge clk);
        idle(); a_en = 1; a_addr = 14'h0030;
        tick();
        check(a_rdata === 32'hAAAA_BBBB, "colisao de escrita: porta B tem prioridade nos bytes que escreve");

        // 11) Teste aleatório contra modelo (endereços 0..63 para forçar interação)
        for (k = 0; k < 64; k = k + 1) model[k] = 32'h0;
        // pré-zera a região na RAM (já zerada na simulação) e sincroniza o modelo com o estado atual
        for (k = 0; k < 64; k = k + 1) begin
            @(negedge clk); idle(); a_en = 1; a_we = 4'b1111; a_addr = k; a_wdata = 32'h0;
            tick();
        end
        exp_a = a_rdata; exp_b = b_rdata;
        for (n = 0; n < 5000; n = n + 1) begin
            @(negedge clk);
            a_en = $urandom_range(0,1); b_en = $urandom_range(0,1);
            a_we = $urandom_range(0,15); b_we = $urandom_range(0,15);
            a_addr = $urandom_range(0,63); b_addr = $urandom_range(0,63);
            a_wdata = $urandom; b_wdata = $urandom;
            // modelo: leituras com valor antigo, depois escritas A e B (B por último)
            if (a_en) exp_a = model[a_addr];
            if (b_en) exp_b = model[b_addr];
            if (a_en) for (lane = 0; lane < 4; lane = lane + 1)
                if (a_we[lane]) model[a_addr][lane*8 +: 8] = a_wdata[lane*8 +: 8];
            if (b_en) for (lane = 0; lane < 4; lane = lane + 1)
                if (b_we[lane]) model[b_addr][lane*8 +: 8] = b_wdata[lane*8 +: 8];
            tick();
            check(a_rdata === exp_a, "aleatorio: a_rdata difere do modelo");
            check(b_rdata === exp_b, "aleatorio: b_rdata difere do modelo");
        end

        if (errors == 0) $display("PASS: tb_dual_port_ram");
        else             $display("FAIL: tb_dual_port_ram com %0d erro(s)", errors);
        $finish;
    end
endmodule
