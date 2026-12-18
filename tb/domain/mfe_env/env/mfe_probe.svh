// -----------------------------------------------------------------------------
// mfe_probe - observador leve (TLM) usado pelas virtual sequences para sincronizar
// acessos do Core com transferencias do DMA sem tocar sinais internos do RTL.
//   * ev_axi_rd : disparado no handshake R do canal AXI (2 ciclos antes do DMA
//                 escrever a palavra recebida na Porta B da RAM -> janela exata
//                 para colisoes Write-Write e Core-RD + DMA-WR)
//   * ev_axi_wr : disparado no handshake B do canal AXI (3 ciclos antes do DMA
//                 ler a proxima palavra da Porta B da RAM -> janela exata para
//                 Core-WR + DMA-RD e Read-Read)
//   * ev_ram_b  : disparado em cada acesso do DMA na Porta B
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_paxi)
`uvm_analysis_imp_decl(_pramb)

class mfe_probe extends uvm_component;
  `uvm_component_utils(mfe_probe)

  uvm_analysis_imp_paxi  #(dma_axi_seq_item, mfe_probe) axi_imp;
  uvm_analysis_imp_pramb #(ram_dp_seq_item,  mfe_probe) ramb_imp;

  uvm_event        ev_axi_rd, ev_axi_wr, ev_ram_b;
  int unsigned     axi_rd_cnt, axi_wr_cnt, ram_b_cnt;
  bit [15:0]       last_ram_b_addr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ev_axi_rd = new("ev_axi_rd");
    ev_axi_wr = new("ev_axi_wr");
    ev_ram_b  = new("ev_ram_b");
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    axi_imp  = new("axi_imp",  this);
    ramb_imp = new("ramb_imp", this);
  endfunction

  function void write_paxi(dma_axi_seq_item t);
    if (!t.is_write) begin
      axi_rd_cnt++;
      ev_axi_rd.trigger();
    end else begin
      axi_wr_cnt++;
      ev_axi_wr.trigger();
    end
  endfunction

  function void write_pramb(ram_dp_seq_item t);
    ram_b_cnt++;
    last_ram_b_addr = t.addr;
    ev_ram_b.trigger();
  endfunction

  function void reset_counters();
    axi_rd_cnt = 0; axi_wr_cnt = 0; ram_b_cnt = 0;
    ev_axi_rd.reset(); ev_axi_wr.reset(); ev_ram_b.reset();
  endfunction
endclass
