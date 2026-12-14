`timescale 1ns/1ps

// Testbench autoverificável do dma_controller (RAM síncrona, BFM AXI4-Lite e checagem de protocolo).
module tb_dma_controller;
    localparam integer ADDR_WIDTH    = 32;
    localparam integer DATA_WIDTH    = 32;
    localparam integer CNT_WIDTH     = 16;
    localparam integer RAM_WORDS     = 4096;
    localparam integer AXI_MEM_WORDS = 1024;

    localparam [7:0] REG_CTRL     = 8'h00;
    localparam [7:0] REG_STATUS   = 8'h04;
    localparam [7:0] REG_MEM_ADDR = 8'h08;
    localparam [7:0] REG_AXI_ADDR = 8'h0C;
    localparam [7:0] REG_XFER_LEN = 8'h10;
    localparam [7:0] REG_XFER_CNT = 8'h14;

    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg         rst_n;
    reg         cfg_req, cfg_we;
    reg  [3:0]  cfg_be;
    reg  [7:0]  cfg_addr;
    reg  [31:0] cfg_wdata;
    wire [31:0] cfg_rdata;
    wire        cfg_ready;

    wire        mem_req, mem_we;
    wire [3:0]  mem_be;
    wire [31:0] mem_addr, mem_wdata;
    reg  [31:0] mem_rdata;
    reg         mem_ready;

    wire [31:0] m_axi_awaddr, m_axi_wdata, m_axi_araddr;
    wire [2:0]  m_axi_awprot, m_axi_arprot;
    wire [3:0]  m_axi_wstrb;
    wire        m_axi_awvalid, m_axi_wvalid, m_axi_bready, m_axi_arvalid, m_axi_rready;
    reg         m_axi_awready, m_axi_wready, m_axi_bvalid, m_axi_arready, m_axi_rvalid;
    reg  [1:0]  m_axi_bresp, m_axi_rresp;
    reg  [31:0] m_axi_rdata;

    dma_controller #(
        .ADDR_WIDTH     (ADDR_WIDTH),
        .DATA_WIDTH     (DATA_WIDTH),
        .CNT_WIDTH      (CNT_WIDTH),
        .MEM_RD_LATENCY (1)
    ) dut (
        .clk_i         (clk),
        .rst_n_i       (rst_n),
        .cfg_req_i     (cfg_req),
        .cfg_we_i      (cfg_we),
        .cfg_be_i      (cfg_be),
        .cfg_addr_i    (cfg_addr),
        .cfg_wdata_i   (cfg_wdata),
        .cfg_rdata_o   (cfg_rdata),
        .cfg_ready_o   (cfg_ready),
        .mem_req_o     (mem_req),
        .mem_we_o      (mem_we),
        .mem_be_o      (mem_be),
        .mem_addr_o    (mem_addr),
        .mem_wdata_o   (mem_wdata),
        .mem_rdata_i   (mem_rdata),
        .mem_ready_i   (mem_ready),
        .m_axi_awaddr  (m_axi_awaddr),
        .m_axi_awprot  (m_axi_awprot),
        .m_axi_awvalid (m_axi_awvalid),
        .m_axi_awready (m_axi_awready),
        .m_axi_wdata   (m_axi_wdata),
        .m_axi_wstrb   (m_axi_wstrb),
        .m_axi_wvalid  (m_axi_wvalid),
        .m_axi_wready  (m_axi_wready),
        .m_axi_bresp   (m_axi_bresp),
        .m_axi_bvalid  (m_axi_bvalid),
        .m_axi_bready  (m_axi_bready),
        .m_axi_araddr  (m_axi_araddr),
        .m_axi_arprot  (m_axi_arprot),
        .m_axi_arvalid (m_axi_arvalid),
        .m_axi_arready (m_axi_arready),
        .m_axi_rdata   (m_axi_rdata),
        .m_axi_rresp   (m_axi_rresp),
        .m_axi_rvalid  (m_axi_rvalid),
        .m_axi_rready  (m_axi_rready)
    );

    integer errors = 0;

    task check(input condition, input [8*80-1:0] message);
        begin
            if (condition !== 1'b1) begin
                $display("[%0t] FAIL: %0s", $time, message);
                errors = errors + 1;
            end
        end
    endtask

    // Modelo de RAM síncrona (1 ciclo de latência de leitura) com stall opcional
    reg [31:0] ram [0:RAM_WORDS-1];
    reg        ram_stall_mode;
    integer    ram_access_cnt;
    integer    ram_lane;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mem_rdata      <= 32'h0;
            mem_ready      <= 1'b1;
            ram_access_cnt <= 0;
        end else begin
            mem_ready <= ram_stall_mode ? (($urandom % 3) != 0) : 1'b1;

            if (mem_req && mem_ready) begin
                ram_access_cnt <= ram_access_cnt + 1;
                if (mem_we) begin
                    for (ram_lane = 0; ram_lane < 4; ram_lane = ram_lane + 1)
                        if (mem_be[ram_lane])
                            ram[mem_addr[13:2]][ram_lane*8 +: 8] <= mem_wdata[ram_lane*8 +: 8];
                end else begin
                    mem_rdata <= ram[mem_addr[13:2]];
                end
            end
        end
    end

    // BFM escravo AXI4-Lite (modo FIFO ou endereçável, atrasos e injeção de erro)
    reg [31:0] axi_mem       [0:AXI_MEM_WORDS-1];
    reg [31:0] axi_fifo_rx   [0:255];
    reg [31:0] axi_fifo_addr [0:255];
    reg [31:0] axi_fifo_tx   [0:255];
    integer    axi_rx_cnt, axi_tx_idx, axi_wr_tx_cnt, axi_rd_tx_cnt;

    reg        bfm_fifo_mode, bfm_rand_delays;
    integer    bfm_aw_delay, bfm_w_delay, bfm_b_delay, bfm_ar_delay, bfm_r_delay;
    integer    bfm_err_on_wr_idx, bfm_err_on_rd_idx;

    reg        bfm_aw_got, bfm_w_got, bfm_b_pending, bfm_ar_got;
    reg [31:0] bfm_aw_latched, bfm_w_latched, bfm_ar_latched;
    integer    bfm_aw_cnt, bfm_w_cnt, bfm_b_cnt, bfm_ar_cnt, bfm_r_cnt;

    task bfm_set_delays(input integer aw_d, input integer w_d, input integer b_d,
                        input integer ar_d, input integer r_d);
        begin
            bfm_aw_delay = aw_d;
            bfm_w_delay  = w_d;
            bfm_b_delay  = b_d;
            bfm_ar_delay = ar_d;
            bfm_r_delay  = r_d;
        end
    endtask

    task bfm_reset_state;
        begin
            m_axi_awready = 1'b0; m_axi_wready = 1'b0;
            m_axi_bresp   = 2'b00; m_axi_bvalid = 1'b0;
            m_axi_arready = 1'b0; m_axi_rdata  = 32'h0;
            m_axi_rresp   = 2'b00; m_axi_rvalid = 1'b0;
            bfm_aw_got    = 1'b0; bfm_w_got    = 1'b0;
            bfm_b_pending = 1'b0; bfm_ar_got   = 1'b0;
            bfm_aw_cnt = 0; bfm_w_cnt = 0; bfm_b_cnt = 0; bfm_ar_cnt = 0; bfm_r_cnt = 0;
        end
    endtask

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bfm_reset_state();
            axi_rx_cnt    <= 0;
            axi_tx_idx    <= 0;
            axi_wr_tx_cnt <= 0;
            axi_rd_tx_cnt <= 0;
        end else begin
            if (m_axi_awvalid && m_axi_awready) begin
                bfm_aw_got     <= 1'b1;
                bfm_aw_latched <= m_axi_awaddr;
                m_axi_awready  <= 1'b0;
                bfm_aw_cnt     <= 0;
            end else if (m_axi_awvalid && !bfm_aw_got && !bfm_b_pending && !m_axi_bvalid) begin
                if (bfm_aw_cnt >= (bfm_rand_delays ? ($urandom % 4) : bfm_aw_delay))
                    m_axi_awready <= 1'b1;
                else
                    bfm_aw_cnt <= bfm_aw_cnt + 1;
            end else begin
                m_axi_awready <= 1'b0;
            end

            if (m_axi_wvalid && m_axi_wready) begin
                bfm_w_got     <= 1'b1;
                bfm_w_latched <= m_axi_wdata;
                m_axi_wready  <= 1'b0;
                bfm_w_cnt     <= 0;
            end else if (m_axi_wvalid && !bfm_w_got && !bfm_b_pending && !m_axi_bvalid) begin
                if (bfm_w_cnt >= (bfm_rand_delays ? ($urandom % 4) : bfm_w_delay))
                    m_axi_wready <= 1'b1;
                else
                    bfm_w_cnt <= bfm_w_cnt + 1;
            end else begin
                m_axi_wready <= 1'b0;
            end

            if (bfm_aw_got && bfm_w_got && !bfm_b_pending && !m_axi_bvalid) begin
                bfm_b_pending <= 1'b1;
                bfm_b_cnt     <= 0;
                if (axi_wr_tx_cnt != bfm_err_on_wr_idx) begin
                    if (bfm_fifo_mode) begin
                        axi_fifo_rx[axi_rx_cnt]   <= bfm_w_latched;
                        axi_fifo_addr[axi_rx_cnt] <= bfm_aw_latched;
                        axi_rx_cnt                <= axi_rx_cnt + 1;
                    end else begin
                        axi_mem[bfm_aw_latched[11:2]] <= bfm_w_latched;
                    end
                end
            end

            if (bfm_b_pending && !m_axi_bvalid) begin
                if (bfm_b_cnt >= (bfm_rand_delays ? ($urandom % 4) : bfm_b_delay)) begin
                    m_axi_bvalid  <= 1'b1;
                    m_axi_bresp   <= (axi_wr_tx_cnt == bfm_err_on_wr_idx) ? 2'b10 : 2'b00;
                    bfm_b_pending <= 1'b0;
                end else begin
                    bfm_b_cnt <= bfm_b_cnt + 1;
                end
            end

            if (m_axi_bvalid && m_axi_bready) begin
                m_axi_bvalid  <= 1'b0;
                bfm_aw_got    <= 1'b0;
                bfm_w_got     <= 1'b0;
                axi_wr_tx_cnt <= axi_wr_tx_cnt + 1;
            end

            if (m_axi_arvalid && m_axi_arready) begin
                bfm_ar_got     <= 1'b1;
                bfm_ar_latched <= m_axi_araddr;
                m_axi_arready  <= 1'b0;
                bfm_ar_cnt     <= 0;
                bfm_r_cnt      <= 0;
            end else if (m_axi_arvalid && !bfm_ar_got && !m_axi_rvalid) begin
                if (bfm_ar_cnt >= (bfm_rand_delays ? ($urandom % 4) : bfm_ar_delay))
                    m_axi_arready <= 1'b1;
                else
                    bfm_ar_cnt <= bfm_ar_cnt + 1;
            end else begin
                m_axi_arready <= 1'b0;
            end

            if (bfm_ar_got && !m_axi_rvalid) begin
                if (bfm_r_cnt >= (bfm_rand_delays ? ($urandom % 4) : bfm_r_delay)) begin
                    m_axi_rvalid <= 1'b1;
                    m_axi_rresp  <= (axi_rd_tx_cnt == bfm_err_on_rd_idx) ? 2'b11 : 2'b00;
                    if (bfm_fifo_mode) begin
                        m_axi_rdata               <= axi_fifo_tx[axi_tx_idx];
                        axi_fifo_addr[axi_tx_idx] <= bfm_ar_latched;
                        axi_tx_idx                <= axi_tx_idx + 1;
                    end else begin
                        m_axi_rdata <= axi_mem[bfm_ar_latched[11:2]];
                    end
                    bfm_ar_got <= 1'b0;
                end else begin
                    bfm_r_cnt <= bfm_r_cnt + 1;
                end
            end

            if (m_axi_rvalid && m_axi_rready) begin
                m_axi_rvalid  <= 1'b0;
                axi_rd_tx_cnt <= axi_rd_tx_cnt + 1;
            end
        end
    end

    // Verificador contínuo de estabilidade AMBA AXI4-Lite e interface de memória
    reg        prev_awvalid, prev_wvalid, prev_arvalid;
    reg [31:0] prev_awaddr, prev_wdata, prev_araddr;
    reg [2:0]  prev_awprot, prev_arprot;
    reg [3:0]  prev_wstrb;
    reg        ignore_axi_check;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_awvalid <= 1'b0;
            prev_wvalid  <= 1'b0;
            prev_arvalid <= 1'b0;
        end else begin
            if (!ignore_axi_check) begin
                if (prev_awvalid) begin
                    check(m_axi_awvalid === 1'b1,       "AXI4-Lite: AWVALID caiu antes de AWREADY");
                    check(m_axi_awaddr === prev_awaddr, "AXI4-Lite: AWADDR mudou com AWVALID alto");
                    check(m_axi_awprot === prev_awprot, "AXI4-Lite: AWPROT mudou com AWVALID alto");
                end
                if (prev_wvalid) begin
                    check(m_axi_wvalid === 1'b1,       "AXI4-Lite: WVALID caiu antes de WREADY");
                    check(m_axi_wdata === prev_wdata,  "AXI4-Lite: WDATA mudou com WVALID alto");
                    check(m_axi_wstrb === prev_wstrb,  "AXI4-Lite: WSTRB mudou com WVALID alto");
                end
                if (prev_arvalid) begin
                    check(m_axi_arvalid === 1'b1,       "AXI4-Lite: ARVALID caiu antes de ARREADY");
                    check(m_axi_araddr === prev_araddr, "AXI4-Lite: ARADDR mudou com ARVALID alto");
                    check(m_axi_arprot === prev_arprot, "AXI4-Lite: ARPROT mudou com ARVALID alto");
                end
                if (m_axi_awvalid) check(m_axi_awprot === 3'b000,  "AXI4-Lite: AWPROT != 3'b000");
                if (m_axi_arvalid) check(m_axi_arprot === 3'b000,  "AXI4-Lite: ARPROT != 3'b000");
                if (m_axi_wvalid)  check(m_axi_wstrb  === 4'b1111, "AXI4-Lite: WSTRB != 4'b1111");
                if (mem_req)       check(mem_be       === 4'b1111, "MEM: mem_be_o != 4'b1111");
            end

            prev_awvalid <= m_axi_awvalid && !m_axi_awready && !ignore_axi_check;
            prev_awaddr  <= m_axi_awaddr;
            prev_awprot  <= m_axi_awprot;
            prev_wvalid  <= m_axi_wvalid && !m_axi_wready && !ignore_axi_check;
            prev_wdata   <= m_axi_wdata;
            prev_wstrb   <= m_axi_wstrb;
            prev_arvalid <= m_axi_arvalid && !m_axi_arready && !ignore_axi_check;
            prev_araddr  <= m_axi_araddr;
            prev_arprot  <= m_axi_arprot;
        end
    end

    task cfg_write(input [7:0] addr, input [31:0] data, input [3:0] be);
        begin
            @(negedge clk);
            cfg_req   = 1'b1;
            cfg_we    = 1'b1;
            cfg_be    = be;
            cfg_addr  = addr;
            cfg_wdata = data;
            @(posedge clk);
            #1;
            check(cfg_ready === 1'b1, "cfg_ready_o deve ser 1 na escrita");
            @(negedge clk);
            cfg_req   = 1'b0;
            cfg_we    = 1'b0;
            cfg_be    = 4'b0000;
            cfg_addr  = 8'h00;
            cfg_wdata = 32'h0;
        end
    endtask

    task cfg_read(input [7:0] addr, output [31:0] data);
        begin
            @(negedge clk);
            cfg_req  = 1'b1;
            cfg_we   = 1'b0;
            cfg_be   = 4'b1111;
            cfg_addr = addr;
            #1;
            check(cfg_ready === 1'b1, "cfg_ready_o deve ser 1 na leitura");
            data = cfg_rdata;
            @(posedge clk);
            @(negedge clk);
            cfg_req  = 1'b0;
            cfg_addr = 8'h00;
        end
    endtask

    task dma_start(input [31:0] mem_a, input [31:0] axi_a, input [31:0] xlen,
                   input dir, input axi_inc);
        begin
            cfg_write(REG_MEM_ADDR, mem_a, 4'b1111);
            cfg_write(REG_AXI_ADDR, axi_a, 4'b1111);
            cfg_write(REG_XFER_LEN, xlen,  4'b1111);
            cfg_write(REG_CTRL, {29'b0, axi_inc, dir, 1'b1}, 4'b0001);
        end
    endtask

    task wait_done(input integer max_cycles, output [31:0] status_out);
        integer cyc;
        begin
            status_out = 32'h0;
            cyc = 0;
            while (cyc < max_cycles) begin
                cfg_read(REG_STATUS, status_out);
                if (status_out[1] == 1'b1 && status_out[0] == 1'b0)
                    cyc = max_cycles + 1;
                else
                    cyc = cyc + 1;
            end
            check(status_out[1] === 1'b1 && status_out[0] === 1'b0,
                  "timeout aguardando STATUS.DONE=1 e STATUS.BUSY=0");
        end
    endtask

    task clear_status_flags;
        begin
            cfg_write(REG_STATUS, 32'h0000_0006, 4'b0001);
        end
    endtask

    task apply_reset;
        begin
            rst_n             = 1'b0;
            cfg_req           = 1'b0;
            cfg_we            = 1'b0;
            cfg_be            = 4'b0000;
            cfg_addr          = 8'h00;
            cfg_wdata         = 32'h0;
            ram_stall_mode    = 1'b0;
            bfm_fifo_mode     = 1'b1;
            bfm_rand_delays   = 1'b0;
            bfm_err_on_wr_idx = -1;
            bfm_err_on_rd_idx = -1;
            ignore_axi_check  = 1'b0;
            bfm_set_delays(0, 0, 0, 0, 0);
            repeat (3) @(posedge clk);
            @(negedge clk);
            rst_n = 1'b1;
            @(posedge clk);
        end
    endtask

    reg [31:0] rval, st;
    integer    i, j, k, t, len, m_base, a_base, sum;
    reg        r_dir, r_inc;
    reg [31:0] matA [0:15];
    reg [31:0] matB [0:15];
    reg [31:0] matC_gold [0:15];

    initial begin
        $dumpfile("tb_dma_controller.vcd");
        $dumpvars(0, tb_dma_controller);

        for (i = 0; i < RAM_WORDS; i = i + 1) ram[i] = 32'h0;
        for (i = 0; i < AXI_MEM_WORDS; i = i + 1) axi_mem[i] = 32'h0;

        // T1: Reset e estado inicial
        apply_reset();
        cfg_read(REG_CTRL,     rval); check(rval === 32'h0, "T1: CTRL reset != 0");
        cfg_read(REG_STATUS,   rval); check(rval === 32'h0, "T1: STATUS reset != 0");
        cfg_read(REG_MEM_ADDR, rval); check(rval === 32'h0, "T1: MEM_ADDR reset != 0");
        cfg_read(REG_AXI_ADDR, rval); check(rval === 32'h0, "T1: AXI_ADDR reset != 0");
        cfg_read(REG_XFER_LEN, rval); check(rval === 32'h0, "T1: XFER_LEN reset != 0");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'h0, "T1: XFER_CNT reset != 0");
        check(!mem_req && !m_axi_awvalid && !m_axi_wvalid && !m_axi_arvalid,
              "T1: saidas de requisicao devem estar inativas apos reset");

        // T2: Leitura/escrita de registradores, byte-enable e proteção R/O
        cfg_write(REG_MEM_ADDR, 32'h1234_5678, 4'b1111);
        cfg_read (REG_MEM_ADDR, rval); check(rval === 32'h1234_5678, "T2: MEM_ADDR 32b");
        cfg_write(REG_MEM_ADDR, 32'hAABB_CCDD, 4'b0101);
        cfg_read (REG_MEM_ADDR, rval); check(rval === 32'h12BB_56DD, "T2: MEM_ADDR byte-enable");
        cfg_write(REG_AXI_ADDR, 32'h2000_0040, 4'b1111);
        cfg_read (REG_AXI_ADDR, rval); check(rval === 32'h2000_0040, "T2: AXI_ADDR 32b");
        cfg_write(REG_XFER_LEN, 32'hFFFF_0010, 4'b1111);
        cfg_read (REG_XFER_LEN, rval); check(rval === 32'h0000_0010, "T2: XFER_LEN truncado");
        cfg_write(REG_XFER_CNT, 32'hDEAD_BEEF, 4'b1111);
        cfg_read (REG_XFER_CNT, rval); check(rval === 32'h0000_0000, "T2: XFER_CNT R/O");
        cfg_read (8'hFC,        rval); check(rval === 32'h0000_0000, "T2: offset nao mapeado");

        // T3: XFER_LEN == 0
        ram_access_cnt = 0;
        axi_wr_tx_cnt  = 0;
        dma_start(32'h0000_0040, 32'h2000_0000, 32'd0, 1'b0, 1'b0);
        wait_done(20, st);
        check(st === 32'h2, "T3: STATUS esperado DONE=1");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'd0, "T3: XFER_CNT != 0");
        check(ram_access_cnt == 0 && axi_wr_tx_cnt == 0, "T3: transacao indevida p/ XFER_LEN=0");
        clear_status_flags();
        cfg_read(REG_STATUS, rval); check(rval === 32'h0, "T3: W1C deve limpar DONE");

        // T4: DIR=0 (RAM -> AXI), AXI_INC=0 (FIFO)
        bfm_fifo_mode = 1'b1;
        axi_rx_cnt    = 0;
        for (i = 0; i < 16; i = i + 1) ram[16 + i] = 32'hA000_0000 + i;
        dma_start(32'h0000_0040, 32'h2000_0000, 32'd16, 1'b0, 1'b0);
        wait_done(300, st);
        check(st === 32'h2 && axi_rx_cnt == 16, "T4: conclusao RAM->AXI FIFO");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'd16, "T4: XFER_CNT != 16");
        for (i = 0; i < 16; i = i + 1) begin
            check(axi_fifo_rx[i]   === (32'hA000_0000 + i), "T4: dado incorreto");
            check(axi_fifo_addr[i] === 32'h2000_0000,       "T4: AWADDR nao fixo");
        end
        clear_status_flags();

        // T5: DIR=0 (RAM -> AXI), AXI_INC=1 (+4)
        bfm_fifo_mode = 1'b0;
        for (i = 0; i < 16; i = i + 1) ram[64 + i] = 32'hB000_1000 + (i * 3);
        dma_start(32'h0000_0100, 32'h2000_0080, 32'd16, 1'b0, 1'b1);
        wait_done(300, st);
        check(st === 32'h2, "T5: STATUS esperado DONE=1");
        for (i = 0; i < 16; i = i + 1)
            check(axi_mem[32 + i] === (32'hB000_1000 + (i * 3)), "T5: dado incorreto");
        clear_status_flags();

        // T6: DIR=1 (AXI -> RAM), AXI_INC=0 (FIFO)
        bfm_fifo_mode = 1'b1;
        axi_tx_idx    = 0;
        for (i = 0; i < 16; i = i + 1) axi_fifo_tx[i] = 32'hC000_0100 + i;
        ram[127] = 32'h5555_5555;
        ram[144] = 32'hAAAA_AAAA;
        dma_start(32'h0000_0200, 32'h2000_0008, 32'd16, 1'b1, 1'b0);
        wait_done(300, st);
        check(st === 32'h2, "T6: STATUS esperado DONE=1");
        for (i = 0; i < 16; i = i + 1) begin
            check(ram[128 + i]     === (32'hC000_0100 + i), "T6: dado incorreto na RAM");
            check(axi_fifo_addr[i] === 32'h2000_0008,       "T6: ARADDR nao fixo");
        end
        check(ram[127] === 32'h5555_5555 && ram[144] === 32'hAAAA_AAAA, "T6: sentinela corrompida");
        clear_status_flags();

        // T7: DIR=1 (AXI -> RAM), AXI_INC=1 (+4)
        bfm_fifo_mode = 1'b0;
        for (i = 0; i < 16; i = i + 1) axi_mem[100 + i] = 32'hD000_0000 ^ (i * 32'h0101_0101);
        dma_start(32'h0000_0300, 32'h2000_0190, 32'd16, 1'b1, 1'b1);
        wait_done(300, st);
        check(st === 32'h2, "T7: STATUS esperado DONE=1");
        for (i = 0; i < 16; i = i + 1)
            check(ram[192 + i] === axi_mem[100 + i], "T7: dado incorreto na RAM");
        clear_status_flags();

        // T8: Fluxo completo C = A x B (4x4)
        bfm_fifo_mode = 1'b1;
        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 4; j = j + 1) begin
                ram[256 + i*4 + j] = i + j + 1;
                ram[272 + i*4 + j] = (i == j) ? 2 : (i + 1);
            end
        end

        axi_rx_cnt = 0;
        dma_start(32'h0000_0400, 32'h3000_0000, 32'd16, 1'b0, 1'b0);
        wait_done(300, st);
        for (i = 0; i < 16; i = i + 1) matA[i] = axi_fifo_rx[i];
        clear_status_flags();

        axi_rx_cnt = 0;
        dma_start(32'h0000_0440, 32'h3000_0004, 32'd16, 1'b0, 1'b0);
        wait_done(300, st);
        for (i = 0; i < 16; i = i + 1) matB[i] = axi_fifo_rx[i];
        clear_status_flags();

        for (i = 0; i < 4; i = i + 1) begin
            for (j = 0; j < 4; j = j + 1) begin
                sum = 0;
                for (k = 0; k < 4; k = k + 1)
                    sum = sum + matA[i*4 + k] * matB[k*4 + j];
                matC_gold[i*4 + j]   = sum;
                axi_fifo_tx[i*4 + j] = sum;
            end
        end

        axi_tx_idx = 0;
        dma_start(32'h0000_0480, 32'h3000_0008, 32'd16, 1'b1, 1'b0);
        wait_done(300, st);
        clear_status_flags();
        for (i = 0; i < 16; i = i + 1)
            check(ram[288 + i] === matC_gold[i], "T8: elemento C na RAM difere do golden");

        // T9: Ordenação de handshakes AXI4-Lite (AW<W, W<AW, AR/R lentos) + stalls de RAM
        bfm_fifo_mode  = 1'b1;
        ram_stall_mode = 1'b1;

        bfm_set_delays(0, 3, 3, 0, 0);
        axi_rx_cnt = 0;
        for (i = 0; i < 8; i = i + 1) ram[320 + i] = 32'hE100_0000 + i;
        dma_start(32'h0000_0500, 32'h4000_0000, 32'd8, 1'b0, 1'b0);
        wait_done(400, st);
        for (i = 0; i < 8; i = i + 1)
            check(axi_fifo_rx[i] === (32'hE100_0000 + i), "T9a: AW antes de W");
        clear_status_flags();

        bfm_set_delays(3, 0, 2, 0, 0);
        axi_rx_cnt = 0;
        for (i = 0; i < 8; i = i + 1) ram[328 + i] = 32'hE200_0000 + i;
        dma_start(32'h0000_0520, 32'h4000_0000, 32'd8, 1'b0, 1'b0);
        wait_done(400, st);
        for (i = 0; i < 8; i = i + 1)
            check(axi_fifo_rx[i] === (32'hE200_0000 + i), "T9b: W antes de AW");
        clear_status_flags();

        bfm_set_delays(0, 0, 0, 3, 4);
        axi_tx_idx = 0;
        for (i = 0; i < 8; i = i + 1) axi_fifo_tx[i] = 32'hE300_0000 + i;
        dma_start(32'h0000_0540, 32'h4000_0004, 32'd8, 1'b1, 1'b0);
        wait_done(400, st);
        for (i = 0; i < 8; i = i + 1)
            check(ram[336 + i] === (32'hE300_0000 + i), "T9c: leitura AXI lenta");
        clear_status_flags();

        ram_stall_mode = 1'b0;
        bfm_set_delays(0, 0, 0, 0, 0);

        // T10: Tratamento de erros (BRESP, RRESP e START durante BUSY)
        bfm_fifo_mode     = 1'b1;
        axi_rx_cnt        = 0;
        axi_wr_tx_cnt     = 0;
        bfm_err_on_wr_idx = 2;
        dma_start(32'h0000_0040, 32'h5000_0000, 32'd8, 1'b0, 1'b0);
        wait_done(200, st);
        check(st === 32'h6, "T10a: DONE=1 e ERR=1 apos BRESP!=0");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'd2, "T10a: XFER_CNT != 2");
        bfm_err_on_wr_idx = -1;
        clear_status_flags();
        cfg_read(REG_STATUS, rval); check(rval === 32'h0, "T10a: W1C limpa DONE/ERR");

        axi_tx_idx        = 0;
        axi_rd_tx_cnt     = 0;
        bfm_err_on_rd_idx = 3;
        dma_start(32'h0000_0600, 32'h5000_0004, 32'd8, 1'b1, 1'b0);
        wait_done(200, st);
        check(st === 32'h6, "T10b: DONE=1 e ERR=1 apos RRESP!=0");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'd3, "T10b: XFER_CNT != 3");
        bfm_err_on_rd_idx = -1;
        clear_status_flags();

        bfm_set_delays(2, 2, 0, 0, 0);
        axi_rx_cnt = 0;
        for (i = 0; i < 6; i = i + 1) ram[400 + i] = 32'hF100_0000 + i;
        dma_start(32'h0000_0640, 32'h5000_0010, 32'd6, 1'b0, 1'b0);
        cfg_read (REG_STATUS,   rval); check(rval[0] === 1'b1, "T10c: BUSY=1 apos START");
        cfg_write(REG_MEM_ADDR, 32'hDEAD_BEEF, 4'b1111);
        cfg_write(REG_CTRL,     32'b0001,      4'b0001);
        cfg_read (REG_MEM_ADDR, rval); check(rval === 32'h0000_0640, "T10c: MEM_ADDR protegido");
        cfg_read (REG_STATUS,   rval); check(rval[2] === 1'b1,       "T10c: START com BUSY seta ERR");
        wait_done(300, st);
        check(st === 32'h6, "T10c: transferencia original conclui");
        for (i = 0; i < 6; i = i + 1)
            check(axi_fifo_rx[i] === (32'hF100_0000 + i), "T10c: dados preservados");
        clear_status_flags();
        bfm_set_delays(0, 0, 0, 0, 0);

        // T11: SOFT_RST no meio da transferência e recuperação
        bfm_set_delays(5, 5, 0, 0, 0);
        axi_rx_cnt = 0;
        dma_start(32'h0000_0640, 32'h6000_0000, 32'd16, 1'b0, 1'b0);
        repeat (5) @(posedge clk);

        ignore_axi_check = 1'b1;
        cfg_write(REG_CTRL, 32'b1000, 4'b0001);
        bfm_reset_state();
        @(posedge clk);
        ignore_axi_check = 1'b0;

        cfg_read(REG_STATUS,   rval); check(rval === 32'h0, "T11: STATUS zerado");
        cfg_read(REG_XFER_CNT, rval); check(rval === 32'h0, "T11: XFER_CNT zerado");
        check(!mem_req && !m_axi_awvalid && !m_axi_wvalid && !m_axi_arvalid, "T11: barramentos ociosos");

        bfm_set_delays(0, 0, 0, 0, 0);
        axi_rx_cnt = 0;
        cfg_write(REG_XFER_LEN, 32'd4,    4'b1111);
        cfg_write(REG_CTRL,     32'b0001, 4'b0001);
        wait_done(200, st);
        check(st === 32'h2 && axi_rx_cnt == 4, "T11: recuperacao pos SOFT_RST");
        clear_status_flags();

        // T12: Estresse aleatório (20 transferências com stalls aleatórios)
        bfm_rand_delays = 1'b1;
        ram_stall_mode  = 1'b1;
        for (t = 0; t < 20; t = t + 1) begin
            r_dir         = $urandom_range(0, 1);
            r_inc         = $urandom_range(0, 1);
            len           = $urandom_range(1, 32);
            m_base        = $urandom_range(0, 500);
            a_base        = $urandom_range(0, 200);
            bfm_fifo_mode = !r_inc;

            if (!r_dir) begin
                axi_rx_cnt = 0;
                for (i = 0; i < len; i = i + 1) ram[m_base + i] = $urandom;
            end else begin
                axi_tx_idx = 0;
                for (i = 0; i < len; i = i + 1) begin
                    if (bfm_fifo_mode) axi_fifo_tx[i]      = $urandom;
                    else               axi_mem[a_base + i] = $urandom;
                end
            end

            dma_start(m_base << 2, 32'h7000_0000 + (a_base << 2), len, r_dir, r_inc);
            wait_done(len * 40 + 50, st);
            check(st === 32'h2, "T12: STATUS esperado DONE=1");
            cfg_read(REG_XFER_CNT, rval);
            check(rval === len, "T12: XFER_CNT != XFER_LEN");

            for (i = 0; i < len; i = i + 1) begin
                if (!r_dir) begin
                    if (bfm_fifo_mode) check(axi_fifo_rx[i]    === ram[m_base + i], "T12: RAM->AXI FIFO");
                    else               check(axi_mem[a_base+i] === ram[m_base + i], "T12: RAM->AXI INC");
                end else begin
                    if (bfm_fifo_mode) check(ram[m_base + i] === axi_fifo_tx[i],    "T12: AXI->RAM FIFO");
                    else               check(ram[m_base + i] === axi_mem[a_base+i], "T12: AXI->RAM INC");
                end
            end
            clear_status_flags();
        end

        if (errors == 0)
            $display("PASS: tb_dma_controller");
        else
            $display("FAIL: tb_dma_controller com %0d erro(s)", errors);

        $finish;
    end
endmodule
