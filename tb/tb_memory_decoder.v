`timescale 1ns/1ps

// Testbench autoverificável do memory_decoder: limites das faixas e estímulos aleatórios contra um modelo.
module tb_memory_decoder;
    reg req, we, rrdy, crdy; reg [3:0] be; reg [31:0] addr, wdata, rrd, crd;
    wire [31:0] rdata, rwd, cwd; wire ready, rreq, rwe, creq, cwe, err;
    wire [3:0] rbe, cbe; wire [15:0] raddr; wire [7:0] caddr;
    integer errors = 0, checks = 0, i; reg is_ram, is_cop; reg [31:0] xrd; reg xrdy;

    memory_decoder dut (.dmem_req_i(req), .dmem_we_i(we), .dmem_be_i(be), .dmem_addr_i(addr),
        .dmem_wdata_i(wdata), .dmem_rdata_o(rdata), .dmem_ready_o(ready),
        .ram_req_o(rreq), .ram_we_o(rwe), .ram_be_o(rbe), .ram_addr_o(raddr), .ram_wdata_o(rwd),
        .ram_rdata_i(rrd), .ram_ready_i(rrdy),
        .coproc_req_o(creq), .coproc_we_o(cwe), .coproc_be_o(cbe), .coproc_addr_o(caddr),
        .coproc_wdata_o(cwd), .coproc_rdata_i(crd), .coproc_ready_i(crdy), .addr_err_o(err));

    task check(input r, input [31:0] a); begin
        req = r; addr = a; we = $random; be = $random; wdata = $random;
        rrd = $random; crd = $random; rrdy = $random; crdy = $random; #1;
        is_ram = (a <= 32'h0000_FFFF);
        is_cop = (a >= 32'h1000_0000) && (a <= 32'h1000_00FF);
        xrd  = !r ? 0 : is_ram ? rrd  : is_cop ? crd  : 0;
        xrdy = !r ? 1 : is_ram ? rrdy : is_cop ? crdy : 1;
        checks = checks + 1;
        if (rreq !== (r && is_ram) || creq !== (r && is_cop) || err !== (r && !is_ram && !is_cop) ||
            rdata !== xrd || ready !== xrdy || raddr !== a[15:0] || caddr !== a[7:0] ||
            {rwe,rbe,rwd} !== {we,be,wdata} || {cwe,cbe,cwd} !== {we,be,wdata}) begin
            errors = errors + 1; $display("FAIL: decoder req=%b addr=%h", r, a); end
    end endtask

    initial begin
        for (i = 0; i < 2; i = i + 1) begin
            check(i, 32'h0000_0000); check(i, 32'h0000_FFFF); check(i, 32'h0001_0000);
            check(i, 32'h0FFF_FFFF); check(i, 32'h1000_0000); check(i, 32'h1000_00FF);
            check(i, 32'h1000_0100); check(i, 32'hFFFF_FFFF);
        end
        for (i = 0; i < 3000; i = i + 1)
            case (i % 3) 0: check($random, $random & 32'hFFFF);
                         1: check($random, 32'h1000_0000 | ($random & 32'hFF));
                         2: check($random, $random); endcase
        if (errors == 0) $display("PASS: tb_memory_decoder (%0d verificacoes)", checks);
        else             $display("FAIL: tb_memory_decoder com %0d erro(s)", errors);
        $finish;
    end
endmodule
