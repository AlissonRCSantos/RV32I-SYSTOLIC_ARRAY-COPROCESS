`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// coproc_dma_ctrl - traduz um comando da coproc_fsm em acessos aos registradores do
// dma_controller (barramento dma_cfg_*; cada acesso conclui na borda com ready = 1):
//   1. MEM_ADDR (0x08) <= cmd_mem_addr
//   2. AXI_ADDR (0x0C) <= cmd_axi_addr
//   3. XFER_LEN (0x10) <= cmd_len
//   4. CTRL     (0x00) <= START | DIR << 1        (AXI_INC = 0: endereço AXI fixo)
//   5. lê STATUS (0x04) até DONE = 1; guarda ERR
//   6. STATUS   (0x04) <= DONE | ERR              (limpeza W1C)
//   7. pulso cmd_done_o (cmd_err_o = ERR lido no passo 5)
// soft_rst_i aborta o comando e escreve CTRL.SOFT_RST (bit 3) no DMA; enquanto essa
// escrita está pendente, dma_rst_busy_o = 1 (usado para segurar o escravo AXI).
// -----------------------------------------------------------------------------
module coproc_dma_ctrl #(
    parameter integer ADDR_WIDTH = 32,
    parameter integer DATA_WIDTH = 32,
    parameter integer CNT_WIDTH  = 16
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,
    input  wire                    soft_rst_i,

    input  wire                    cmd_start_i,
    input  wire                    cmd_dir_i,
    input  wire [ADDR_WIDTH-1:0]   cmd_mem_addr_i,
    input  wire [ADDR_WIDTH-1:0]   cmd_axi_addr_i,
    input  wire [CNT_WIDTH-1:0]    cmd_len_i,
    output wire                    cmd_done_o,
    output wire                    cmd_err_o,

    output reg                     dma_cfg_req_o,
    output reg                     dma_cfg_we_o,
    output wire [DATA_WIDTH/8-1:0] dma_cfg_be_o,
    output reg  [7:0]              dma_cfg_addr_o,
    output reg  [DATA_WIDTH-1:0]   dma_cfg_wdata_o,
    input  wire [DATA_WIDTH-1:0]   dma_cfg_rdata_i,
    input  wire                    dma_cfg_ready_i,

    output wire                    dma_rst_busy_o
);
    // Registradores do dma_controller
    localparam [7:0] DMA_CTRL     = 8'h00;
    localparam [7:0] DMA_STATUS   = 8'h04;
    localparam [7:0] DMA_MEM_ADDR = 8'h08;
    localparam [7:0] DMA_AXI_ADDR = 8'h0C;
    localparam [7:0] DMA_XFER_LEN = 8'h10;

    localparam integer ST_DONE_BIT = 1;
    localparam integer ST_ERR_BIT  = 2;

    localparam [3:0] S_IDLE     = 4'd0;
    localparam [3:0] S_WR_MEM   = 4'd1;
    localparam [3:0] S_WR_AXI   = 4'd2;
    localparam [3:0] S_WR_LEN   = 4'd3;
    localparam [3:0] S_WR_CTRL  = 4'd4;
    localparam [3:0] S_POLL     = 4'd5;
    localparam [3:0] S_CLR      = 4'd6;
    localparam [3:0] S_DONE     = 4'd7;
    localparam [3:0] S_RST      = 4'd8;

    reg [3:0]            state_r;
    reg                  dir_r;
    reg                  err_r;
    reg [ADDR_WIDTH-1:0] mem_addr_r;
    reg [ADDR_WIDTH-1:0] axi_addr_r;
    reg [CNT_WIDTH-1:0]  len_r;

    assign dma_cfg_be_o   = {(DATA_WIDTH/8){1'b1}};
    assign cmd_done_o     = (state_r == S_DONE);
    assign cmd_err_o      = (state_r == S_DONE) && err_r;
    assign dma_rst_busy_o = (state_r == S_RST);

    always @(*) begin
        dma_cfg_req_o   = 1'b1;
        dma_cfg_we_o    = 1'b1;
        dma_cfg_addr_o  = DMA_CTRL;
        dma_cfg_wdata_o = {DATA_WIDTH{1'b0}};

        case (state_r)
            S_WR_MEM:  begin dma_cfg_addr_o = DMA_MEM_ADDR; dma_cfg_wdata_o = mem_addr_r; end
            S_WR_AXI:  begin dma_cfg_addr_o = DMA_AXI_ADDR; dma_cfg_wdata_o = axi_addr_r; end
            S_WR_LEN:  begin
                dma_cfg_addr_o  = DMA_XFER_LEN;
                dma_cfg_wdata_o = {{(DATA_WIDTH-CNT_WIDTH){1'b0}}, len_r};
            end
            S_WR_CTRL: begin
                dma_cfg_addr_o  = DMA_CTRL;
                dma_cfg_wdata_o = {{(DATA_WIDTH-3){1'b0}}, 1'b0, dir_r, 1'b1};   // AXI_INC=0, DIR, START
            end
            S_POLL:    begin dma_cfg_we_o = 1'b0; dma_cfg_addr_o = DMA_STATUS; end
            S_CLR:     begin
                dma_cfg_addr_o  = DMA_STATUS;
                dma_cfg_wdata_o = {{(DATA_WIDTH-3){1'b0}}, 1'b1, 1'b1, 1'b0};    // W1C de ERR e DONE
            end
            S_RST:     begin
                dma_cfg_addr_o  = DMA_CTRL;
                dma_cfg_wdata_o = {{(DATA_WIDTH-4){1'b0}}, 1'b1, 3'b000};        // SOFT_RST
            end
            default:   begin dma_cfg_req_o = 1'b0; dma_cfg_we_o = 1'b0; end
        endcase
    end

    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            state_r    <= S_IDLE;
            dir_r      <= 1'b0;
            err_r      <= 1'b0;
            mem_addr_r <= {ADDR_WIDTH{1'b0}};
            axi_addr_r <= {ADDR_WIDTH{1'b0}};
            len_r      <= {CNT_WIDTH{1'b0}};
        end else if (soft_rst_i) begin
            state_r <= S_RST;
            err_r   <= 1'b0;
        end else begin
            case (state_r)
                S_IDLE: begin
                    if (cmd_start_i) begin
                        dir_r      <= cmd_dir_i;
                        mem_addr_r <= cmd_mem_addr_i;
                        axi_addr_r <= cmd_axi_addr_i;
                        len_r      <= cmd_len_i;
                        err_r      <= 1'b0;
                        state_r    <= S_WR_MEM;
                    end
                end
                S_WR_MEM:  if (dma_cfg_ready_i) state_r <= S_WR_AXI;
                S_WR_AXI:  if (dma_cfg_ready_i) state_r <= S_WR_LEN;
                S_WR_LEN:  if (dma_cfg_ready_i) state_r <= S_WR_CTRL;
                S_WR_CTRL: if (dma_cfg_ready_i) state_r <= S_POLL;
                S_POLL: begin
                    if (dma_cfg_ready_i && dma_cfg_rdata_i[ST_DONE_BIT]) begin
                        err_r   <= dma_cfg_rdata_i[ST_ERR_BIT];
                        state_r <= S_CLR;
                    end
                end
                S_CLR:     if (dma_cfg_ready_i) state_r <= S_DONE;
                S_DONE:    state_r <= S_IDLE;
                S_RST:     if (dma_cfg_ready_i) state_r <= S_IDLE;
                default:   state_r <= S_IDLE;
            endcase
        end
    end
endmodule
