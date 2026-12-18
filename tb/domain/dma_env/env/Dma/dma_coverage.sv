`uvm_analysis_imp_decl(_cov_cfg)
`uvm_analysis_imp_decl(_cov_mem)
`uvm_analysis_imp_decl(_cov_axi)

class dma_coverage extends uvm_component;
  `uvm_component_utils(dma_coverage)

  uvm_analysis_imp_cov_cfg #(dma_cfg_seq_item, dma_coverage) cfg_imp;
  uvm_analysis_imp_cov_mem #(dma_mem_seq_item, dma_coverage) mem_imp;
  uvm_analysis_imp_cov_axi #(dma_axi_seq_item, dma_coverage) axi_imp;

  bit [15:0]   len_q;
  bit          dir_q, inc_q, busy_q;
  bit          soft_rst_while_busy;
  bit          start_while_busy;
  bit [1:0]    bresp_q, rresp_q;
  int unsigned mem_stall_q;
  bit          aw_bp, w_bp, ar_bp, b_bp, r_bp;

  covergroup cg_dma_cfg;
    option.per_instance = 1;
    cp_dir:      coverpoint dir_q { bins MEM_TO_AXI = {0}; bins AXI_TO_MEM = {1}; }
    cp_axi_inc:  coverpoint inc_q { bins FIXED = {0}; bins INCR = {1}; }
    cp_xfer_len: coverpoint len_q {
      bins zero       = {0};
      bins single     = {1};
      bins small      = {[2:15]};
      bins matrix_4x4 = {16};
      bins matrix_8x8 = {64};
      bins large      = {[65:256]};
    }
    cp_soft_rst: coverpoint soft_rst_while_busy {
      bins rst_idle = {0};
      bins rst_busy = {1};
    }
    cx_mode_len: cross cp_dir, cp_axi_inc, cp_xfer_len;
  endgroup

  covergroup cg_dma_errors;
    option.per_instance = 1;
    cp_bresp: coverpoint bresp_q { bins OKAY = {2'b00}; bins SLVERR = {2'b10}; }
    cp_rresp: coverpoint rresp_q { bins OKAY = {2'b00}; bins SLVERR = {2'b10}; }
    cp_start_while_busy: coverpoint start_while_busy { bins hit = {1'b1}; }
  endgroup

  covergroup cg_dma_stress;
    option.per_instance = 1;
    cp_mem_stall: coverpoint mem_stall_q {
      bins s0   = {0};
      bins s1   = {1};
      bins s2_5 = {[2:5]};
    }
    cp_axi_bp: coverpoint {aw_bp, w_bp, ar_bp, b_bp, r_bp} {
      wildcard bins aw = {5'b1????};
      wildcard bins w  = {5'b?1???};
      wildcard bins ar = {5'b??1??};
      wildcard bins b  = {5'b???1?};
      wildcard bins r  = {5'b????1};
    }
  endgroup

  function new(string name = "dma_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_dma_cfg    = new();
    cg_dma_errors = new();
    cg_dma_stress = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg_imp = new("cfg_imp", this);
    mem_imp = new("mem_imp", this);
    axi_imp = new("axi_imp", this);
  endfunction

  function void write_cov_cfg(dma_cfg_seq_item t);
    if (!t.we && t.addr == 8'h04) busy_q = t.rdata[0];
    if (t.we && t.addr == 8'h10)  len_q  = t.wdata[15:0];
    if (t.we && t.addr == 8'h00 && t.be[0]) begin
      if (t.wdata[3]) begin
        soft_rst_while_busy = busy_q;
        cg_dma_cfg.sample();
      end else if (t.wdata[0]) begin
        if (busy_q) begin
          start_while_busy = 1;
          cg_dma_errors.sample();
          start_while_busy = 0;
        end else begin
          dir_q = t.wdata[1];
          inc_q = t.wdata[2];
          cg_dma_cfg.sample();
        end
      end
    end
  endfunction

  function void write_cov_mem(dma_mem_seq_item t);
    mem_stall_q = t.stall_cycles;
    cg_dma_stress.sample();
  endfunction

  function void write_cov_axi(dma_axi_seq_item t);
    if (t.is_write) begin
      bresp_q = t.resp;
      aw_bp = (t.aw_delay > 0); w_bp = (t.w_delay > 0); b_bp = (t.b_delay > 0);
      ar_bp = 0; r_bp = 0;
    end else begin
      rresp_q = t.resp;
      ar_bp = (t.ar_delay > 0); r_bp = (t.r_delay > 0);
      aw_bp = 0; w_bp = 0; b_bp = 0;
    end
    cg_dma_errors.sample();
    cg_dma_stress.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DMA_COV", $sformatf("cfg=%.2f%% errors=%.2f%% stress=%.2f%%",
              cg_dma_cfg.get_inst_coverage(), cg_dma_errors.get_inst_coverage(),
              cg_dma_stress.get_inst_coverage()), UVM_NONE)
  endfunction
endclass
