`timescale 1ns/1ps

// Banco de registradores genéricos do DMA (CTRL, STATUS, MEM_ADDR, AXI_ADDR, XFER_LEN, XFER_CNT).
module dma_regs #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer CNT_WIDTH  = 16
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,

    input  wire                    cfg_req_i,
    input  wire                    cfg_we_i,
    input  wire [DATA_WIDTH/8-1:0] cfg_be_i,
    input  wire [7:0]              cfg_addr_i,
    input  wire [DATA_WIDTH-1:0]   cfg_wdata_i,
    output reg  [DATA_WIDTH-1:0]   cfg_rdata_o,
    output wire                    cfg_ready_o,

    input  wire                    fsm_busy_i,
    input  wire                    fsm_done_pulse_i,
    input  wire                    fsm_err_pulse_i,
    input  wire [CNT_WIDTH-1:0]    xfer_cnt_i,

    output wire                    start_o,
    output wire                    soft_rst_o,
    output wire                    dir_o,
    output wire                    axi_inc_o,
    output wire [ADDR_WIDTH-1:0]   mem_base_o,
    output wire [ADDR_WIDTH-1:0]   axi_base_o,
    output wire [CNT_WIDTH-1:0]    xfer_len_o
);
    localparam [5:0] REG_CTRL     = 6'h00;
    localparam [5:0] REG_STATUS   = 6'h01;
    localparam [5:0] REG_MEM_ADDR = 6'h02;
    localparam [5:0] REG_AXI_ADDR = 6'h03;
    localparam [5:0] REG_XFER_LEN = 6'h04;
    localparam [5:0] REG_XFER_CNT = 6'h05;

    reg                  start_r;
    reg                  dir_r;
    reg                  axi_inc_r;
    reg                  done_r;
    reg                  err_r;
    reg [ADDR_WIDTH-1:0] mem_addr_r;
    reg [ADDR_WIDTH-1:0] axi_addr_r;
    reg [CNT_WIDTH-1:0]  xfer_len_r;

    wire [5:0] reg_idx    = cfg_addr_i[7:2];
    wire       wr_en      = cfg_req_i && cfg_we_i;
    wire       busy_eff   = fsm_busy_i || start_r;
    wire       wr_ctrl    = wr_en && (reg_idx == REG_CTRL);
    wire       wr_status  = wr_en && (reg_idx == REG_STATUS);
    wire       soft_rst_w = wr_ctrl && cfg_be_i[0] && cfg_wdata_i[3];

    function [DATA_WIDTH-1:0] apply_be;
        input [DATA_WIDTH-1:0]   cur;
        input [DATA_WIDTH-1:0]   wdata;
        input [DATA_WIDTH/8-1:0] be;
        integer lane;
        begin
            apply_be = cur;
            for (lane = 0; lane < DATA_WIDTH/8; lane = lane + 1) begin
                if (be[lane])
                    apply_be[lane*8 +: 8] = wdata[lane*8 +: 8];
            end
        end
    endfunction

    wire [DATA_WIDTH-1:0] xfer_len_masked = apply_be(
        {{(DATA_WIDTH-CNT_WIDTH){1'b0}}, xfer_len_r},
        cfg_wdata_i,
        cfg_be_i
    );

    assign cfg_ready_o = 1'b1;
    assign start_o     = start_r;
    assign soft_rst_o  = soft_rst_w;
    assign dir_o       = dir_r;
    assign axi_inc_o   = axi_inc_r;
    assign mem_base_o  = mem_addr_r;
    assign axi_base_o  = axi_addr_r;
    assign xfer_len_o  = xfer_len_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            start_r    <= 1'b0;
            dir_r      <= 1'b0;
            axi_inc_r  <= 1'b0;
            done_r     <= 1'b0;
            err_r      <= 1'b0;
            mem_addr_r <= {ADDR_WIDTH{1'b0}};
            axi_addr_r <= {ADDR_WIDTH{1'b0}};
            xfer_len_r <= {CNT_WIDTH{1'b0}};
        end else if (soft_rst_w) begin
            start_r <= 1'b0;
            done_r  <= 1'b0;
            err_r   <= 1'b0;
        end else begin
            start_r <= 1'b0;

            if (wr_ctrl && cfg_be_i[0] && !busy_eff) begin
                dir_r     <= cfg_wdata_i[1];
                axi_inc_r <= cfg_wdata_i[2];
                start_r   <= cfg_wdata_i[0];
            end

            // Eventos internos têm prioridade sobre limpeza W1C no mesmo ciclo
            if (fsm_done_pulse_i)
                done_r <= 1'b1;
            else if (wr_status && cfg_be_i[0] && cfg_wdata_i[1])
                done_r <= 1'b0;

            if (fsm_err_pulse_i || (wr_ctrl && cfg_be_i[0] && busy_eff && cfg_wdata_i[0]))
                err_r <= 1'b1;
            else if (wr_status && cfg_be_i[0] && cfg_wdata_i[2])
                err_r <= 1'b0;

            if (wr_en && !busy_eff) begin
                case (reg_idx)
                    REG_MEM_ADDR: mem_addr_r <= apply_be(mem_addr_r, cfg_wdata_i, cfg_be_i);
                    REG_AXI_ADDR: axi_addr_r <= apply_be(axi_addr_r, cfg_wdata_i, cfg_be_i);
                    REG_XFER_LEN: xfer_len_r <= xfer_len_masked[CNT_WIDTH-1:0];
                    default: ;
                endcase
            end
        end
    end

    always @(*) begin
        case (reg_idx)
            REG_CTRL:     cfg_rdata_o = {{(DATA_WIDTH-4){1'b0}}, 1'b0, axi_inc_r, dir_r, 1'b0};
            REG_STATUS:   cfg_rdata_o = {{(DATA_WIDTH-3){1'b0}}, err_r, done_r, busy_eff};
            REG_MEM_ADDR: cfg_rdata_o = mem_addr_r;
            REG_AXI_ADDR: cfg_rdata_o = axi_addr_r;
            REG_XFER_LEN: cfg_rdata_o = {{(DATA_WIDTH-CNT_WIDTH){1'b0}}, xfer_len_r};
            REG_XFER_CNT: cfg_rdata_o = {{(DATA_WIDTH-CNT_WIDTH){1'b0}}, xfer_cnt_i};
            default:      cfg_rdata_o = {DATA_WIDTH{1'b0}};
        endcase
    end
endmodule
