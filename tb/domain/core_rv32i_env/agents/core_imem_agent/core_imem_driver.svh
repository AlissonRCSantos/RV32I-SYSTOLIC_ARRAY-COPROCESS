// -----------------------------------------------------------------------------
// core_imem_driver - escravo reativo ao PC (imem_addr_o) com cache de desvios
// e sub-rotina automatica de ISR em isr_base (Spec secao 3.2).
// -----------------------------------------------------------------------------
class core_imem_driver extends uvm_driver #(core_imem_seq_item);
  `uvm_component_utils(core_imem_driver)

  core_imem_cfg        cfg;
  virtual core_imem_if vif;

  logic [31:0]         imem_cache [logic [31:0]];

  function new(string name = "core_imem_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(core_imem_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("IMEM_DRV_CFG", "core_imem_cfg nao encontrado no config_db")
    vif = cfg.vif;
    if (vif == null)
      `uvm_fatal("IMEM_DRV_VIF", "virtual core_imem_if nulo")
  endfunction

  function void install_isr();
    logic [31:0] base = cfg.isr_base;
    // ISR em mtvec: le mcause e mepc para x28/x29, retorna com MRET
    imem_cache[base + 32'd0]  = 32'h3420_2E73; // CSRRS x28, mcause(0x342), x0
    imem_cache[base + 32'd4]  = 32'h3410_2EF3; // CSRRS x29, mepc(0x341),   x0
    imem_cache[base + 32'd8]  = 32'h3020_0073; // MRET
    imem_cache[base + 32'd12] = 32'h0000_0013; // NOP de guarda apos MRET
  endfunction

  task run_phase(uvm_phase phase);
    core_imem_seq_item req;
    logic [31:0]       pc_cur;

    vif.imem_rdata = 32'h0000_0013;
    install_isr();

    forever begin
      @(negedge vif.clk_i);
      if (vif.rst_n_i !== 1'b1) begin
        vif.imem_rdata = 32'h0000_0013;
        imem_cache.delete();
        install_isr();
        continue;
      end

      // Aguarda 1ps apos negedge para sequences em fila colocarem o proximo item
      #1ps;
      pc_cur = {vif.imem_addr[31:2], 2'b00};

      if (imem_cache.exists(pc_cur)) begin
        vif.imem_rdata = imem_cache[pc_cur];
      end else begin
        seq_item_port.try_next_item(req);
        if (req != null) begin
          imem_cache[pc_cur] = req.instr_word;
          vif.imem_rdata     = req.instr_word;
          seq_item_port.item_done();
        end else begin
          // Drenagem de pipeline ou busca especulativa pos-sequencia: entrega NOP
          vif.imem_rdata = 32'h0000_0013;
        end
      end
    end
  endtask
endclass
