// -----------------------------------------------------------------------------
// dma_cfg_responder - escravo dma_cfg_* (papel dos registradores do dma_controller).
// Na borda de descida, decide ready (com wait states opcionais) e apresenta rdata
// do registrador enderecado; na borda de subida seguinte, aplica a escrita aceita.
// CTRL.START dispara o dma_axi_master_drv; CTRL.SOFT_RST aborta a transferencia.
// -----------------------------------------------------------------------------
class dma_cfg_responder extends uvm_component;
  `uvm_component_utils(dma_cfg_responder)

  virtual dma_emu_cfg_if vif;
  dma_emu_cfg            cfg;
  dma_emu_state          st;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned stall_left = 0;
    bit          new_access = 1;
    vif.ready <= 1'b0;
    vif.rdata <= 32'h0;
    forever begin
      @(negedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin vif.ready <= 1'b0; new_access = 1; continue; end
      if (vif.req === 1'b1) begin
        if (new_access) begin
          stall_left = 0;
          if (cfg.cfg_stall_max > 0 && $urandom_range(99, 0) < cfg.cfg_stall_pct)
            stall_left = $urandom_range(cfg.cfg_stall_max, 1);
          new_access = 0;
        end
        if (stall_left > 0) begin
          vif.ready <= 1'b0;
          stall_left--;
        end else begin
          vif.ready <= 1'b1;
          vif.rdata <= st.read_reg(vif.addr);
        end
      end else begin
        vif.ready <= 1'b0;
      end
      @(posedge vif.clk_i);
      if (vif.req === 1'b1 && vif.ready === 1'b1) begin
        if (vif.we === 1'b1) void'(st.write_reg(vif.addr, vif.wdata, vif.be));
        new_access = 1;
      end
    end
  endtask
endclass
