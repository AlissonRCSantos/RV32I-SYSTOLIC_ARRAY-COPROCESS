import "DPI-C" function void   dpi_dma_reset();
import "DPI-C" function void   dpi_dma_configure(int mem_addr, int axi_addr, int xfer_len, int dir, int axi_inc);
import "DPI-C" function int    dpi_dma_step_mem_read(int addr, int data);
import "DPI-C" function int    dpi_dma_step_axi_write(int addr, int data);
import "DPI-C" function int    dpi_dma_step_axi_read(int addr, int data);
import "DPI-C" function int    dpi_dma_step_mem_write(int addr, int data);
import "DPI-C" function void   dpi_dma_axi_error();
import "DPI-C" function int    dpi_dma_is_complete();
import "DPI-C" function int    dpi_dma_count();
import "DPI-C" function int    dpi_dma_check_status(int status_obs, int xfer_cnt_obs);
import "DPI-C" function string dpi_dma_describe();

`uvm_analysis_imp_decl(_cfg)
`uvm_analysis_imp_decl(_mem)
`uvm_analysis_imp_decl(_axi)

class dma_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(dma_scoreboard)

  uvm_analysis_imp_cfg #(dma_cfg_seq_item, dma_scoreboard) cfg_imp;
  uvm_analysis_imp_mem #(dma_mem_seq_item, dma_scoreboard) mem_imp;
  uvm_analysis_imp_axi #(dma_axi_seq_item, dma_scoreboard) axi_imp;

  bit [31:0]   reg_mem_addr, reg_axi_addr, reg_xfer_len;
  bit          reg_dir, reg_axi_inc;
  bit          busy_shadow;
  bit          has_status, has_cnt;
  bit [31:0]   last_status, last_cnt;
  int unsigned num_checks, num_errors;

  function new(string name = "dma_scoreboard", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg_imp = new("cfg_imp", this);
    mem_imp = new("mem_imp", this);
    axi_imp = new("axi_imp", this);
    dpi_dma_reset();
  endfunction

  function void apply_be(inout bit [31:0] dst, input bit [31:0] wdata, input bit [3:0] be);
    for (int i = 0; i < 4; i++)
      if (be[i]) dst[i*8 +: 8] = wdata[i*8 +: 8];
  endfunction

  function void check_rc(int rc, string ctx);
    num_checks++;
    if (rc != 0) begin
      num_errors++;
      `uvm_error("DMA_SCB", $sformatf("[%s] rc=%0d: %s", ctx, rc, dpi_dma_describe()))
    end
  endfunction

  function void write_cfg(dma_cfg_seq_item t);
    if (t.we) begin
      case (t.addr)
        8'h08: if (!busy_shadow) apply_be(reg_mem_addr, t.wdata, t.be);
        8'h0C: if (!busy_shadow) apply_be(reg_axi_addr, t.wdata, t.be);
        8'h10: if (!busy_shadow) begin
                 bit [31:0] tmp = reg_xfer_len;
                 apply_be(tmp, t.wdata, t.be);
                 reg_xfer_len = {16'h0, tmp[15:0]};
               end
        8'h00: if (t.be[0]) begin
                 if (t.wdata[3]) begin
                   busy_shadow = 0; has_status = 0; has_cnt = 0;
                   dpi_dma_reset();
                   `uvm_info("DMA_SCB", "SOFT_RST detectado - modelo resetado", UVM_MEDIUM)
                 end else if (t.wdata[0] && !busy_shadow) begin
                   reg_dir     = t.wdata[1];
                   reg_axi_inc = t.wdata[2];
                   busy_shadow = (reg_xfer_len != 0);
                   has_status  = 0; has_cnt = 0;
                   dpi_dma_configure(reg_mem_addr, reg_axi_addr, reg_xfer_len, reg_dir, reg_axi_inc);
                   `uvm_info("DMA_SCB", $sformatf("START mem=0x%08h axi=0x%08h len=%0d dir=%0b inc=%0b",
                             reg_mem_addr, reg_axi_addr, reg_xfer_len, reg_dir, reg_axi_inc), UVM_LOW)
                 end
               end
        8'h04: if (t.be[0] && (t.wdata[1] || t.wdata[2])) begin
                 has_status = 0; has_cnt = 0;
               end
        default: ;
      endcase
    end else begin
      if (t.addr == 8'h04) begin
        last_status = t.rdata;
        busy_shadow = t.rdata[0];
        if (t.rdata[1]) has_status = 1;
      end else if (t.addr == 8'h14 && has_status) begin
        last_cnt = t.rdata;
        has_cnt  = 1;
        check_rc(dpi_dma_is_complete(), "COMPLETE");
        check_rc(dpi_dma_check_status(last_status, last_cnt), "STATUS/XFER_CNT");
        has_status = 0; has_cnt = 0;
      end
    end
  endfunction

  function void write_mem(dma_mem_seq_item t);
    if (t.we) check_rc(dpi_dma_step_mem_write(t.addr, t.wdata), "MEM_WR");
    else      check_rc(dpi_dma_step_mem_read(t.addr, t.rdata),  "MEM_RD");
  endfunction

  function void write_axi(dma_axi_seq_item t);
    if (t.resp != 2'b00) dpi_dma_axi_error();
    if (t.is_write) check_rc(dpi_dma_step_axi_write(t.addr, t.wdata), "AXI_WR");
    else            check_rc(dpi_dma_step_axi_read(t.addr, t.rdata),  "AXI_RD");
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DMA_SCB_SUMMARY", $sformatf("checks=%0d errors=%0d", num_checks, num_errors), UVM_NONE)
  endfunction
endclass
