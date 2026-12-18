// -----------------------------------------------------------------------------
// soc_mem_driver - driver backdoor da Alternativa A (Spec secao 6).
//   1. Mantem rst_n_i = 0 e carrega firmware (IMEM) + bloco de parametros + A, B e
//      sentinela (DMEM) via virtual interface. Nunca escreve em registradores internos.
//   2. Libera rst_n_i = 1 e deixa a CPU RV32I executar o firmware autonomamente.
//   3. Aguarda FLAG_END == 0x600D (com watchdog) antes de devolver item_done().
// -----------------------------------------------------------------------------
class soc_mem_driver extends uvm_driver #(soc_op_item);
  `uvm_component_utils(soc_mem_driver)

  soc_mem_cfg        cfg;
  virtual soc_mem_if vif;

  function new(string name = "soc_mem_driver", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(soc_mem_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("SOC_DRV_CFG", "soc_mem_cfg nao encontrado no config_db")
    vif = cfg.vif;
    if (vif == null)
      `uvm_fatal("SOC_DRV_VIF", "virtual soc_mem_if nulo em soc_mem_driver")
  endfunction

  task run_phase(uvm_phase phase);
    soc_op_item req;
    vif.set_reset_n(1'b0);
    vif.wait_clk(4);

    forever begin
      seq_item_port.get_next_item(req);
      drive_op(req);
      seq_item_port.item_done();
    end
  endtask

  task drive_op(soc_op_item req);
    int unsigned n;
    int unsigned cyc;
    bit [31:0]   flag_end;
    bit [31:0]   sent_addr;
    bit          sent_safe;

    n = req.n;

    // Mantem sistema em reset enquanto carrega memorias via backdoor
    vif.set_reset_n(1'b0);
    vif.wait_clk(4);

    vif.load_imem_hex(cfg.fw_hex_path);
    vif.clear_dmem();

    // Carrega matrizes A e B na DMEM
    for (int unsigned i = 0; i < n * n; i++) begin
      vif.write_dmem_word(req.addr_a + 4 * i, unsigned'(req.mat_a[i]));
      vif.write_dmem_word(req.addr_b + 4 * i, unsigned'(req.mat_b[i]));
    end

    // Grava sentinela logo apos C se nao houver colisao com o inicio de A ou B
    sent_addr = req.addr_c + 4 * n * n;
    sent_safe = ((sent_addr < req.addr_a || sent_addr >= req.addr_a + 4 * n * n) &&
                 (sent_addr < req.addr_b || sent_addr >= req.addr_b + 4 * n * n));
    if (sent_safe) begin
      vif.write_dmem_word(sent_addr, SOC_SENTINEL_VAL);
    end

    // Escreve bloco de parametros lido pelo firmware generico
    vif.write_dmem_word(SOC_ADDR_PARAM_A,     req.addr_a);
    vif.write_dmem_word(SOC_ADDR_PARAM_B,     req.addr_b);
    vif.write_dmem_word(SOC_ADDR_PARAM_C,     req.addr_c);
    vif.write_dmem_word(SOC_ADDR_PARAM_IRQ,   {31'b0, req.use_irq});
    vif.write_dmem_word(SOC_ADDR_PARAM_MAGIC, SOC_PARAM_MAGIC_VAL);

    // Libera reset para a CPU executar
    vif.set_reset_n(1'b1);

    cyc      = 0;
    flag_end = 32'h0;
    while (flag_end !== 32'h0000_600D && cyc < cfg.watchdog_cycles) begin
      vif.wait_clk(1);
      cyc++;
      flag_end = vif.read_dmem_word(SOC_ADDR_FLAG_END);
    end

    // Aguarda alguns ciclos para o monitor finalizar a coleta pos-execucao
    vif.wait_clk(4);
  endtask
endclass
