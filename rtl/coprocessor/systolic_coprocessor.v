`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// systolic_coprocessor - acelerador de C = A x B (ARRAY_SIZE x ARRAY_SIZE, INT32) com
// malha sistólica Output-Stationary.
//   Core -> coproc_cfg_* (MMIO 0x1000_0000) -> coproc_regs
//   coproc_fsm -> coproc_dma_ctrl -> dma_cfg_* (dma_controller do memory_front_end)
//   dma_controller -> s_axi_* (AXI4-Lite) -> coproc_axi_slave -> buffers
//   irq_o sobe só depois que o DMA termina de gravar C na RAM.
// Parâmetros:
//   ARRAY_SIZE : 2..8 (dimensão da malha e das matrizes)
//   ROUND_MODE : 0 = truncamento, 1 = arredondamento round-half-up (só um é sintetizado)
//   SHIFT_BITS : deslocamento à direita na redução do acumulador para 32 bits
// -----------------------------------------------------------------------------
module systolic_coprocessor #(
    parameter integer ARRAY_SIZE = 4,
    parameter integer DATA_WIDTH = 32,
    parameter integer ADDR_WIDTH = 32,
    parameter integer ROUND_MODE = 0,
    parameter integer SHIFT_BITS = 0
) (
    input  wire                    clk_i,
    input  wire                    rst_n_i,

    output wire                    irq_o,

    // MMIO slave (Core, via memory_decoder)
    input  wire                    coproc_cfg_req_i,
    input  wire                    coproc_cfg_we_i,
    input  wire [3:0]              coproc_cfg_be_i,
    input  wire [7:0]              coproc_cfg_addr_i,
    input  wire [DATA_WIDTH-1:0]   coproc_cfg_wdata_i,
    output wire [DATA_WIDTH-1:0]   coproc_cfg_rdata_o,
    output wire                    coproc_cfg_ready_o,

    // Mestre de configuração do DMA
    output wire                    dma_cfg_req_o,
    output wire                    dma_cfg_we_o,
    output wire [3:0]              dma_cfg_be_o,
    output wire [7:0]              dma_cfg_addr_o,
    output wire [DATA_WIDTH-1:0]   dma_cfg_wdata_o,
    input  wire [DATA_WIDTH-1:0]   dma_cfg_rdata_i,
    input  wire                    dma_cfg_ready_i,

    // AXI4-Lite slave (dma_controller)
    input  wire [ADDR_WIDTH-1:0]   s_axi_awaddr_i,
    input  wire [2:0]              s_axi_awprot_i,
    input  wire                    s_axi_awvalid_i,
    output wire                    s_axi_awready_o,
    input  wire [DATA_WIDTH-1:0]   s_axi_wdata_i,
    input  wire [3:0]              s_axi_wstrb_i,
    input  wire                    s_axi_wvalid_i,
    output wire                    s_axi_wready_o,
    output wire [1:0]              s_axi_bresp_o,
    output wire                    s_axi_bvalid_o,
    input  wire                    s_axi_bready_i,
    input  wire [ADDR_WIDTH-1:0]   s_axi_araddr_i,
    input  wire [2:0]              s_axi_arprot_i,
    input  wire                    s_axi_arvalid_i,
    output wire                    s_axi_arready_o,
    output wire [DATA_WIDTH-1:0]   s_axi_rdata_o,
    output wire [1:0]              s_axi_rresp_o,
    output wire                    s_axi_rvalid_o,
    input  wire                    s_axi_rready_i
);
    localparam integer          N         = ARRAY_SIZE;
    localparam integer          CNT_WIDTH = 16;                 // largura do XFER_LEN do DMA
    localparam [ADDR_WIDTH-1:0] AXI_BASE  = 32'h2000_0000;
    // Acumulador: 2*DW + clog2(N) bits (67 para N = 8), e no mínimo SHIFT_BITS + DW
    localparam integer ACC_MAC   = 2*DATA_WIDTH + $clog2(N);
    localparam integer ACC_WIDTH = (ACC_MAC > SHIFT_BITS + DATA_WIDTH) ? ACC_MAC
                                                                      : SHIFT_BITS + DATA_WIDTH;

    // Parâmetro fora da faixa: instancia um módulo inexistente para falhar na elaboração
    generate
        if (ARRAY_SIZE < 2 || ARRAY_SIZE > 8) begin : g_param_check
            ARRAY_SIZE_deve_estar_entre_2_e_8 u_param_error ();
        end
    endgenerate

    // ---- Sinais internos
    wire                    start_pulse_w;
    wire                    soft_rst_w;
    wire [ADDR_WIDTH-1:0]   addr_a_w;
    wire [ADDR_WIDTH-1:0]   addr_b_w;
    wire [ADDR_WIDTH-1:0]   addr_c_w;
    wire                    busy_w;
    wire                    done_pulse_w;
    wire                    err_pulse_w;

    wire                    dma_cmd_start_w;
    wire                    dma_cmd_dir_w;
    wire [ADDR_WIDTH-1:0]   dma_cmd_mem_addr_w;
    wire [ADDR_WIDTH-1:0]   dma_cmd_axi_addr_w;
    wire [CNT_WIDTH-1:0]    dma_cmd_len_w;
    wire                    dma_cmd_done_w;
    wire                    dma_cmd_err_w;
    wire                    dma_rst_busy_w;

    wire                    buf_clear_w;
    wire                    skew_en_w;
    wire                    array_en_w;
    wire                    array_clr_w;
    wire                    drain_en_w;

    wire                    wr_a_w;
    wire                    wr_b_w;
    wire [DATA_WIDTH-1:0]   wr_data_w;
    wire                    rd_c_w;
    wire [DATA_WIDTH-1:0]   rd_c_data_w;

    wire [N*DATA_WIDTH-1:0] a_skew_w;
    wire [N*DATA_WIDTH-1:0] b_skew_w;
    wire [N*DATA_WIDTH-1:0] c_drain_w;

    coproc_regs #(
        .ARRAY_SIZE (N),
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_regs (
        .clk_i              (clk_i),
        .rst_n_i            (rst_n_i),
        .coproc_cfg_req_i   (coproc_cfg_req_i),
        .coproc_cfg_we_i    (coproc_cfg_we_i),
        .coproc_cfg_be_i    (coproc_cfg_be_i),
        .coproc_cfg_addr_i  (coproc_cfg_addr_i),
        .coproc_cfg_wdata_i (coproc_cfg_wdata_i),
        .coproc_cfg_rdata_o (coproc_cfg_rdata_o),
        .coproc_cfg_ready_o (coproc_cfg_ready_o),
        .irq_o              (irq_o),
        .start_pulse_o      (start_pulse_w),
        .soft_rst_o         (soft_rst_w),
        .addr_a_o           (addr_a_w),
        .addr_b_o           (addr_b_w),
        .addr_c_o           (addr_c_w),
        .busy_i             (busy_w),
        .done_pulse_i       (done_pulse_w),
        .err_pulse_i        (err_pulse_w)
    );

    coproc_fsm #(
        .ARRAY_SIZE (N),
        .ADDR_WIDTH (ADDR_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH),
        .AXI_BASE   (AXI_BASE)
    ) u_fsm (
        .clk_i              (clk_i),
        .rst_n_i            (rst_n_i),
        .start_pulse_i      (start_pulse_w),
        .soft_rst_i         (soft_rst_w),
        .addr_a_i           (addr_a_w),
        .addr_b_i           (addr_b_w),
        .addr_c_i           (addr_c_w),
        .busy_o             (busy_w),
        .done_pulse_o       (done_pulse_w),
        .err_pulse_o        (err_pulse_w),
        .dma_cmd_start_o    (dma_cmd_start_w),
        .dma_cmd_dir_o      (dma_cmd_dir_w),
        .dma_cmd_mem_addr_o (dma_cmd_mem_addr_w),
        .dma_cmd_axi_addr_o (dma_cmd_axi_addr_w),
        .dma_cmd_len_o      (dma_cmd_len_w),
        .dma_cmd_done_i     (dma_cmd_done_w),
        .dma_cmd_err_i      (dma_cmd_err_w),
        .buf_clear_o        (buf_clear_w),
        .skew_en_o          (skew_en_w),
        .array_en_o         (array_en_w),
        .array_clr_o        (array_clr_w),
        .drain_en_o         (drain_en_w)
    );

    coproc_dma_ctrl #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .CNT_WIDTH  (CNT_WIDTH)
    ) u_dma_ctrl (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .soft_rst_i      (soft_rst_w),
        .cmd_start_i     (dma_cmd_start_w),
        .cmd_dir_i       (dma_cmd_dir_w),
        .cmd_mem_addr_i  (dma_cmd_mem_addr_w),
        .cmd_axi_addr_i  (dma_cmd_axi_addr_w),
        .cmd_len_i       (dma_cmd_len_w),
        .cmd_done_o      (dma_cmd_done_w),
        .cmd_err_o       (dma_cmd_err_w),
        .dma_cfg_req_o   (dma_cfg_req_o),
        .dma_cfg_we_o    (dma_cfg_we_o),
        .dma_cfg_be_o    (dma_cfg_be_o),
        .dma_cfg_addr_o  (dma_cfg_addr_o),
        .dma_cfg_wdata_o (dma_cfg_wdata_o),
        .dma_cfg_rdata_i (dma_cfg_rdata_i),
        .dma_cfg_ready_i (dma_cfg_ready_i),
        .dma_rst_busy_o  (dma_rst_busy_w)
    );

    coproc_axi_slave #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH),
        .AXI_BASE   (AXI_BASE)
    ) u_axi_slave (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        // segura o escravo até o DMA também ter sido reiniciado
        .soft_rst_i      (soft_rst_w || dma_rst_busy_w),
        .s_axi_awaddr_i  (s_axi_awaddr_i),
        .s_axi_awprot_i  (s_axi_awprot_i),
        .s_axi_awvalid_i (s_axi_awvalid_i),
        .s_axi_awready_o (s_axi_awready_o),
        .s_axi_wdata_i   (s_axi_wdata_i),
        .s_axi_wstrb_i   (s_axi_wstrb_i),
        .s_axi_wvalid_i  (s_axi_wvalid_i),
        .s_axi_wready_o  (s_axi_wready_o),
        .s_axi_bresp_o   (s_axi_bresp_o),
        .s_axi_bvalid_o  (s_axi_bvalid_o),
        .s_axi_bready_i  (s_axi_bready_i),
        .s_axi_araddr_i  (s_axi_araddr_i),
        .s_axi_arprot_i  (s_axi_arprot_i),
        .s_axi_arvalid_i (s_axi_arvalid_i),
        .s_axi_arready_o (s_axi_arready_o),
        .s_axi_rdata_o   (s_axi_rdata_o),
        .s_axi_rresp_o   (s_axi_rresp_o),
        .s_axi_rvalid_o  (s_axi_rvalid_o),
        .s_axi_rready_i  (s_axi_rready_i),
        .wr_a_en_o       (wr_a_w),
        .wr_b_en_o       (wr_b_w),
        .wr_data_o       (wr_data_w),
        .rd_c_en_o       (rd_c_w),
        .rd_c_data_i     (rd_c_data_w)
    );

    coproc_input_skew_buf #(
        .ARRAY_SIZE (N),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_in_buf (
        .clk_i     (clk_i),
        .rst_n_i   (rst_n_i),
        .clear_i   (buf_clear_w),
        .wr_a_en_i (wr_a_w),
        .wr_b_en_i (wr_b_w),
        .wr_data_i (wr_data_w),
        .skew_en_i (skew_en_w),
        .a_edge_o  (a_skew_w),
        .b_edge_o  (b_skew_w)
    );

    systolic_array #(
        .ARRAY_SIZE (N),
        .DATA_WIDTH (DATA_WIDTH),
        .ACC_WIDTH  (ACC_WIDTH),
        .ROUND_MODE (ROUND_MODE),
        .SHIFT_BITS (SHIFT_BITS)
    ) u_array (
        .clk_i      (clk_i),
        .rst_n_i    (rst_n_i),
        .en_i       (array_en_w),
        .clr_i      (array_clr_w),
        .drain_en_i (drain_en_w),
        .a_edge_i   (a_skew_w),
        .b_edge_i   (b_skew_w),
        .c_drain_o  (c_drain_w)
    );

    coproc_output_buf #(
        .ARRAY_SIZE (N),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_out_buf (
        .clk_i       (clk_i),
        .rst_n_i     (rst_n_i),
        .clear_i     (buf_clear_w),
        .drain_en_i  (drain_en_w),
        .c_drain_i   (c_drain_w),
        .rd_c_en_i   (rd_c_w),
        .rd_c_data_o (rd_c_data_w)
    );
endmodule
