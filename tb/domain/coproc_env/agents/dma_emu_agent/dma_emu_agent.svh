// -----------------------------------------------------------------------------
// dma_emu_agent - agente reativo que emula o dma_controller (spec secao 3.1).
//   UVM_ACTIVE : dma_cfg_responder (escravo dma_cfg_*) + dma_axi_master_drv (mestre
//                AXI4-Lite) + memoria comportamental + monitores
//   UVM_PASSIVE: so os monitores (reuso nos ambientes integrados)
//   config_db : "cfg_vif" (virtual dma_emu_cfg_if), "axi_vif" (virtual dma_axi_if),
//               "cfg" (dma_emu_cfg, opcional)
// -----------------------------------------------------------------------------
class dma_emu_agent extends uvm_agent;
  `uvm_component_utils(dma_emu_agent)

  dma_emu_cfg        cfg;
  dma_emu_state      st;
  dma_emu_mem        mem;
  dma_cfg_responder  responder;
  dma_axi_master_drv axi_drv;
  dma_cfg_mon        cfg_mon;
  dma_axi_mon        axi_mon;

  uvm_analysis_port #(dma_cfg_seq_item) ap_dma_cfg;
  uvm_analysis_port #(dma_axi_seq_item) ap_axi;

  virtual dma_emu_cfg_if cfg_vif;
  virtual dma_axi_if     axi_vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(dma_emu_cfg)::get(this, "", "cfg", cfg))
      cfg = dma_emu_cfg::type_id::create("cfg");
    if (!uvm_config_db#(virtual dma_emu_cfg_if)::get(this, "", "cfg_vif", cfg_vif))
      `uvm_fatal("NOVIF", "dma_emu_cfg_if nao encontrado (chave \"cfg_vif\")")
    if (!uvm_config_db#(virtual dma_axi_if)::get(this, "", "axi_vif", axi_vif))
      `uvm_fatal("NOVIF", "dma_axi_if nao encontrado (chave \"axi_vif\")")
    st  = dma_emu_state::type_id::create("st");
    mem = dma_emu_mem::type_id::create("mem");
    ap_dma_cfg = new("ap_dma_cfg", this);
    ap_axi     = new("ap_axi", this);
    cfg_mon = dma_cfg_mon::type_id::create("cfg_mon", this);
    axi_mon = dma_axi_mon::type_id::create("axi_mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      responder = dma_cfg_responder ::type_id::create("responder", this);
      axi_drv   = dma_axi_master_drv::type_id::create("axi_drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    cfg_mon.vif = cfg_vif;
    axi_mon.vif = axi_vif;
    cfg_mon.ap.connect(ap_dma_cfg);
    axi_mon.ap.connect(ap_axi);
    if (get_is_active() == UVM_ACTIVE) begin
      responder.vif = cfg_vif; responder.cfg = cfg; responder.st = st;
      axi_drv.vif = axi_vif;   axi_drv.cfg = cfg;   axi_drv.st = st; axi_drv.mem = mem;
    end
  endfunction

  // API da memoria comportamental (mesma assinatura do dma_mem_agent do CONTRACT.md)
  function void write_word(bit [31:0] addr, bit [31:0] data); mem.write_word(addr, data); endfunction
  function bit [31:0] read_word(bit [31:0] addr); return mem.read_word(addr); endfunction
endclass
