`timescale 1ns/1ps
// tb_riscv_subsystem - testbench do top integrado (core + decoder + arbiter + dual_port_ram)
// MMIO (porta do coprocessador): 0x1000_0004 W limpa irq | 0x1000_0008 W resultado (1=PASS) | 0x1000_000C W print
// Plusargs: +PROGRAM_HEX +DUMP +STALL=<pct ready MMIO> +IRQ_AT +IRQ_GAP +IRQ_N +MAXCYC +DMA_NOISE (DMA acessa 0x2000..0x2FFF) +VCD
module tb_riscv_subsystem;
    parameter IMEM_SYNC = 0;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    wire        imem_en; wire [31:0] imem_addr; reg [31:0] imem_rdata;
    reg         irq;
    reg         dma_req, dma_we; reg [3:0] dma_be; reg [31:0] dma_addr, dma_wdata;
    wire [31:0] dma_rdata; wire dma_ready;
    wire        cp_req, cp_we, addr_err; wire [3:0] cp_be; wire [7:0] cp_addr; wire [31:0] cp_wdata;
    reg  [31:0] cp_rdata; wire cp_ready;

    riscv_subsystem #(.IMEM_SYNC(IMEM_SYNC)) dut (
        .clk_i(clk), .rst_n_i(rst_n),
        .imem_en_o(imem_en), .imem_addr_o(imem_addr), .imem_rdata_i(imem_rdata),
        .irq_i(irq),
        .dma_req_i(dma_req), .dma_we_i(dma_we), .dma_be_i(dma_be), .dma_addr_i(dma_addr),
        .dma_wdata_i(dma_wdata), .dma_rdata_o(dma_rdata), .dma_ready_o(dma_ready),
        .coproc_req_o(cp_req), .coproc_we_o(cp_we), .coproc_be_o(cp_be), .coproc_addr_o(cp_addr),
        .coproc_wdata_o(cp_wdata), .coproc_rdata_i(cp_rdata), .coproc_ready_i(cp_ready),
        .addr_err_o(addr_err));

    // IMEM
    reg [31:0] imem [0:4095]; reg [1023:0] hexfile; integer k;
    initial begin
        for (k = 0; k < 4096; k = k + 1) imem[k] = 32'h13;
        if (!$value$plusargs("PROGRAM_HEX=%s", hexfile)) begin $display("ERRO: +PROGRAM_HEX"); $finish; end
        $readmemh(hexfile, imem);
    end
    generate if (IMEM_SYNC != 0) begin : g_s
        always @(posedge clk) if (imem_en) imem_rdata <= imem[imem_addr[13:2]];
    end else begin : g_c
        always @(*) imem_rdata = imem[imem_addr[13:2]];
    end endgenerate

    // MMIO do coprocessador com ready aleatorio
    integer stall_pct; reg [31:0] lfsr; reg stall_now;
    initial begin if (!$value$plusargs("STALL=%d", stall_pct)) stall_pct = 0; lfsr = 32'hACE1_1234; stall_now = 0; end
    always @(posedge clk) begin
        lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        stall_now <= (((lfsr >> 8) % 100) < stall_pct);
    end
    assign cp_ready = ~(cp_req & stall_now);
    initial cp_rdata = 32'h0;

    integer pass_flag, finished; initial begin pass_flag = -1; finished = 0; end
    integer irq_at, irq_gap, irq_n, irq_cnt, cyc, gap_cnt;
    initial begin
        irq = 0; irq_cnt = 0; cyc = 0; gap_cnt = 0;
        if (!$value$plusargs("IRQ_AT=%d", irq_at)) irq_at = -1;
        if (!$value$plusargs("IRQ_GAP=%d", irq_gap)) irq_gap = 50;
        if (!$value$plusargs("IRQ_N=%d", irq_n)) irq_n = 1;
    end
    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (cp_req && cp_we && cp_ready && cp_addr == 8'h04) begin irq <= 0; gap_cnt <= 0; end
        else if (!irq && irq_at >= 0 && irq_cnt < irq_n) begin
            if (irq_cnt == 0 ? (cyc >= irq_at) : (gap_cnt >= irq_gap)) begin irq <= 1; irq_cnt <= irq_cnt + 1; end
            else gap_cnt <= gap_cnt + 1;
        end
        if (cp_req && cp_we && cp_ready) begin
            if (cp_addr == 8'h08) begin pass_flag = cp_wdata; #1 dump_and_finish; end
            else if (cp_addr == 8'h0C) $display("[PRINT] %0d (0x%08h)", cp_wdata, cp_wdata);
        end
    end

    // Trafego de ruido do DMA em regiao distinta (testa operacao paralela das duas portas)
    reg noise; initial noise = $test$plusargs("DMA_NOISE");
    always @(posedge clk) begin
        dma_be <= 4'hF;
        if (noise && rst_n) begin
            dma_req <= lfsr[3]; dma_we <= lfsr[5]; dma_addr <= 32'h2000 + {lfsr[13:6], 2'b00};
            dma_wdata <= lfsr;
        end else begin dma_req <= 0; dma_we <= 0; dma_addr <= 0; dma_wdata <= 0; end
    end

    integer maxcyc, fd, i; reg [1023:0] dumpfile;
    task dump_and_finish;
        begin
            if (!finished) begin
                finished = 1;
                if ($value$plusargs("DUMP=%s", dumpfile)) begin
                    fd = $fopen(dumpfile, "w");
                    for (i = 0; i < 32; i = i + 1) $fdisplay(fd, "x%0d %08x", i, dut.u_core.u_rf.registers[i]);
                    for (i = 0; i < 512; i = i + 1) $fdisplay(fd, "m%0d %08x", i, dut.u_ram.mem[i]);
                    $fclose(fd);
                end
                if (pass_flag == 1) $display("RESULT: PASS (ciclos=%0d)", cyc);
                else                $display("RESULT: FAIL codigo=%0d (ciclos=%0d)", pass_flag, cyc);
                $finish;
            end
        end
    endtask
    initial begin
        if (!$value$plusargs("MAXCYC=%d", maxcyc)) maxcyc = 40000;
        repeat (3) @(posedge clk); #1 rst_n = 1;
        repeat (maxcyc) @(posedge clk);
        $display("RESULT: FAIL TIMEOUT"); pass_flag = -2; dump_and_finish;
    end
    initial if ($test$plusargs("VCD")) begin $dumpfile("waves.vcd"); $dumpvars(0, tb_riscv_subsystem); end
endmodule
