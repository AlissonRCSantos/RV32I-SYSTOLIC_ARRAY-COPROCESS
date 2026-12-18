// -----------------------------------------------------------------------------
// dma_emu_cfg - botoes do agente reativo (mudaveis durante o teste).
// -----------------------------------------------------------------------------
class dma_emu_cfg extends uvm_object;
  `uvm_object_utils(dma_emu_cfg)

  uvm_active_passive_enum is_active = UVM_ACTIVE;

  // Responder dma_cfg_*: wait states em dma_cfg_ready
  int unsigned cfg_stall_pct   = 0;     // probabilidade (%) de um acesso ter wait states
  int unsigned cfg_stall_max   = 0;     // maximo de ciclos com ready = 0

  // Mestre AXI4-Lite
  int unsigned axi_gap_max     = 0;     // ciclos ociosos entre palavras (0..axi_gap_max)
  int unsigned axi_skew_max    = 0;     // atraso independente de AWVALID / WVALID / ARVALID
  int unsigned axi_resp_dly_max= 0;     // atraso de BREADY / RREADY
  int unsigned invalid_pct     = 0;     // probabilidade (%) de injetar um acesso AXI invalido
  int unsigned final_delay     = 2;     // ciclos entre a ultima palavra e STATUS.DONE (escrita final na RAM)

  // Injecao de erro do DMA emulado (STATUS.ERR): -1 desliga; 0 = fase A, 1 = B, 2 = C
  int          err_phase       = -1;
  int unsigned err_after_words = 0;     // palavras transferidas antes do erro
  bit          err_one_shot    = 1;     // desliga a injecao depois de usada

  function new(string name = "dma_emu_cfg");
    super.new(name);
  endfunction

  function void set_quiet();
    cfg_stall_pct = 0; cfg_stall_max = 0; axi_gap_max = 0; axi_skew_max = 0;
    axi_resp_dly_max = 0; invalid_pct = 0; final_delay = 2; err_phase = -1;
  endfunction

  function void set_stress();
    cfg_stall_pct = 40; cfg_stall_max = 4; axi_gap_max = 5; axi_skew_max = 3;
    axi_resp_dly_max = 3; invalid_pct = 15; final_delay = 4;
  endfunction

  function string convert2string();
    return $sformatf("cfg_stall=%0d%%/%0d gap<=%0d skew<=%0d resp_dly<=%0d invalid=%0d%% final=%0d err_phase=%0d@%0d",
                     cfg_stall_pct, cfg_stall_max, axi_gap_max, axi_skew_max, axi_resp_dly_max,
                     invalid_pct, final_delay, err_phase, err_after_words);
  endfunction
endclass
