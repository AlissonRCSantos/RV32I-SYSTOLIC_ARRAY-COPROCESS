`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// tb_soc_top - teste autoverificável do SoC completo. O DUT só recebe clock e reset:
// o firmware (imem) configura o coprocessador, que busca A e B pelo DMA, calcula,
// grava C na dual_port_ram e interrompe o core. O teste compara C com o modelo de
// referência (GOLDEN_HEX, gerado por scripts/gen_soc_data.py) e confere a interrupção.
// -----------------------------------------------------------------------------
module tb_soc_top;
    parameter integer N          = 4;
    parameter         IMEM_HEX   = "firmware_matmul.hex";
    parameter         DMEM_HEX   = "dmem.hex";
    parameter         GOLDEN_HEX = "golden.hex";
    parameter integer MAX_CYCLES = 200000;

    localparam integer A_W = 32'h1000 / 4, C_W = 32'h3000 / 4;
    localparam integer FLAG_W = 32'h100 / 4, STAT_W = 32'h104 / 4, END_W = 32'h108 / 4;

    reg clk_i = 1'b0;
    reg rst_n_i = 1'b0;
    always #5 clk_i = ~clk_i;

    soc_top #(
        .ARRAY_SIZE     (N),
        .IMEM_INIT_FILE (IMEM_HEX),
        .DMEM_INIT_FILE (DMEM_HEX)
    ) dut (
        .clk_i   (clk_i),
        .rst_n_i (rst_n_i)
    );

    reg [31:0] golden [0:N*N-1];
    integer errors = 0, checks = 0, cyc = 0, i;
    integer t_start = -1, t_irq = -1, t_ack = -1, irq_count = 0;
    reg irq_q = 1'b0;

    task check(input cond, input [8*48-1:0] msg); begin
        checks = checks + 1;
        if (cond !== 1'b1) begin errors = errors + 1; $display("FAIL: %0s", msg); end
    end endtask

    // Marcos de tempo (em ciclos depois do reset)
    always @(posedge clk_i) if (rst_n_i) begin
        cyc <= cyc + 1;
        irq_q <= dut.irq_w;
        if (dut.u_coproc.start_pulse_w && t_start < 0) t_start <= cyc;
        if (dut.irq_w && !irq_q) begin irq_count <= irq_count + 1; if (t_irq < 0) t_irq <= cyc; end
        if (!dut.irq_w && irq_q && t_ack < 0) t_ack <= cyc;
        if (dut.addr_err_w) begin errors = errors + 1; $display("FAIL: acesso fora do mapa em %h", dut.core_dmem_addr_w); end
    end

    initial begin
        $dumpfile("tb_soc_top.vcd");
        $dumpvars(0, tb_soc_top);
        $readmemh(GOLDEN_HEX, golden);
        repeat (3) @(posedge clk_i);
        #1 rst_n_i = 1'b1;

        while (dut.u_dmem.mem[END_W] !== 32'h600D && cyc < MAX_CYCLES) @(posedge clk_i);
        repeat (5) @(posedge clk_i);

        check(dut.u_dmem.mem[END_W] === 32'h600D, "firmware chegou ao fim");
        check(dut.u_dmem.mem[FLAG_W] === 32'd1,    "ISR executou");
        check(dut.u_dmem.mem[STAT_W] === 32'd0,    "STATUS limpo pela ISR (DONE=0, BUSY=0)");
        check(irq_count == 1 && !dut.irq_w,        "uma interrupção, ja baixada");
        check(t_start >= 0 && t_irq > t_start,     "interrupção depois do START");
        for (i = 0; i < N*N; i = i + 1)
            if (dut.u_dmem.mem[C_W + i] !== golden[i]) begin
                errors = errors + 1;
                $display("FAIL: C[%0d][%0d] = %h, esperado %h", i / N, i % N, dut.u_dmem.mem[C_W + i], golden[i]);
            end
        checks = checks + N*N;
        check(dut.u_dmem.mem[C_W + N*N] === 32'hDEADBEEF, "DMA nao escreveu depois de C");

        $display("== ARRAY_SIZE=%0d: START no ciclo %0d, IRQ no ciclo %0d -> %0d ciclos de operacao",
                 N, t_start, t_irq, t_irq - t_start);
        if (errors == 0) $display("PASS: tb_soc_top N=%0d (%0d verificacoes)", N, checks);
        else             $display("FAIL: tb_soc_top N=%0d com %0d erro(s)", N, errors);
        $finish;
    end
endmodule
