`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_fsm - orquestrador principal (10 estados).
//   ST_IDLE       espera start_pulse_i; limpa buffers e acumuladores
//   ST_CFG_DMA_A  comando DMA: ADDR_A -> AXI_BASE+0x0, N*N palavras, DIR = 0
//   ST_WAIT_DMA_A espera o fim da carga de A
//   ST_CFG_DMA_B  comando DMA: ADDR_B -> AXI_BASE+0x4, N*N palavras, DIR = 0
//   ST_WAIT_DMA_B espera o fim da carga de B
//   ST_COMPUTE    skew_en = array_en = 1 por T_COMP = 3N-2 ciclos
//   ST_DRAIN_C    1 ciclo de carga (PEs copiam o resultado reduzido para c_shift_r)
//                 + N ciclos com drain_en = 1 (malha -> coproc_output_buf)
//   ST_CFG_DMA_C  comando DMA: AXI_BASE+0x8 -> ADDR_C, N*N palavras, DIR = 1
//   ST_WAIT_DMA_C espera a gravação de C na RAM
//   ST_DONE       done_pulse_o (STATUS.DONE / irq) e volta a ST_IDLE
// Erro reportado pelo DMA: err_pulse_o e retorno direto a ST_IDLE (sem DONE).
// -----------------------------------------------------------------------------
module coproc_fsm #(
    parameter integer          ARRAY_SIZE = 4,
    parameter integer          ADDR_WIDTH = 32,
    parameter integer          CNT_WIDTH  = 16,
    parameter [ADDR_WIDTH-1:0] AXI_BASE   = 32'h2000_0000
) (
    input  wire                  clk_i,
    input  wire                  rst_n_i,

    input  wire                  start_pulse_i,
    input  wire                  soft_rst_i,
    input  wire [ADDR_WIDTH-1:0] addr_a_i,
    input  wire [ADDR_WIDTH-1:0] addr_b_i,
    input  wire [ADDR_WIDTH-1:0] addr_c_i,
    output wire                  busy_o,
    output reg                   done_pulse_o,
    output reg                   err_pulse_o,

    output reg                   dma_cmd_start_o,
    output reg                   dma_cmd_dir_o,
    output reg  [ADDR_WIDTH-1:0] dma_cmd_mem_addr_o,
    output reg  [ADDR_WIDTH-1:0] dma_cmd_axi_addr_o,
    output wire [CNT_WIDTH-1:0]  dma_cmd_len_o,
    input  wire                  dma_cmd_done_i,
    input  wire                  dma_cmd_err_i,

    output reg                   buf_clear_o,
    output reg                   skew_en_o,
    output reg                   array_en_o,
    output reg                   array_clr_o,
    output reg                   drain_en_o
);
    localparam integer N      = ARRAY_SIZE;
    localparam integer T_COMP = 3*N - 2;

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_CFG_DMA_A  = 4'd1;
    localparam [3:0] ST_WAIT_DMA_A = 4'd2;
    localparam [3:0] ST_CFG_DMA_B  = 4'd3;
    localparam [3:0] ST_WAIT_DMA_B = 4'd4;
    localparam [3:0] ST_COMPUTE    = 4'd5;
    localparam [3:0] ST_DRAIN_C    = 4'd6;
    localparam [3:0] ST_CFG_DMA_C  = 4'd7;
    localparam [3:0] ST_WAIT_DMA_C = 4'd8;
    localparam [3:0] ST_DONE       = 4'd9;

    localparam [ADDR_WIDTH-1:0] AXI_IN_A  = AXI_BASE + 32'h0;
    localparam [ADDR_WIDTH-1:0] AXI_IN_B  = AXI_BASE + 32'h4;
    localparam [ADDR_WIDTH-1:0] AXI_OUT_C = AXI_BASE + 32'h8;

    reg [3:0] state_r;
    reg [3:0] next_state;
    reg [7:0] cnt_r;

    assign busy_o        = (state_r != ST_IDLE);
    assign dma_cmd_len_o = N * N;

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            state_r <= ST_IDLE;
            cnt_r   <= 8'd0;
        end else if (soft_rst_i) begin
            state_r <= ST_IDLE;
            cnt_r   <= 8'd0;
        end else begin
            state_r <= next_state;
            if (next_state != state_r)
                cnt_r <= 8'd0;
            else if (state_r == ST_COMPUTE || state_r == ST_DRAIN_C)
                cnt_r <= cnt_r + 8'd1;
        end
    end

    always @(*) begin
        next_state         = state_r;
        done_pulse_o       = 1'b0;
        err_pulse_o        = 1'b0;
        dma_cmd_start_o    = 1'b0;
        dma_cmd_dir_o      = 1'b0;
        dma_cmd_mem_addr_o = addr_a_i;
        dma_cmd_axi_addr_o = AXI_IN_A;
        buf_clear_o        = soft_rst_i;
        array_clr_o        = soft_rst_i;
        skew_en_o          = 1'b0;
        array_en_o         = 1'b0;
        drain_en_o         = 1'b0;

        case (state_r)
            ST_IDLE: begin
                if (start_pulse_i) begin
                    buf_clear_o = 1'b1;
                    array_clr_o = 1'b1;
                    next_state  = ST_CFG_DMA_A;
                end
            end

            ST_CFG_DMA_A: begin
                dma_cmd_start_o    = 1'b1;
                dma_cmd_mem_addr_o = addr_a_i;
                dma_cmd_axi_addr_o = AXI_IN_A;
                next_state         = ST_WAIT_DMA_A;
            end

            ST_WAIT_DMA_A: begin
                if (dma_cmd_done_i) begin
                    err_pulse_o = dma_cmd_err_i;
                    next_state  = dma_cmd_err_i ? ST_IDLE : ST_CFG_DMA_B;
                end
            end

            ST_CFG_DMA_B: begin
                dma_cmd_start_o    = 1'b1;
                dma_cmd_mem_addr_o = addr_b_i;
                dma_cmd_axi_addr_o = AXI_IN_B;
                next_state         = ST_WAIT_DMA_B;
            end

            ST_WAIT_DMA_B: begin
                if (dma_cmd_done_i) begin
                    err_pulse_o = dma_cmd_err_i;
                    next_state  = dma_cmd_err_i ? ST_IDLE : ST_COMPUTE;
                end
            end

            ST_COMPUTE: begin
                skew_en_o  = 1'b1;
                array_en_o = 1'b1;
                if (cnt_r == T_COMP - 1)
                    next_state = ST_DRAIN_C;
            end

            ST_DRAIN_C: begin
                drain_en_o = (cnt_r != 8'd0);
                if (cnt_r == N)
                    next_state = ST_CFG_DMA_C;
            end

            ST_CFG_DMA_C: begin
                dma_cmd_start_o    = 1'b1;
                dma_cmd_dir_o      = 1'b1;
                dma_cmd_mem_addr_o = addr_c_i;
                dma_cmd_axi_addr_o = AXI_OUT_C;
                next_state         = ST_WAIT_DMA_C;
            end

            ST_WAIT_DMA_C: begin
                if (dma_cmd_done_i) begin
                    err_pulse_o = dma_cmd_err_i;
                    next_state  = dma_cmd_err_i ? ST_IDLE : ST_DONE;
                end
            end

            ST_DONE: begin
                done_pulse_o = 1'b1;
                next_state   = ST_IDLE;
            end

            default: next_state = ST_IDLE;
        endcase
    end
endmodule
