// -----------------------------------------------------------------------------
// core_imem_monitor - monitor passivo de entregas de instrucao em IF.
// -----------------------------------------------------------------------------
class core_imem_monitor extends uvm_monitor;
  `uvm_component_utils(core_imem_monitor)

  core_imem_cfg                         cfg;
  virtual core_imem_if                  vif;
  uvm_analysis_port #(core_imem_seq_item) ap;

  function new(string name = "core_imem_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_imem_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("IMEM_MON_CFG", "core_imem_cfg nao encontrado no config_db")
    vif = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    core_imem_seq_item item;
    forever begin
      @(posedge vif.clk_i);
      if (vif.rst_n_i === 1'b1 && vif.imem_en === 1'b1) begin
        item = core_imem_seq_item::type_id::create("imem_obs");
        item.pc_obs       = vif.imem_addr;
        item.instr_word   = vif.imem_rdata;
        item.is_isr_instr = (vif.imem_addr >= cfg.isr_base && vif.imem_addr < cfg.isr_base + 32'd64);
        ap.write(item);
      end
    end
  endtask
endclass
