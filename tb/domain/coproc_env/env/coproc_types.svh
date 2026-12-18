// -----------------------------------------------------------------------------
// coproc_types - mapa de registradores, enderecos AXI, fases e itens de cobertura.
// -----------------------------------------------------------------------------
// MMIO do coprocessador (offsets em coproc_cfg_addr)
localparam bit [7:0] CP_R_CTRL = 8'h00, CP_R_STATUS = 8'h04, CP_R_ADDR_A = 8'h08, CP_R_ADDR_B = 8'h0C,
                     CP_R_ADDR_C = 8'h10, CP_R_DIM_M = 8'h14, CP_R_DIM_N = 8'h18, CP_R_DIM_K = 8'h1C;
// Registradores do DMA (offsets em dma_cfg_addr)
localparam bit [7:0] CP_D_CTRL = 8'h00, CP_D_STATUS = 8'h04, CP_D_MEM_ADDR = 8'h08, CP_D_AXI_ADDR = 8'h0C,
                     CP_D_XFER_LEN = 8'h10, CP_D_XFER_CNT = 8'h14;
// Portas AXI4-Lite do coprocessador
localparam bit [31:0] CP_AXI_IN_A = 32'h2000_0000, CP_AXI_IN_B = 32'h2000_0004, CP_AXI_OUT_C = 32'h2000_0008;

typedef enum {CP_PH_IDLE, CP_PH_A, CP_PH_B, CP_PH_COMPUTE, CP_PH_C} coproc_env_phase_e;

typedef enum {
  MX_IDENTITY,      // A = identidade, B pequeno (C deve ser B)
  MX_SMALL_POS,     // valores pequenos positivos
  MX_SIGNED,        // -1000..1000
  MX_ALT_SIGN,      // sinais alternados
  MX_CORNERS,       // MAX_POS, MIN_NEG, +1, -1, 0
  MX_ZERO,          // matriz nula
  MX_FULL_RANDOM,   // 32 bits aleatorios
  MX_GUARD_BIT      // acumulador com bit de guarda = 1 (difere entre ROUND_MODE 0 e 1)
} matrix_mode_e;

typedef enum {
  COV_OP_START, COV_SOFT_RST, COV_START_BUSY, COV_AB_PAIR, COV_VALUE,
  COV_C_ELEM, COV_AXI, COV_IRQ, COV_B2B
} coproc_cov_kind_e;

typedef enum {IRQ_STAGE_ROSE_AFTER_C, IRQ_STAGE_HELD_HIGH, IRQ_STAGE_CLEARED_W1C} irq_stage_e;
typedef enum {AXI_K_IN_A, AXI_K_IN_B, AXI_K_OUT_C, AXI_K_INVALID} axi_kind_e;

// Evento consolidado publicado pelo scoreboard para o coletor de cobertura
class coproc_cov_item extends uvm_object;
  `uvm_object_utils(coproc_cov_item)
  coproc_cov_kind_e kind;
  bit               irq_en;
  coproc_env_phase_e    phase;
  int               a_val, b_val, val;
  bit               guard_bit;
  axi_kind_e        axi_kind;
  int unsigned      gap;
  irq_stage_e       stage;
  int unsigned      b2b_count;
  function new(string name = "coproc_cov_item");
    super.new(name);
  endfunction
endclass
