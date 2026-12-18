// -----------------------------------------------------------------------------
// core_dmem_slave_driver - modelo comportamental reativo da RAM de dados (64 KB)
// com suporte a byte-enable (SB/SH/SW) e injecao configuravel de stalls (dmem_ready).
// -----------------------------------------------------------------------------
class core_dmem_slave_driver extends uvm_driver #(core_dmem_slave_item);
  `uvm_component_utils(core_dmem_slave_driver)

  core_dmem_slave_cfg        cfg;
  virtual core_dmem_slave_if vif;
  bit [31:0]                 ram [0:16383];

  function new(string name = "core_dmem_slave_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_dmem_slave_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("DMEM_DRV_CFG", "core_dmem_slave_cfg nao encontrado no config_db")
    vif = cfg.vif;
    foreach (ram[i]) ram[i] = 32'h0;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned stall_rem = 0;
    bit          active_stall = 1'b0;
    bit [13:0]   w_idx;
    bit [31:0]   cur_w;

    vif.ready = 1'b1;
    vif.rdata = 32'h0;

    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        foreach (ram[i]) ram[i] = 32'h0;
        stall_rem    = 0;
        active_stall = 1'b0;
        vif.ready    = 1'b1;
        vif.rdata    = 32'h0;
        continue;
      end

      // Conclui escrita se houve req && we && ready na borda atual
      if (vif.req && vif.we && vif.ready) begin
        if (vif.addr[31:16] == 16'h0000) begin
          w_idx = vif.addr[15:2];
          cur_w = ram[w_idx];
          for (int b = 0; b < 4; b++) begin
            if (vif.be[b]) cur_w[b*8 +: 8] = vif.wdata[b*8 +: 8];
          end
          ram[w_idx] = cur_w;
        end
        active_stall = 1'b0;
      end else if (vif.req && !vif.we && vif.ready) begin
        active_stall = 1'b0;
      end

      // Atualiza sinais combinacionais pos-borda (ready + rdata para o proximo posedge)
      #1ps;
      if (vif.req) begin
        if (stall_rem > 0) begin
          stall_rem--;
          vif.ready = (stall_rem == 0);
        end else if (!active_stall && cfg.stall_pct > 0 && ($urandom_range(0, 99) < cfg.stall_pct)) begin
          stall_rem    = $urandom_range(1, cfg.max_stall_cyc);
          active_stall = 1'b1;
          vif.ready    = 1'b0;
        end else begin
          vif.ready = 1'b1;
        end
        vif.rdata = (vif.addr[31:16] == 16'h0000) ? ram[vif.addr[15:2]] : 32'h0;
      end else begin
        active_stall = 1'b0;
        stall_rem    = 0;
        vif.ready    = 1'b1;
        vif.rdata    = 32'h0;
      end
    end
  endtask
endclass
