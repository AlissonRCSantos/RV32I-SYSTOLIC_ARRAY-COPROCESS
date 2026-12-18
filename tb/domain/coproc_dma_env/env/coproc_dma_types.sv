// Tipos comuns do coproc_dma_env
typedef enum {PH_IDLE, PH_DMA_A, PH_DMA_B, PH_COMPUTE, PH_DMA_C} coproc_phase_e;

typedef enum {L_DISJOINT, L_ADJACENT, L_INPLACE_A, L_INPLACE_B, L_BOUND_LOW, L_BOUND_HIGH} coproc_layout_e;

typedef enum {AR_RANDOM, AR_SMALL, AR_IDENT, AR_ZERO, AR_MAXPOS, AR_MINNEG, AR_SIGNMIX, AR_GUARD} coproc_arith_e;

// Mapa de enderecos do coproc_axi_slave / coproc_regs
localparam bit [31:0] COPROC_AXI_IN_A  = 32'h2000_0000;
localparam bit [31:0] COPROC_AXI_IN_B  = 32'h2000_0004;
localparam bit [31:0] COPROC_AXI_OUT_C = 32'h2000_0008;

localparam bit [7:0]  R_CTRL   = 8'h00;
localparam bit [7:0]  R_STATUS = 8'h04;
localparam bit [7:0]  R_ADDR_A = 8'h08;
localparam bit [7:0]  R_ADDR_B = 8'h0C;
localparam bit [7:0]  R_ADDR_C = 8'h10;
localparam bit [7:0]  R_DIM_M  = 8'h14;
localparam bit [7:0]  R_DIM_N  = 8'h18;
localparam bit [7:0]  R_DIM_K  = 8'h1C;

localparam int unsigned RAM_WORDS = 16384;   // 64 KB do dma_mem_agent
