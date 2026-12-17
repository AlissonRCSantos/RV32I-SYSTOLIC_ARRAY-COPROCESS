`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_core_rv32i - testbench de sistema para o core_rv32i
//  * IMEM: modelo combinacional ou sincrono (parametro IMEM_SYNC)
//  * DMEM: RAM 64 KB com byte-enable; ready com stalls aleatorios (+STALL=pct)
//  * MMIO (mapa do decoder): 0x1000_0000.. 
//      0x1000_0004  W : limpa a interrupcao (nivel) ........ (modela o W1C de STATUS.DONE)
//      0x1000_0008  W : resultado do teste (1 = PASS, outro = FAIL) e fim da simulacao
//      0x1000_000C  W : imprime o valor escrito (debug)
//  * Interrupcao: +IRQ_AT=<ciclo> levanta irq; sobe de novo +IRQ_GAP ciclos apos cada
//    limpeza, ate +IRQ_N ocorrencias.
//  * Ao final grava regs/RAM em +DUMP=<arquivo> (para comparar com o modelo Python).
// Uso: vvp sim.vvp +PROGRAM_HEX=prog.hex +STALL=30 +DUMP=out.txt
// -----------------------------------------------------------------------------
module tb_core_rv32i;
    parameter IMEM_SYNC = 0;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    wire        imem_en;
    wire [31:0] imem_addr;
    reg  [31:0] imem_rdata;
    wire        dmem_req, dmem_we, dmem_ready;
    wire [3:0]  dmem_be;
    wire [31:0] dmem_addr, dmem_wdata;
    reg  [31:0] dmem_rdata;
    reg         irq;

    core_rv32i #(.IMEM_SYNC(IMEM_SYNC)) dut (
        .clk_i(clk), .rst_n_i(rst_n),
        .imem_en_o(imem_en), .imem_addr_o(imem_addr), .imem_rdata_i(imem_rdata),
        .dmem_req_o(dmem_req), .dmem_we_o(dmem_we), .dmem_be_o(dmem_be),
        .dmem_addr_o(dmem_addr), .dmem_wdata_o(dmem_wdata),
        .dmem_rdata_i(dmem_rdata), .dmem_ready_i(dmem_ready), .irq_i(irq));

    // ---------------------------------------------------------------- IMEM
    reg [31:0] imem [0:4095];
    reg [1023:0] hexfile;
    integer k;
    initial begin
        for (k = 0; k < 4096; k = k + 1) imem[k] = 32'h0000_0013;
        if (!$value$plusargs("PROGRAM_HEX=%s", hexfile)) begin
            $display("ERRO: faltou +PROGRAM_HEX"); $finish;
        end
        $readmemh(hexfile, imem);
    end
    generate if (IMEM_SYNC != 0) begin : g_sync
        always @(posedge clk) if (imem_en) imem_rdata <= imem[imem_addr[13:2]];
    end else begin : g_comb
        always @(*) imem_rdata = imem[imem_addr[13:2]];
    end endgenerate

    // ---------------------------------------------------------------- DMEM
    reg [31:0] ram [0:16383];
    integer stall_pct, seed_lfsr;
    reg [31:0] lfsr;
    reg        stall_now;
    initial begin
        for (k = 0; k < 16384; k = k + 1) ram[k] = 32'h0;
        if (!$value$plusargs("STALL=%d", stall_pct)) stall_pct = 0;
        lfsr = 32'hACE1_1234; stall_now = 0;
    end
    always @(posedge clk) begin
        lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        stall_now <= (((lfsr >> 8) % 100) < stall_pct);
    end
    assign dmem_ready = ~(dmem_req & stall_now);

    wire in_ram = (dmem_addr[31:16] == 16'h0000);
    always @(*) dmem_rdata = in_ram ? ram[dmem_addr[15:2]] : 32'h0;

    integer pass_flag, finished;
    initial begin pass_flag = -1; finished = 0; end

    reg [31:0] w;
    always @(posedge clk) begin
        if (dmem_req && dmem_we && dmem_ready) begin
            if (in_ram) begin
                w = ram[dmem_addr[15:2]];
                if (dmem_be[0]) w[ 7: 0] = dmem_wdata[ 7: 0];
                if (dmem_be[1]) w[15: 8] = dmem_wdata[15: 8];
                if (dmem_be[2]) w[23:16] = dmem_wdata[23:16];
                if (dmem_be[3]) w[31:24] = dmem_wdata[31:24];
                ram[dmem_addr[15:2]] <= w;
            end else if (dmem_addr == 32'h1000_0008) begin
                pass_flag = dmem_wdata;
                #1 dump_and_finish;
            end else if (dmem_addr == 32'h1000_000C) begin
                $display("[PRINT] %0d (0x%08h) @%0t", dmem_wdata, dmem_wdata, $time);
            end
        end
    end

    // ---------------------------------------------------------------- IRQ
    integer irq_at, irq_gap, irq_n, irq_cnt, cyc, gap_cnt;
    initial begin
        irq = 0; irq_cnt = 0; cyc = 0; gap_cnt = 0;
        if (!$value$plusargs("IRQ_AT=%d", irq_at)) irq_at = -1;
        if (!$value$plusargs("IRQ_GAP=%d", irq_gap)) irq_gap = 50;
        if (!$value$plusargs("IRQ_N=%d", irq_n)) irq_n = 1;
    end
    always @(posedge clk) begin
        cyc <= cyc + 1;
        if (dmem_req && dmem_we && dmem_ready && dmem_addr == 32'h1000_0004) begin irq <= 0; gap_cnt <= 0; end
        else if (!irq && irq_at >= 0 && irq_cnt < irq_n) begin
            if (irq_cnt == 0 ? (cyc >= irq_at) : (gap_cnt >= irq_gap)) begin irq <= 1; irq_cnt <= irq_cnt + 1; end
            else gap_cnt <= gap_cnt + 1;
        end
    end

    // ---------------------------------------------------------------- fim
    integer maxcyc, fd, i;
    reg [1023:0] dumpfile;
    task dump_and_finish;
        begin
            if (!finished) begin
                finished = 1;
                if ($value$plusargs("DUMP=%s", dumpfile)) begin
                    fd = $fopen(dumpfile, "w");
                    for (i = 0; i < 32; i = i + 1) $fdisplay(fd, "x%0d %08x", i, dut.u_rf.registers[i]);
                    for (i = 0; i < 512; i = i + 1) $fdisplay(fd, "m%0d %08x", i, ram[i]);
                    $fclose(fd);
                end
                if (pass_flag == 1) $display("RESULT: PASS (ciclos=%0d)", cyc);
                else                $display("RESULT: FAIL codigo=%0d (ciclos=%0d)", pass_flag, cyc);
                $finish;
            end
        end
    endtask
    initial begin
        if (!$value$plusargs("MAXCYC=%d", maxcyc)) maxcyc = 20000;
        repeat (3) @(posedge clk);
        #1 rst_n = 1;
        repeat (maxcyc) @(posedge clk);
        $display("RESULT: FAIL TIMEOUT");
        pass_flag = -2; dump_and_finish;
    end
    initial if ($test$plusargs("VCD")) begin $dumpfile("waves.vcd"); $dumpvars(0, tb_core_rv32i); end
endmodule
