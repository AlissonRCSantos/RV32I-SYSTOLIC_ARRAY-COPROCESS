`timescale 1ns/1ps

// Testbench unitário do coproc_axi_slave: mapa de endereços, SLVERR e back-pressure de B/R.
module tb_coproc_axi_slave;
    reg         clk_i = 0, rst_n_i = 0, soft_rst = 0;
    always #5 clk_i = ~clk_i;

    reg  [31:0] awaddr = 0, wdata = 0, araddr = 0;
    reg         awvalid = 0, wvalid = 0, bready = 0, arvalid = 0, rready = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;
    wire        wr_a, wr_b, rd_c;
    wire [31:0] wr_data;
    reg  [31:0] c_word = 32'hC0DE_0000;

    coproc_axi_slave dut (
        .clk_i(clk_i), .rst_n_i(rst_n_i), .soft_rst_i(soft_rst),
        .s_axi_awaddr_i(awaddr), .s_axi_awprot_i(3'b0), .s_axi_awvalid_i(awvalid), .s_axi_awready_o(awready),
        .s_axi_wdata_i(wdata), .s_axi_wstrb_i(4'hF), .s_axi_wvalid_i(wvalid), .s_axi_wready_o(wready),
        .s_axi_bresp_o(bresp), .s_axi_bvalid_o(bvalid), .s_axi_bready_i(bready),
        .s_axi_araddr_i(araddr), .s_axi_arprot_i(3'b0), .s_axi_arvalid_i(arvalid), .s_axi_arready_o(arready),
        .s_axi_rdata_o(rdata), .s_axi_rresp_o(rresp), .s_axi_rvalid_o(rvalid), .s_axi_rready_i(rready),
        .wr_a_en_o(wr_a), .wr_b_en_o(wr_b), .wr_data_o(wr_data), .rd_c_en_o(rd_c), .rd_c_data_i(c_word));

    integer errors = 0, checks = 0, na = 0, nb = 0, nc = 0;
    always @(posedge clk_i) begin
        if (wr_a) na = na + 1;
        if (wr_b) nb = nb + 1;
        if (rd_c) begin nc = nc + 1; c_word <= c_word + 1; end
    end

    task expect_eq(input [31:0] g, input [31:0] e, input [8*36-1:0] what); begin
        checks = checks + 1;
        if (g !== e) begin errors = errors + 1; $display("FAIL: %0s: obtido %h, esperado %h", what, g, e); end
    end endtask

    // escrita AXI com atraso opcional no BREADY
    task axi_wr(input [31:0] a, input [31:0] d, input integer bdelay, output [1:0] resp);
        begin
            @(negedge clk_i); awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            #1; while (!(awready && wready)) begin @(negedge clk_i); #1; end
            @(posedge clk_i); #1; awvalid = 0; wvalid = 0;
            repeat (bdelay) begin
                @(negedge clk_i);
                if (awready) begin errors = errors + 1; $display("FAIL: AW aceito com B pendente"); end
            end
            @(negedge clk_i); bready = 1;
            #1; while (!bvalid) begin @(negedge clk_i); #1; end
            resp = bresp;
            @(posedge clk_i); #1; bready = 0;
        end
    endtask

    task axi_rd(input [31:0] a, output [31:0] d, output [1:0] resp);
        begin
            @(negedge clk_i); araddr = a; arvalid = 1;
            #1; while (!arready) begin @(negedge clk_i); #1; end
            @(posedge clk_i); #1; arvalid = 0;
            @(negedge clk_i); rready = 1;
            #1; while (!rvalid) begin @(negedge clk_i); #1; end
            d = rdata; resp = rresp;
            @(posedge clk_i); #1; rready = 0;
        end
    endtask

    reg [1:0] r; reg [31:0] d;
    initial begin
        repeat (2) @(posedge clk_i); rst_n_i = 1;

        axi_wr(32'h2000_0000, 32'hAAAA_0001, 0, r); expect_eq(r, 2'b00, "escrita IN_A OKAY");
        axi_wr(32'h2000_0004, 32'hBBBB_0001, 3, r); expect_eq(r, 2'b00, "escrita IN_B OKAY (BREADY atrasado)");
        axi_wr(32'h2000_0008, 32'h1,         0, r); expect_eq(r, 2'b10, "escrita OUT_C -> SLVERR");
        axi_wr(32'h2000_000C, 32'h1,         0, r); expect_eq(r, 2'b10, "escrita fora do mapa -> SLVERR");
        axi_wr(32'h3000_0000, 32'h1,         0, r); expect_eq(r, 2'b10, "escrita em outra base -> SLVERR");
        expect_eq(na, 1, "um pulso wr_a"); expect_eq(nb, 1, "um pulso wr_b");

        axi_rd(32'h2000_0008, d, r); expect_eq(r, 2'b00, "leitura OUT_C OKAY"); expect_eq(d, 32'hC0DE_0000, "dado C[0]");
        axi_rd(32'h2000_0008, d, r); expect_eq(d, 32'hC0DE_0001, "dado C[1] (ponteiro avancou)");
        axi_rd(32'h2000_0000, d, r); expect_eq(r, 2'b10, "leitura IN_A -> SLVERR"); expect_eq(d, 32'h0, "rdata 0 no SLVERR");
        axi_rd(32'h2000_0004, d, r); expect_eq(r, 2'b10, "leitura IN_B -> SLVERR");
        expect_eq(nc, 2, "dois pulsos rd_c");

        // soft reset descarta B pendente
        @(negedge clk_i); awaddr = 32'h2000_0000; awvalid = 1; wvalid = 1;
        @(posedge clk_i); #1; awvalid = 0; wvalid = 0;
        expect_eq(bvalid, 1'b1, "B pendente");
        @(negedge clk_i); soft_rst = 1; #1; expect_eq(awready, 1'b0, "ready em 0 durante soft_rst");
        @(posedge clk_i); #1; soft_rst = 0;
        expect_eq(bvalid, 1'b0, "soft_rst descarta B");

        if (errors == 0) $display("PASS: tb_coproc_axi_slave (%0d checagens)", checks);
        else             $display("FAIL: tb_coproc_axi_slave: %0d erros em %0d checagens", errors, checks);
        $finish;
    end
endmodule
