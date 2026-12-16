`timescale 1ns/1ps

// Testbench autoverificável do memory_front_end com o dma_controller real, RAM dual-port síncrona
// e modelo do Coprocessador (MMIO com wait states e escravo AXI4-Lite com esperas aleatórias).
module tb_memory_front_end;
    reg  clk_i;
    reg  rst_n_i;
    reg  core_dmem_req_i;
    reg  core_dmem_we_i;
    reg  [3:0] core_dmem_be_i;
    reg  [31:0] core_dmem_addr_i;
    reg  [31:0] core_dmem_wdata_i;
    wire [31:0] core_dmem_rdata_o;
    wire core_dmem_ready_o;
    wire addr_err_o;
    wire ram_a_en_o;
    wire [3:0] ram_a_we_o;
    wire [13:0] ram_a_addr_o;
    wire [31:0] ram_a_wdata_o;
    wire [31:0] ram_a_rdata_i;
    wire ram_b_en_o;
    wire [3:0] ram_b_we_o;
    wire [13:0] ram_b_addr_o;
    wire [31:0] ram_b_wdata_o;
    wire [31:0] ram_b_rdata_i;
    wire coproc_cfg_req_o;
    wire coproc_cfg_we_o;
    wire [3:0] coproc_cfg_be_o;
    wire [7:0] coproc_cfg_addr_o;
    wire [31:0] coproc_cfg_wdata_o;
    wire [31:0] coproc_cfg_rdata_i;
    wire coproc_cfg_ready_i;
    reg  dma_cfg_req_i;
    reg  dma_cfg_we_i;
    reg  [3:0] dma_cfg_be_i;
    reg  [7:0] dma_cfg_addr_i;
    reg  [31:0] dma_cfg_wdata_i;
    wire [31:0] dma_cfg_rdata_o;
    wire dma_cfg_ready_o;
    wire [31:0] m_axi_awaddr;
    wire [2:0] m_axi_awprot;
    wire m_axi_awvalid;
    wire m_axi_awready;
    wire [31:0] m_axi_wdata;
    wire [3:0] m_axi_wstrb;
    wire m_axi_wvalid;
    wire m_axi_wready;
    wire [1:0] m_axi_bresp;
    wire m_axi_bvalid;
    wire m_axi_bready;
    wire [31:0] m_axi_araddr;
    wire [2:0] m_axi_arprot;
    wire m_axi_arvalid;
    wire m_axi_arready;
    wire [31:0] m_axi_rdata;
    wire [1:0] m_axi_rresp;
    wire m_axi_rvalid;
    wire m_axi_rready;

    memory_front_end dut (
        .clk_i(clk_i), .rst_n_i(rst_n_i), .core_dmem_req_i(core_dmem_req_i),
        .core_dmem_we_i(core_dmem_we_i), .core_dmem_be_i(core_dmem_be_i), .core_dmem_addr_i(core_dmem_addr_i),
        .core_dmem_wdata_i(core_dmem_wdata_i), .core_dmem_rdata_o(core_dmem_rdata_o), .core_dmem_ready_o(core_dmem_ready_o),
        .addr_err_o(addr_err_o), .ram_a_en_o(ram_a_en_o), .ram_a_we_o(ram_a_we_o),
        .ram_a_addr_o(ram_a_addr_o), .ram_a_wdata_o(ram_a_wdata_o), .ram_a_rdata_i(ram_a_rdata_i),
        .ram_b_en_o(ram_b_en_o), .ram_b_we_o(ram_b_we_o), .ram_b_addr_o(ram_b_addr_o),
        .ram_b_wdata_o(ram_b_wdata_o), .ram_b_rdata_i(ram_b_rdata_i), .coproc_cfg_req_o(coproc_cfg_req_o),
        .coproc_cfg_we_o(coproc_cfg_we_o), .coproc_cfg_be_o(coproc_cfg_be_o), .coproc_cfg_addr_o(coproc_cfg_addr_o),
        .coproc_cfg_wdata_o(coproc_cfg_wdata_o), .coproc_cfg_rdata_i(coproc_cfg_rdata_i), .coproc_cfg_ready_i(coproc_cfg_ready_i),
        .dma_cfg_req_i(dma_cfg_req_i), .dma_cfg_we_i(dma_cfg_we_i), .dma_cfg_be_i(dma_cfg_be_i),
        .dma_cfg_addr_i(dma_cfg_addr_i), .dma_cfg_wdata_i(dma_cfg_wdata_i), .dma_cfg_rdata_o(dma_cfg_rdata_o),
        .dma_cfg_ready_o(dma_cfg_ready_o), .m_axi_awaddr(m_axi_awaddr), .m_axi_awprot(m_axi_awprot),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready), .m_axi_wdata(m_axi_wdata),
        .m_axi_wstrb(m_axi_wstrb), .m_axi_wvalid(m_axi_wvalid), .m_axi_wready(m_axi_wready),
        .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(m_axi_bready),
        .m_axi_araddr(m_axi_araddr), .m_axi_arprot(m_axi_arprot), .m_axi_arvalid(m_axi_arvalid),
        .m_axi_arready(m_axi_arready), .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp),
        .m_axi_rvalid(m_axi_rvalid), .m_axi_rready(m_axi_rready));

    initial clk_i = 0;
    always #5 clk_i = ~clk_i;

    integer errors = 0, checks = 0, stalls = 0, lat = 0, i;
    reg [1:0] resp = 2'b00;
    reg [31:0] got;
    task expect_eq(input [31:0] g, input [31:0] e, input [8*28-1:0] what); begin
        checks = checks + 1;
        if (g !== e) begin errors = errors + 1; $display("FAIL: %0s: obtido %h, esperado %h", what, g, e); end
    end endtask

    // ---- RAM dual-port síncrona
    reg [31:0] ram [0:16383]; reg [31:0] qa, qb; integer k;
    assign ram_a_rdata_i = qa; assign ram_b_rdata_i = qb;
    always @(posedge clk_i) begin
        if (ram_a_en_o) begin qa <= ram[ram_a_addr_o];
            for (k = 0; k < 4; k = k + 1) if (ram_a_we_o[k]) ram[ram_a_addr_o][8*k +: 8] <= ram_a_wdata_o[8*k +: 8]; end
        if (ram_b_en_o) begin qb <= ram[ram_b_addr_o];
            for (k = 0; k < 4; k = k + 1) if (ram_b_we_o[k]) ram[ram_b_addr_o][8*k +: 8] <= ram_b_wdata_o[8*k +: 8]; end
        if (rst_n_i && |ram_a_we_o && |ram_b_we_o && ram_a_addr_o == ram_b_addr_o) begin
            errors = errors + 1; $display("FAIL: escrita dupla na palavra %h", ram_a_addr_o); end
        if (rst_n_i && core_dmem_req_i && !core_dmem_ready_o && ram_b_en_o && |ram_b_we_o) stalls = stalls + 1;
    end

    // ---- MMIO do coprocessador, 2 wait states
    reg [31:0] mmio [0:63]; reg [1:0] ws;
    assign coproc_cfg_ready_i = (ws == 2); assign coproc_cfg_rdata_i = mmio[coproc_cfg_addr_o[7:2]];
    always @(posedge clk_i or negedge rst_n_i)
        if (!rst_n_i) ws <= 0;
        else if (coproc_cfg_req_o) begin
            ws <= coproc_cfg_ready_i ? 0 : ws + 1;
            if (coproc_cfg_ready_i && coproc_cfg_we_o) mmio[coproc_cfg_addr_o[7:2]] <= coproc_cfg_wdata_o;
        end else ws <= 0;

    // ---- Slave AXI4-Lite
    reg [31:0] axm [0:255]; reg [31:0] awa, wda, rd; reg awf, wf, bv, rv, g0, g1, g2;
    assign m_axi_awready = !awf && g0; assign m_axi_wready = !wf && g1; assign m_axi_arready = !rv && g2;
    assign m_axi_bvalid = bv; assign m_axi_bresp = resp; assign m_axi_rvalid = rv; assign m_axi_rresp = resp; assign m_axi_rdata = rd;
    always @(posedge clk_i or negedge rst_n_i)
        if (!rst_n_i) begin awf<=0; wf<=0; bv<=0; rv<=0; g0<=0; g1<=0; g2<=0; end
        else begin
            g0 <= $random; g1 <= $random; g2 <= $random;
            if (m_axi_awvalid && m_axi_awready) begin awf <= 1; awa <= m_axi_awaddr; end
            if (m_axi_wvalid && m_axi_wready) begin wf <= 1; wda <= m_axi_wdata; end
            if (awf && wf && !bv) begin axm[awa[9:2]] <= wda; bv <= 1; end
            if (bv && m_axi_bready) begin bv <= 0; awf <= 0; wf <= 0; end
            if (m_axi_arvalid && m_axi_arready) begin rv <= 1; rd <= axm[m_axi_araddr[9:2]]; end
            if (rv && m_axi_rready) rv <= 0;
        end

    // ---- BFM do Core: mantém o pedido estável até ready
    task core_access(input w, input [31:0] a, input [31:0] d, input [3:0] b); reg ok; begin
        @(negedge clk_i); core_dmem_req_i = 1; core_dmem_we_i = w; core_dmem_addr_i = a;
        core_dmem_wdata_i = d; core_dmem_be_i = b; ok = 0; lat = 0;
        while (!ok) begin #4; lat = lat + 1; ok = core_dmem_ready_o; got = core_dmem_rdata_o; @(negedge clk_i); end
        core_dmem_req_i = 0; core_dmem_we_i = 0;
    end endtask
    // ---- BFM do coprocessador configurando o DMA
    task cfg(input w, input [7:0] a, input [31:0] d); begin
        @(negedge clk_i); dma_cfg_req_i = 1; dma_cfg_we_i = w; dma_cfg_addr_i = a; dma_cfg_wdata_i = d;
        #4 while (!dma_cfg_ready_o) @(negedge clk_i) #4; got = dma_cfg_rdata_o;
        @(negedge clk_i); dma_cfg_req_i = 0; dma_cfg_we_i = 0;
    end endtask
    task dma_start(input dir, input [31:0] m, input [31:0] x, input [31:0] n); begin
        cfg(1, 8'h08, m); cfg(1, 8'h0C, x); cfg(1, 8'h10, n); cfg(1, 8'h00, {29'd0, 1'b1, dir, 1'b1});
    end endtask
    task dma_wait(input [31:0] st); integer t; begin
        t = 0; got = 0;
        while (!got[1] && t < 2000) begin cfg(0, 8'h04, 0); t = t + 1; end
        expect_eq(got, st, "STATUS do DMA");
        cfg(1, 8'h04, 32'h6); cfg(0, 8'h04, 0); expect_eq(got, 0, "STATUS limpo (W1C)");
    end endtask

    initial begin
        $dumpfile("tb_memory_front_end.vcd"); $dumpvars(0, tb_memory_front_end);
        rst_n_i = 0; {core_dmem_req_i, core_dmem_we_i, dma_cfg_req_i, dma_cfg_we_i} = 0;
        core_dmem_be_i = 0; core_dmem_addr_i = 0; core_dmem_wdata_i = 0;
        dma_cfg_be_i = 4'hF; dma_cfg_addr_i = 0; dma_cfg_wdata_i = 0;
        for (i = 0; i < 16384; i = i + 1) ram[i] = 0;
        for (i = 0; i < 256; i = i + 1) axm[i] = 0;
        repeat (3) @(negedge clk_i); rst_n_i = 1;

        // 1. Core -> RAM, com extremos e byte-enable
        core_access(1, 32'h0000_0000, 32'h11223344, 4'hF); core_access(1, 32'h0000_FFFC, 32'hCAFEBABE, 4'hF);
        core_access(1, 32'h0000_0000, 32'hAABBCCDD, 4'b0010);
        core_access(0, 32'h0000_0000, 0, 4'hF); expect_eq(got, 32'h1122CC44, "byte-enable");
        expect_eq(lat, 2, "load da RAM leva 2 ciclos");
        core_access(0, 32'h0000_FFFC, 0, 4'hF); expect_eq(got, 32'hCAFEBABE, "fim da RAM");

        // 2. Core -> MMIO com wait states, sem tocar a RAM
        core_access(1, 32'h1000_0010, 32'h0000_0008, 4'hF);
        core_access(0, 32'h1000_0010, 0, 4'hF); expect_eq(got, 32'h8, "MMIO"); expect_eq(lat, 3, "MMIO respeita wait states");
        expect_eq(ram[4], 0, "MMIO isolado da RAM");

        // 3. Endereço inválido: não trava, devolve 0 e sinaliza erro
        @(negedge clk_i); core_dmem_req_i = 1; core_dmem_addr_i = 32'h2000_0000; #1;
        expect_eq({29'd0, core_dmem_ready_o, addr_err_o, ram_a_en_o | coproc_cfg_req_o}, 3'b110, "endereco invalido");
        expect_eq(core_dmem_rdata_o, 0, "rdata invalido"); @(negedge clk_i); core_dmem_req_i = 0; #1;
        expect_eq({30'd0, core_dmem_ready_o, addr_err_o}, 2'b10, "repouso");

        // 4. DMA: RAM -> coprocessador, com o Core usando outra região
        for (i = 0; i < 16; i = i + 1) ram[256 + i] = 32'hA000_0000 + i;
        dma_start(0, 32'h400, 32'h0, 16);
        for (i = 0; i < 20; i = i + 1) core_access(1, 32'h2000 + 4*i, 32'h5000 + i, 4'hF);
        expect_eq(stalls, 0, "sem stall em enderecos distintos"); dma_wait(32'h2);
        for (i = 0; i < 16; i = i + 1) expect_eq(axm[i], 32'hA000_0000 + i, "RAM->AXI");
        for (i = 0; i < 20; i = i + 1) expect_eq(ram[2048 + i], 32'h5000 + i, "Core em paralelo");

        // 5. DMA: coprocessador -> RAM
        for (i = 0; i < 16; i = i + 1) axm[64 + i] = 32'hC000_0000 + i;
        dma_start(1, 32'h800, 32'h100, 16); dma_wait(32'h2);
        for (i = 0; i < 16; i = i + 1) expect_eq(ram[512 + i], 32'hC000_0000 + i, "AXI->RAM");

        // Leitura de C pelo Core após o fim do DMA
        core_access(0, 32'h0000_083C, 0, 4'hF); expect_eq(got, 32'hC000_000F, "Core le C");

        // Erro no AXI chega ao STATUS do DMA nos dois sentidos
        resp = 2'b10;
        dma_start(0, 32'h400, 32'h0, 4); dma_wait(32'h6);
        dma_start(1, 32'hA00, 32'h100, 4); dma_wait(32'h6); expect_eq(ram[640], 0, "erro nao escreve na RAM");
        resp = 2'b00;

        // 6. Conflito: Core insiste na palavra que o DMA vai escrever
        dma_start(1, 32'h900, 32'h100, 1);
        for (i = 0; i < 40; i = i + 1) begin
            @(negedge clk_i); core_dmem_req_i = 1; core_dmem_we_i = 1; core_dmem_be_i = 4'hF;
            core_dmem_addr_i = 32'h900; core_dmem_wdata_i = 32'hB0B0_0000; #4;
            if (!core_dmem_ready_o) begin
                expect_eq({ram_a_en_o, ram_a_we_o, ram_b_we_o}, 9'h00F, "prioridade do DMA");
                @(posedge clk_i); #1 expect_eq(ram[576], 32'hC000_0000, "dado do DMA gravado");
                @(posedge clk_i); #1 expect_eq(ram[576], 32'hB0B0_0000, "Core grava em T+1");
            end
        end
        core_dmem_req_i = 0; core_dmem_we_i = 0;
        expect_eq(stalls, 1, "exatamente 1 stall");

        if (errors == 0) $display("PASS: tb_memory_front_end (%0d verificacoes)", checks);
        else             $display("FAIL: tb_memory_front_end com %0d erro(s)", errors);
        $finish;
    end
    initial begin #2000000 $display("FAIL: timeout"); $finish; end
endmodule
