`timescale 1ns/1ps

// Máquina de estados finitos (7 estados) de controle bidirecional do DMA.
module dma_fsm (
    input  wire clk_i,
    input  wire rst_n_i,
    input  wire soft_rst_i,

    input  wire start_i,
    input  wire dir_i,
    input  wire xfer_len_zero_i,
    input  wire last_word_i,

    input  wire mem_done_i,
    input  wire axi_done_i,
    input  wire axi_err_i,

    output reg  addr_load_o,
    output reg  addr_step_o,
    output reg  mem_rd_en_o,
    output reg  mem_wr_en_o,
    output reg  axi_wr_req_o,
    output reg  axi_rd_req_o,
    output reg  cap_mem_data_o,
    output reg  cap_axi_data_o,

    output wire busy_o,
    output reg  done_pulse_o,
    output reg  err_pulse_o
);
    localparam [2:0] S_IDLE       = 3'd0;
    localparam [2:0] S_MEM_READ   = 3'd1;
    localparam [2:0] S_AXI_WRITE  = 3'd2;
    localparam [2:0] S_AXI_READ   = 3'd3;
    localparam [2:0] S_MEM_WRITE  = 3'd4;
    localparam [2:0] S_NEXT_WORD  = 3'd5;
    localparam [2:0] S_DONE_STATE = 3'd6;

    reg  [2:0] state_r;
    reg  [2:0] next_state;
    wire [2:0] xfer_entry_state = dir_i ? S_AXI_READ : S_MEM_READ;

    // BUSY permanece alto até a borda DONE_STATE -> IDLE (evita janela BUSY=0 && DONE=0)
    assign busy_o = (state_r != S_IDLE);

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i)
            state_r <= S_IDLE;
        else if (soft_rst_i)
            state_r <= S_IDLE;
        else
            state_r <= next_state;
    end

    always @(*) begin
        next_state     = state_r;
        addr_load_o    = 1'b0;
        addr_step_o    = 1'b0;
        mem_rd_en_o    = 1'b0;
        mem_wr_en_o    = 1'b0;
        axi_wr_req_o   = 1'b0;
        axi_rd_req_o   = 1'b0;
        cap_mem_data_o = 1'b0;
        cap_axi_data_o = 1'b0;
        done_pulse_o   = 1'b0;
        err_pulse_o    = 1'b0;

        case (state_r)
            S_IDLE: begin
                if (start_i) begin
                    addr_load_o = 1'b1;
                    next_state  = xfer_len_zero_i ? S_DONE_STATE : xfer_entry_state;
                end
            end

            S_MEM_READ: begin
                mem_rd_en_o = 1'b1;
                if (mem_done_i) begin
                    cap_mem_data_o = 1'b1;
                    next_state     = S_AXI_WRITE;
                end
            end

            S_AXI_WRITE: begin
                axi_wr_req_o = 1'b1;
                if (axi_done_i) begin
                    err_pulse_o = axi_err_i;
                    next_state  = axi_err_i ? S_DONE_STATE : S_NEXT_WORD;
                end
            end

            S_AXI_READ: begin
                axi_rd_req_o = 1'b1;
                if (axi_done_i) begin
                    err_pulse_o    = axi_err_i;
                    cap_axi_data_o = !axi_err_i;
                    next_state     = axi_err_i ? S_DONE_STATE : S_MEM_WRITE;
                end
            end

            S_MEM_WRITE: begin
                mem_wr_en_o = 1'b1;
                if (mem_done_i)
                    next_state = S_NEXT_WORD;
            end

            S_NEXT_WORD: begin
                addr_step_o = 1'b1;
                next_state  = last_word_i ? S_DONE_STATE : xfer_entry_state;
            end

            S_DONE_STATE: begin
                done_pulse_o = 1'b1;
                next_state   = S_IDLE;
            end

            default: next_state = S_IDLE;
        endcase
    end
endmodule
