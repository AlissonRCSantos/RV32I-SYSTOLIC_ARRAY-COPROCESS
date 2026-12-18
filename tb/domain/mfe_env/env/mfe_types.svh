// -----------------------------------------------------------------------------
// mfe_types.svh - tipos, constantes e mapa de enderecos do ambiente mfe_env.
// -----------------------------------------------------------------------------

// Regiao refinada para cobertura do memory_decoder (Spec secao 7)
typedef enum {
  MFE_REG_RAM_LOW,
  MFE_REG_RAM_MID,
  MFE_REG_RAM_HIGH,
  MFE_REG_COPROC_MMIO,
  MFE_REG_OUT_OF_MAP
} mfe_dec_region_e;

// Cenario de concorrencia observado no bus_arbiter (Spec secao 7)
typedef enum {
  CONC_NO_CONFLICT_DIFF_ADDR,
  CONC_READ_READ_SAME_ADDR,
  CONC_CORE_RD_DMA_WR_SAME_ADDR,
  CONC_CORE_WR_DMA_RD_SAME_ADDR,
  CONC_WRITE_WRITE_SAME_ADDR
} mfe_conc_e;

// Tipo de acesso de largura / byte-enable do Core
typedef enum {
  BE_SW,      // 4'b1111
  BE_SH_LO,   // 4'b0011
  BE_SH_HI,   // 4'b1100
  BE_SB0,     // 4'b0001
  BE_SB1,     // 4'b0010
  BE_SB2,     // 4'b0100
  BE_SB3,     // 4'b1000
  BE_OTHER
} mfe_be_kind_e;

// Concorrencia de alto nivel: direcao do DMA x destino do Core
typedef enum {
  DMA_DIR0_CORE_RAM,
  DMA_DIR0_CORE_MMIO,
  DMA_DIR1_CORE_RAM,
  DMA_DIR1_CORE_MMIO
} mfe_dma_conc_e;

// Tipo de evento publicado pelo scoreboard para o mfe_coverage
typedef enum {
  COV_EVT_DECODER,
  COV_EVT_ARBITER,
  COV_EVT_DMA_CONC
} mfe_cov_kind_e;

// Mapa de registradores do dma_controller (offsets em bytes)
localparam bit [7:0] DMA_R_CTRL     = 8'h00;
localparam bit [7:0] DMA_R_STATUS   = 8'h04;
localparam bit [7:0] DMA_R_MEM_ADDR = 8'h08;
localparam bit [7:0] DMA_R_AXI_ADDR = 8'h0C;
localparam bit [7:0] DMA_R_XFER_LEN = 8'h10;
localparam bit [7:0] DMA_R_XFER_CNT = 8'h14;

// Mapa de enderecos do memory_decoder
localparam bit [31:0] MFE_RAM_BASE    = 32'h0000_0000;
localparam bit [31:0] MFE_RAM_END     = 32'h0000_FFFF;
localparam bit [31:0] MFE_COPROC_BASE = 32'h1000_0000;
localparam bit [31:0] MFE_COPROC_END  = 32'h1000_00FF;

localparam int unsigned MFE_RAM_WORDS = 16384;   // 64 KB

function automatic mfe_be_kind_e classify_be(bit [3:0] be);
  case (be)
    4'b1111: return BE_SW;
    4'b0011: return BE_SH_LO;
    4'b1100: return BE_SH_HI;
    4'b0001: return BE_SB0;
    4'b0010: return BE_SB1;
    4'b0100: return BE_SB2;
    4'b1000: return BE_SB3;
    default: return BE_OTHER;
  endcase
endfunction

function automatic mfe_dec_region_e classify_dec_region(bit [31:0] addr);
  if (addr[31:16] == 16'h0000) begin
    if (addr[15:0] <= 16'h00FF)      return MFE_REG_RAM_LOW;
    else if (addr[15:0] >= 16'hFF00) return MFE_REG_RAM_HIGH;
    else                             return MFE_REG_RAM_MID;
  end
  if (addr[31:8] == 24'h100000) return MFE_REG_COPROC_MMIO;
  return MFE_REG_OUT_OF_MAP;
endfunction
