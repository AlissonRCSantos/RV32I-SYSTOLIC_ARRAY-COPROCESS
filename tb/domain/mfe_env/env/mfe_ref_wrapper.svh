// -----------------------------------------------------------------------------
// mfe_ref_wrapper - fachada do Golden Model do memory_front_end.
//   Padrao : DPI-C -> mfe_dpi_wrapper.c -> mfe_ref_model.py (Python embutido)
//   +define+MFE_NO_DPI : modelo nativo em SystemVerilog (identico ao Python),
//                        para rodar em ambientes sem python3-dev.
// -----------------------------------------------------------------------------
`ifndef MFE_NO_DPI
import "DPI-C" function void dpi_mfe_reset();
import "DPI-C" function int  dpi_mfe_decode_addr(int addr);
import "DPI-C" function int  dpi_mfe_check_arbiter(
  int core_req, int core_we, int core_addr,
  int dma_req,  int dma_we,  int dma_addr,
  int core_ready_obs, int dma_ready_obs
);
import "DPI-C" function void dpi_mfe_mem_write(int port, int addr, int be, int wdata);
import "DPI-C" function int  dpi_mfe_mem_read(int port, int addr, int rdata_obs);
import "DPI-C" function int  dpi_mfe_mem_peek(int addr);
import "DPI-C" function int  dpi_mfe_check_coproc_mmio(int we, int addr, int be, int wdata, int rdata_obs);
import "DPI-C" function int  dpi_mfe_mmio_peek(int addr);
`endif

class mfe_ref_wrapper;
`ifdef MFE_NO_DPI
  bit [31:0] ram  [0:16383];
  bit [31:0] mmio [0:63];

  static function bit [31:0] apply_be(bit [31:0] cur, bit [31:0] wdata, bit [3:0] be);
    bit [31:0] out = cur;
    for (int lane = 0; lane < 4; lane++)
      if (be[lane]) out[lane*8 +: 8] = wdata[lane*8 +: 8];
    return out;
  endfunction
`endif

  function void reset();
`ifdef MFE_NO_DPI
    foreach (ram[i])  ram[i]  = 32'h0;
    foreach (mmio[i]) mmio[i] = 32'h0;
`else
    dpi_mfe_reset();
`endif
  endfunction

  // 0 = RAM, 1 = COPROC_MMIO, 2 = OUT_OF_MAP
  function int decode_addr(bit [31:0] addr);
`ifdef MFE_NO_DPI
    if (addr[31:16] == 16'h0000)  return 0;
    if (addr[31:8]  == 24'h100000) return 1;
    return 2;
`else
    return dpi_mfe_decode_addr(int'(addr));
`endif
  endfunction

  // 0 = OK, 1 = dma_ready!=1, 2 = core_ready_obs divergente
  function int check_arbiter(
    bit core_req, bit core_we, bit [31:0] core_addr,
    bit dma_req,  bit dma_we,  bit [31:0] dma_addr,
    bit core_ready_obs, bit dma_ready_obs
  );
`ifdef MFE_NO_DPI
    bit conflict, exp_ready;
    if (!dma_ready_obs) return 1;
    conflict  = core_req && core_we && dma_req && dma_we && (core_addr[15:2] == dma_addr[15:2]);
    exp_ready = !conflict;
    return (core_ready_obs == exp_ready) ? 0 : 2;
`else
    return dpi_mfe_check_arbiter(
      int'(core_req), int'(core_we), int'(core_addr),
      int'(dma_req),  int'(dma_we),  int'(dma_addr),
      int'(core_ready_obs), int'(dma_ready_obs)
    );
`endif
  endfunction

  function void mem_write(int port, bit [31:0] addr, bit [3:0] be, bit [31:0] wdata);
`ifdef MFE_NO_DPI
    ram[addr[15:2]] = apply_be(ram[addr[15:2]], wdata, be);
`else
    dpi_mfe_mem_write(port, int'(addr), int'(be), int'(wdata));
`endif
  endfunction

  // 0 = OK, 1 = divergente
  function int mem_read(int port, bit [31:0] addr, bit [31:0] rdata_obs);
`ifdef MFE_NO_DPI
    return (ram[addr[15:2]] === rdata_obs) ? 0 : 1;
`else
    return dpi_mfe_mem_read(port, int'(addr), int'(rdata_obs));
`endif
  endfunction

  function bit [31:0] mem_peek(bit [31:0] addr);
`ifdef MFE_NO_DPI
    return ram[addr[15:2]];
`else
    return int unsigned'(dpi_mfe_mem_peek(int'(addr)));
`endif
  endfunction

  // 0 = OK, 1 = divergente (em leituras)
  function int check_coproc_mmio(bit we, bit [7:0] addr, bit [3:0] be, bit [31:0] wdata, bit [31:0] rdata_obs);
`ifdef MFE_NO_DPI
    if (we) begin
      mmio[addr[7:2]] = apply_be(mmio[addr[7:2]], wdata, be);
      return 0;
    end
    return (mmio[addr[7:2]] === rdata_obs) ? 0 : 1;
`else
    return dpi_mfe_check_coproc_mmio(int'(we), int'(addr), int'(be), int'(wdata), int'(rdata_obs));
`endif
  endfunction

  function bit [31:0] mmio_peek(bit [7:0] addr);
`ifdef MFE_NO_DPI
    return mmio[addr[7:2]];
`else
    return int unsigned'(dpi_mfe_mmio_peek(int'(addr)));
`endif
  endfunction
endclass
