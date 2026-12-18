// -----------------------------------------------------------------------------
// core_dmem_slave_monitor - monitor passivo de transacoes dmem (Load/Store/Stall).
// -----------------------------------------------------------------------------
class core_dmem_slave_monitor extends uvm_monitor;
  `uvm_component_utils(core_dmem_slave_monitor)

  core_dmem_slave_cfg                         cfg;
  virtual core_dmem_slave_if                  vif;
  uvm_analysis_port #(core_dmem_slave_item)   ap;

  function new(string name = "core_dmem_slave_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_dmem_slave_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("DMEM_MON_CFG", "core_dmem_slave_cfg nao encontrado no config_db")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned         stalls = 0;
    core_dmem_slave_item it;

    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        stalls = 0;
        continue;
      end
      if (vif.req) begin
        if (vif.ready) begin
          it = core_dmem_slave_item::type_id::create("dmem_obs");
          it.we           = vif.we;
          it.be           = vif.be;
          it.addr         = vif.addr;
          it.wdata        = vif.wdata;
          it.rdata        = vif.rdata;
          it.stall_cycles = stalls;
          stalls          = 0;
          ap.write(it);
        end else begin
          stalls++;
        end
      end else begin
        stalls = 0;
      end
    end
  endtask
endclass
