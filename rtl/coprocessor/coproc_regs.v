`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_regs - registradores MMIO do coprocessador (base 0x1000_0000 no memory_decoder).
//   0x00 CTRL   R/W   [0] START (auto-limpante) [1] IRQ_EN [2] SOFT_RST (pulso)
//   0x04 STATUS R/W1C [0] BUSY (R/O) [1] DONE (W1C) [2] ERR (W1C)
//   0x08 ADDR_A R/W   0x0C ADDR_B R/W   0x10 ADDR_C R/W   (bits [1:0] sempre 0)
//   0x14 DIM_M  R/O   0x18 DIM_N  R/O   0x1C DIM_K  R/O   (= ARRAY_SIZE)
// Resposta em 1 ciclo (coproc_cfg_ready_o = 1); leitura combinacional.
// START com BUSY = 1 é ignorado e seta ERR. ADDR_* não mudam enquanto BUSY = 1.
// SOFT_RST zera START/DONE/ERR; IRQ_EN e ADDR_* são preservados.
// irq_o = DONE & IRQ_EN (nível, ativo alto).
// -----------------------------------------------------------------------------
module coproc_regs #(
    parameter integer ARRAY_SIZE = 4,
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,

    input  wire                    coproc_cfg_req_i,
    input  wire                    coproc_cfg_we_i,
    input  wire [DATA_WIDTH/8-1:0] coproc_cfg_be_i,
    input  wire [7:0]              coproc_cfg_addr_i,
    input  wire [DATA_WIDTH-1:0]   coproc_cfg_wdata_i,
    output reg  [DATA_WIDTH-1:0]   coproc_cfg_rdata_o,
    output wire                    coproc_cfg_ready_o,
    output wire                    irq_o,

    output wire                    start_pulse_o,
    output wire                    soft_rst_o,
    output wire [ADDR_WIDTH-1:0]   addr_a_o,
    output wire [ADDR_WIDTH-1:0]   addr_b_o,
    output wire [ADDR_WIDTH-1:0]   addr_c_o,
    input  wire                    busy_i,
    input  wire                    done_pulse_i,
    input  wire                    err_pulse_i
);
    localparam [5:0] REG_CTRL   = 6'h00;
    localparam [5:0] REG_STATUS = 6'h01;
    localparam [5:0] REG_ADDR_A = 6'h02;
    localparam [5:0] REG_ADDR_B = 6'h03;
    localparam [5:0] REG_ADDR_C = 6'h04;
    localparam [5:0] REG_DIM_M  = 6'h05;
    localparam [5:0] REG_DIM_N  = 6'h06;
    localparam [5:0] REG_DIM_K  = 6'h07;

    localparam [DATA_WIDTH-1:0] DIM_VALUE = ARRAY_SIZE;

    reg                  start_r;
    reg                  irq_en_r;
    reg                  done_r;
    reg                  err_r;
    reg [ADDR_WIDTH-1:0] addr_a_r;
    reg [ADDR_WIDTH-1:0] addr_b_r;
    reg [ADDR_WIDTH-1:0] addr_c_r;

    wire [5:0] reg_idx    = coproc_cfg_addr_i[7:2];
    wire       wr_en      = coproc_cfg_req_i && coproc_cfg_we_i;
    wire       wr_ctrl    = wr_en && (reg_idx == REG_CTRL)   && coproc_cfg_be_i[0];
    wire       wr_status  = wr_en && (reg_idx == REG_STATUS) && coproc_cfg_be_i[0];
    // BUSY cobre também o ciclo entre a escrita de START e a saída da FSM de ST_IDLE
    wire       busy_eff   = busy_i || start_r;
    wire       soft_rst_w = wr_ctrl && coproc_cfg_wdata_i[2];
    wire       start_req  = wr_ctrl && coproc_cfg_wdata_i[0];

    function [ADDR_WIDTH-1:0] apply_be;
        input [ADDR_WIDTH-1:0]   cur;
        input [DATA_WIDTH-1:0]   wdata;
        input [DATA_WIDTH/8-1:0] be;
        integer lane;
        begin
            apply_be = cur;
            for (lane = 0; lane < DATA_WIDTH/8; lane = lane + 1)
                if (be[lane])
                    apply_be[lane*8 +: 8] = wdata[lane*8 +: 8];
            apply_be[1:0] = 2'b00;   // endereços alinhados em palavra
        end
    endfunction

    assign coproc_cfg_ready_o = 1'b1;
    assign irq_o              = done_r && irq_en_r;
    assign start_pulse_o      = start_r;
    assign soft_rst_o         = soft_rst_w;
    assign addr_a_o           = addr_a_r;
    assign addr_b_o           = addr_b_r;
    assign addr_c_o           = addr_c_r;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            start_r  <= 1'b0;
            irq_en_r <= 1'b0;
            done_r   <= 1'b0;
            err_r    <= 1'b0;
            addr_a_r <= {ADDR_WIDTH{1'b0}};
            addr_b_r <= {ADDR_WIDTH{1'b0}};
            addr_c_r <= {ADDR_WIDTH{1'b0}};
        end else if (soft_rst_w) begin
            start_r  <= 1'b0;
            done_r   <= 1'b0;
            err_r    <= 1'b0;
            irq_en_r <= coproc_cfg_wdata_i[1];
        end else begin
            start_r <= 1'b0;

            if (wr_ctrl) begin
                irq_en_r <= coproc_cfg_wdata_i[1];
                if (start_req && !busy_eff)
                    start_r <= 1'b1;
            end

            // Evento interno tem prioridade sobre a limpeza W1C no mesmo ciclo
            if (done_pulse_i)
                done_r <= 1'b1;
            else if (wr_status && coproc_cfg_wdata_i[1])
                done_r <= 1'b0;

            if (err_pulse_i || (start_req && busy_eff))
                err_r <= 1'b1;
            else if (wr_status && coproc_cfg_wdata_i[2])
                err_r <= 1'b0;

            if (wr_en && !busy_eff) begin
                case (reg_idx)
                    REG_ADDR_A: addr_a_r <= apply_be(addr_a_r, coproc_cfg_wdata_i, coproc_cfg_be_i);
                    REG_ADDR_B: addr_b_r <= apply_be(addr_b_r, coproc_cfg_wdata_i, coproc_cfg_be_i);
                    REG_ADDR_C: addr_c_r <= apply_be(addr_c_r, coproc_cfg_wdata_i, coproc_cfg_be_i);
                    default: ;
                endcase
            end
        end
    end

    always @(*) begin
        case (reg_idx)
            REG_CTRL:   coproc_cfg_rdata_o = {{(DATA_WIDTH-2){1'b0}}, irq_en_r, 1'b0};
            REG_STATUS: coproc_cfg_rdata_o = {{(DATA_WIDTH-3){1'b0}}, err_r, done_r, busy_eff};
            REG_ADDR_A: coproc_cfg_rdata_o = addr_a_r;
            REG_ADDR_B: coproc_cfg_rdata_o = addr_b_r;
            REG_ADDR_C: coproc_cfg_rdata_o = addr_c_r;
            REG_DIM_M:  coproc_cfg_rdata_o = DIM_VALUE;
            REG_DIM_N:  coproc_cfg_rdata_o = DIM_VALUE;
            REG_DIM_K:  coproc_cfg_rdata_o = DIM_VALUE;
            default:    coproc_cfg_rdata_o = {DATA_WIDTH{1'b0}};
        endcase
    end
endmodule
