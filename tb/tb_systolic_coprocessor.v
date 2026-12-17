`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// Testbench autoverificável do systolic_coprocessor integrado ao sistema real:
//   memory_front_end (decoder + árbitro + dma_controller) + dual_port_ram + coprocessador.
// O testbench faz o papel do Core no barramento dmem: grava A e B na RAM, programa o MMIO,
// espera irq_o (ou faz polling de STATUS), lê C da RAM e compara com um modelo de referência.
// Parâmetros (sobrescreva com iverilog -P): N, ROUND_MODE, SHIFT_BITS, SEED.
// -----------------------------------------------------------------------------
module tb_systolic_coprocessor;
    parameter integer N          = 4;
    parameter integer ROUND_MODE = 0;
    parameter integer SHIFT_BITS = 0;
    parameter integer SEED       = 1;

    localparam [31:0] COP_BASE = 32'h1000_0000;
    localparam [7:0]  R_CTRL = 8'h00, R_STATUS = 8'h04, R_ADDR_A = 8'h08, R_ADDR_B = 8'h0C,
                      R_ADDR_C = 8'h10, R_DIM_M = 8'h14, R_DIM_N = 8'h18, R_DIM_K = 8'h1C;
    localparam [31:0] ADDR_A = 32'h0000_0100, ADDR_B = 32'h0000_0400, ADDR_C = 32'h0000_0800;
    localparam [31:0] SCRATCH = 32'h0000_2000;

    reg clk_i, rst_n_i;
    initial clk_i = 1'b0;
    always #5 clk_i = ~clk_i;

    // ---- Barramento dmem do "Core"
    reg         core_req, core_we;
    reg  [3:0]  core_be;
    reg  [31:0] core_addr, core_wdata;
    wire [31:0] core_rdata;
    wire        core_ready, addr_err;

    // ---- Interligações
    wire        ram_a_en, ram_b_en;
    wire [3:0]  ram_a_we, ram_b_we;
    wire [13:0] ram_a_addr, ram_b_addr;
    wire [31:0] ram_a_wdata, ram_b_wdata, ram_a_rdata, ram_b_rdata;

    wire        cop_req, cop_we, cop_ready;
    wire [3:0]  cop_be;
    wire [7:0]  cop_addr;
    wire [31:0] cop_wdata, cop_rdata;

    wire        dcfg_req, dcfg_we, dcfg_ready;
    wire [3:0]  dcfg_be;
    wire [7:0]  dcfg_addr;
    wire [31:0] dcfg_wdata, dcfg_rdata;

    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [2:0]  awprot, arprot;
    wire [3:0]  wstrb;
    wire [1:0]  bresp, rresp;
    wire        awvalid, awready, wvalid, wready, bvalid, bready, arvalid, arready, rvalid, rready;
    wire        irq;

    memory_front_end u_mfe (
        .clk_i(clk_i), .rst_n_i(rst_n_i),
        .core_dmem_req_i(core_req), .core_dmem_we_i(core_we), .core_dmem_be_i(core_be),
        .core_dmem_addr_i(core_addr), .core_dmem_wdata_i(core_wdata),
        .core_dmem_rdata_o(core_rdata), .core_dmem_ready_o(core_ready), .addr_err_o(addr_err),
        .ram_a_en_o(ram_a_en), .ram_a_we_o(ram_a_we), .ram_a_addr_o(ram_a_addr),
        .ram_a_wdata_o(ram_a_wdata), .ram_a_rdata_i(ram_a_rdata),
        .ram_b_en_o(ram_b_en), .ram_b_we_o(ram_b_we), .ram_b_addr_o(ram_b_addr),
        .ram_b_wdata_o(ram_b_wdata), .ram_b_rdata_i(ram_b_rdata),
        .coproc_cfg_req_o(cop_req), .coproc_cfg_we_o(cop_we), .coproc_cfg_be_o(cop_be),
        .coproc_cfg_addr_o(cop_addr), .coproc_cfg_wdata_o(cop_wdata),
        .coproc_cfg_rdata_i(cop_rdata), .coproc_cfg_ready_i(cop_ready),
        .dma_cfg_req_i(dcfg_req), .dma_cfg_we_i(dcfg_we), .dma_cfg_be_i(dcfg_be),
        .dma_cfg_addr_i(dcfg_addr), .dma_cfg_wdata_i(dcfg_wdata),
        .dma_cfg_rdata_o(dcfg_rdata), .dma_cfg_ready_o(dcfg_ready),
        .m_axi_awaddr(awaddr), .m_axi_awprot(awprot), .m_axi_awvalid(awvalid), .m_axi_awready(awready),
        .m_axi_wdata(wdata), .m_axi_wstrb(wstrb), .m_axi_wvalid(wvalid), .m_axi_wready(wready),
        .m_axi_bresp(bresp), .m_axi_bvalid(bvalid), .m_axi_bready(bready),
        .m_axi_araddr(araddr), .m_axi_arprot(arprot), .m_axi_arvalid(arvalid), .m_axi_arready(arready),
        .m_axi_rdata(rdata), .m_axi_rresp(rresp), .m_axi_rvalid(rvalid), .m_axi_rready(rready)
    );

    dual_port_ram #(.ADDR_WIDTH(14), .DATA_WIDTH(32)) u_ram (
        .clk_i(clk_i),
        .a_en_i(ram_a_en), .a_we_i(ram_a_we), .a_addr_i(ram_a_addr), .a_wdata_i(ram_a_wdata), .a_rdata_o(ram_a_rdata),
        .b_en_i(ram_b_en), .b_we_i(ram_b_we), .b_addr_i(ram_b_addr), .b_wdata_i(ram_b_wdata), .b_rdata_o(ram_b_rdata)
    );

    systolic_coprocessor #(
        .ARRAY_SIZE(N), .ROUND_MODE(ROUND_MODE), .SHIFT_BITS(SHIFT_BITS)
    ) dut (
        .clk_i(clk_i), .rst_n_i(rst_n_i), .irq_o(irq),
        .coproc_cfg_req_i(cop_req), .coproc_cfg_we_i(cop_we), .coproc_cfg_be_i(cop_be),
        .coproc_cfg_addr_i(cop_addr), .coproc_cfg_wdata_i(cop_wdata),
        .coproc_cfg_rdata_o(cop_rdata), .coproc_cfg_ready_o(cop_ready),
        .dma_cfg_req_o(dcfg_req), .dma_cfg_we_o(dcfg_we), .dma_cfg_be_o(dcfg_be),
        .dma_cfg_addr_o(dcfg_addr), .dma_cfg_wdata_o(dcfg_wdata),
        .dma_cfg_rdata_i(dcfg_rdata), .dma_cfg_ready_i(dcfg_ready),
        .s_axi_awaddr_i(awaddr), .s_axi_awprot_i(awprot), .s_axi_awvalid_i(awvalid), .s_axi_awready_o(awready),
        .s_axi_wdata_i(wdata), .s_axi_wstrb_i(wstrb), .s_axi_wvalid_i(wvalid), .s_axi_wready_o(wready),
        .s_axi_bresp_o(bresp), .s_axi_bvalid_o(bvalid), .s_axi_bready_i(bready),
        .s_axi_araddr_i(araddr), .s_axi_arprot_i(arprot), .s_axi_arvalid_i(arvalid), .s_axi_arready_o(arready),
        .s_axi_rdata_o(rdata), .s_axi_rresp_o(rresp), .s_axi_rvalid_o(rvalid), .s_axi_rready_i(rready)
    );

    // ---- Placar
    integer errors = 0, checks = 0;
    task expect_eq(input [31:0] got, input [31:0] exp, input [8*40-1:0] what); begin
        checks = checks + 1;
        if (got !== exp) begin
            errors = errors + 1;
            $display("FAIL: %0s: obtido %h, esperado %h", what, got, exp);
        end
    end endtask

    // ---- Monitores: ciclos de cálculo/drenagem e respostas AXI
    integer en_cycles = 0, drain_cycles = 0, axi_errs = 0;
    reg     done_q = 1'b0;
    always @(posedge clk_i) begin
        if (dut.array_en_w) en_cycles    = en_cycles + 1;
        if (dut.drain_en_w) drain_cycles = drain_cycles + 1;
        if (bvalid && bready && bresp != 2'b00) axi_errs = axi_errs + 1;
        if (rvalid && rready && rresp != 2'b00) axi_errs = axi_errs + 1;
        // RF08: quando STATUS.DONE sobe, o DMA já terminou de gravar C (ocioso, sem acesso à RAM)
        if (dut.u_regs.done_r && !done_q) begin
            checks = checks + 1;
            if (u_mfe.u_dma.fsm_busy_w || ram_b_en) begin
                errors = errors + 1;
                $display("FAIL: STATUS.DONE subiu com o DMA ainda ativo");
            end
        end
        done_q <= dut.u_regs.done_r;
    end

    // ---- Acesso do Core (um por vez, segura req até ready)
    task bus(input we, input [31:0] addr, input [31:0] wd, output [31:0] rd);
        begin
            @(negedge clk_i);
            core_req = 1'b1; core_we = we; core_be = 4'hF; core_addr = addr; core_wdata = wd;
            #1;
            while (!core_ready) begin @(negedge clk_i); #1; end
            rd = core_rdata;
            @(posedge clk_i); #1;
            core_req = 1'b0; core_we = 1'b0;
        end
    endtask

    reg [31:0] dummy;
    task wr(input [31:0] addr, input [31:0] d); bus(1'b1, addr, d, dummy); endtask
    task rd(input [31:0] addr, output [31:0] d); bus(1'b0, addr, 32'h0, d); endtask
    task cop_wr(input [7:0] off, input [31:0] d); wr(COP_BASE + off, d); endtask
    task cop_rd(input [7:0] off, output [31:0] d); rd(COP_BASE + off, d); endtask

    // ---- Matrizes e modelo de referência
    reg signed [31:0]  ma [0:63];
    reg signed [31:0]  mb [0:63];
    reg        [31:0]  mc [0:63];
    integer            seed;

    function [31:0] reduce(input signed [127:0] acc);
        reg signed [127:0] sh;
        begin
            sh = acc >>> SHIFT_BITS;
            if (ROUND_MODE != 0 && SHIFT_BITS > 0)
                reduce = sh[31:0] + acc[SHIFT_BITS-1];
            else
                reduce = sh[31:0];
        end
    endfunction

    task gen_matrices(input integer kind);
        integer i;
        begin
            for (i = 0; i < N*N; i = i + 1) begin
                case (kind)
                    0: begin ma[i] = $random(seed);            mb[i] = $random(seed);            end // INT32 completo
                    1: begin ma[i] = ($random(seed) % 200);    mb[i] = ($random(seed) % 200);    end // valores pequenos
                    default: begin ma[i] = (i % (N+1) == 0) ? 1 : 0; mb[i] = i - 7; end              // A = identidade
                endcase
            end
        end
    endtask

    task compute_ref;
        integer i, j, k;
        reg signed [127:0] acc;
        begin
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < N; j = j + 1) begin
                    acc = 0;
                    for (k = 0; k < N; k = k + 1)
                        acc = acc + $signed(ma[i*N+k]) * $signed(mb[k*N+j]);
                    mc[i*N+j] = reduce(acc);
                end
        end
    endtask

    task load_ram;
        integer i;
        begin
            for (i = 0; i < N*N; i = i + 1) begin
                wr(ADDR_A + 4*i, ma[i]);
                wr(ADDR_B + 4*i, mb[i]);
                wr(ADDR_C + 4*i, 32'hDEAD_BEEF);
            end
        end
    endtask

    task check_c(input [8*16-1:0] tag);
        integer i, bad;
        reg [31:0] v;
        begin
            bad = 0;
            for (i = 0; i < N*N; i = i + 1) begin
                rd(ADDR_C + 4*i, v);
                checks = checks + 1;
                if (v !== mc[i]) begin
                    bad = bad + 1; errors = errors + 1;
                    if (bad <= 8)
                        $display("FAIL: %0s C[%0d][%0d] = %h, esperado %h", tag, i/N, i%N, v, mc[i]);
                end
            end
            // palavra seguinte a C não pode ter sido tocada
            rd(ADDR_C + 4*N*N, v);
            expect_eq(v, 32'h0, "palavra apos C intacta");
        end
    endtask

    task wait_irq(input integer max_cycles);
        integer t;
        begin
            t = 0;
            while (!irq && t < max_cycles) begin @(posedge clk_i); t = t + 1; end
            if (!irq) begin errors = errors + 1; $display("FAIL: timeout esperando irq_o"); end
        end
    endtask

    task wait_done_poll(input integer max_polls);
        integer t;
        reg [31:0] s;
        begin
            t = 0; s = 0;
            while (!s[1] && t < max_polls) begin
                cop_rd(R_STATUS, s);
                // Core continua usando a RAM durante a operação (exercita o árbitro)
                wr(SCRATCH + 4*(t % 16), t);
                rd(SCRATCH + 4*(t % 16), dummy);
                expect_eq(dummy, t, "scratch durante DMA");
                t = t + 1;
            end
            if (!s[1]) begin errors = errors + 1; $display("FAIL: timeout no polling de STATUS.DONE"); end
        end
    endtask

    reg [31:0] v;
    integer    en0, dr0, k;
    localparam integer TIMEOUT = 20000;

    initial begin
        seed = SEED;
        core_req = 0; core_we = 0; core_be = 0; core_addr = 0; core_wdata = 0;
        rst_n_i = 0;
        repeat (4) @(posedge clk_i);
        rst_n_i = 1;
        repeat (2) @(posedge clk_i);

        $display("== systolic_coprocessor: N=%0d ROUND_MODE=%0d SHIFT_BITS=%0d", N, ROUND_MODE, SHIFT_BITS);

        // ---- 1. Reset e registradores somente leitura
        cop_rd(R_STATUS, v); expect_eq(v, 32'h0, "STATUS apos reset");
        cop_rd(R_CTRL,   v); expect_eq(v, 32'h0, "CTRL apos reset");
        cop_rd(R_DIM_M,  v); expect_eq(v, N, "DIM_M");
        cop_rd(R_DIM_N,  v); expect_eq(v, N, "DIM_N");
        cop_rd(R_DIM_K,  v); expect_eq(v, N, "DIM_K");
        cop_wr(R_DIM_M, 32'h55); cop_rd(R_DIM_M, v); expect_eq(v, N, "DIM_M e somente leitura");
        expect_eq(irq, 1'b0, "irq apos reset");

        // ---- 2. Execução com interrupção (INT32 completo)
        gen_matrices(0); compute_ref; load_ram;
        cop_wr(R_ADDR_A, ADDR_A); cop_wr(R_ADDR_B, ADDR_B); cop_wr(R_ADDR_C, ADDR_C | 32'h3);
        cop_rd(R_ADDR_C, v); expect_eq(v, ADDR_C, "ADDR_C alinhado (bits 1:0 = 0)");
        en0 = en_cycles; dr0 = drain_cycles;
        cop_wr(R_CTRL, 32'h3);                                   // IRQ_EN | START
        cop_rd(R_STATUS, v); expect_eq(v & 32'h7, 32'h1, "STATUS.BUSY durante a operacao");
        cop_wr(R_ADDR_A, 32'h0000_3000);                         // ignorado com BUSY
        cop_wr(R_CTRL, 32'h3);                                   // START com BUSY -> ERR
        cop_rd(R_STATUS, v); expect_eq(v & 32'h4, 32'h4, "STATUS.ERR por START com BUSY");
        cop_wr(R_STATUS, 32'h4);                                 // W1C do ERR
        cop_rd(R_STATUS, v); expect_eq(v & 32'h4, 32'h0, "STATUS.ERR limpo (W1C)");
        cop_rd(R_ADDR_A, v); expect_eq(v, ADDR_A, "ADDR_A protegido durante BUSY");
        expect_eq(irq, 1'b0, "irq antes do fim");
        wait_irq(TIMEOUT);
        cop_rd(R_STATUS, v); expect_eq(v, 32'h2, "STATUS = DONE ao fim");
        expect_eq(en_cycles - en0, 3*N - 2, "ciclos de calculo = 3N-2");
        expect_eq(drain_cycles - dr0, N, "ciclos de drenagem = N");
        check_c("int32");
        expect_eq(irq, 1'b1, "irq mantido (nivel)");
        cop_wr(R_STATUS, 32'h2);                                 // W1C do DONE
        @(posedge clk_i); #1;
        expect_eq(irq, 1'b0, "irq baixa apos W1C");

        // ---- 3. Segunda execução, sem IRQ_EN, por polling, com o Core usando a RAM em paralelo
        gen_matrices(1); compute_ref; load_ram;
        cop_wr(R_CTRL, 32'h1);                                   // START, IRQ_EN = 0
        wait_done_poll(TIMEOUT);
        expect_eq(irq, 1'b0, "irq desabilitado (IRQ_EN=0)");
        check_c("pequenos");
        cop_wr(R_STATUS, 32'h2);

        // ---- 4. SOFT_RST no meio da transferência de A e nova execução
        gen_matrices(2); compute_ref; load_ram;
        cop_wr(R_CTRL, 32'h3);
        repeat (3*N) @(posedge clk_i);
        cop_wr(R_CTRL, 32'h6);                                   // SOFT_RST (mantém IRQ_EN)
        cop_rd(R_STATUS, v); expect_eq(v, 32'h0, "STATUS apos SOFT_RST");
        repeat (5) @(posedge clk_i);
        cop_wr(R_CTRL, 32'h3);
        wait_irq(TIMEOUT);
        check_c("apos soft_rst");
        cop_wr(R_STATUS, 32'h2);

        // ---- 5. Nenhuma resposta AXI de erro em todo o teste
        expect_eq(axi_errs, 0, "respostas AXI com erro");

        if (errors == 0) $display("PASS: tb_systolic_coprocessor N=%0d RM=%0d SH=%0d (%0d checagens)",
                                  N, ROUND_MODE, SHIFT_BITS, checks);
        else             $display("FAIL: tb_systolic_coprocessor N=%0d RM=%0d SH=%0d: %0d erros em %0d checagens",
                                  N, ROUND_MODE, SHIFT_BITS, errors, checks);
        $finish;
    end

    initial begin
        #(50_000_000);
        $display("FAIL: timeout global da simulacao");
        $finish;
    end
endmodule
