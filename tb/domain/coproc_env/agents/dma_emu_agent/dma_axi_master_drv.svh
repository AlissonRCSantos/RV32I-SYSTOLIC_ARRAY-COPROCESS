// -----------------------------------------------------------------------------
// dma_axi_master_drv - mestre AXI4-Lite do DMA emulado. Para cada START aceito:
//   DIR = 0: le XFER_LEN palavras da memoria comportamental (a partir de MEM_ADDR) e as
//            escreve em AXI_ADDR (0x2000_0000 = A, 0x2000_0004 = B) via AW/W/B;
//   DIR = 1: le XFER_LEN palavras de AXI_ADDR (0x2000_0008 = C) via AR/R e grava na
//            memoria a partir de MEM_ADDR.
// So depois da ultima palavra (e de final_delay ciclos, simulando a escrita final na
// RAM) seta STATUS.DONE. Resposta != OKAY, ou a injecao de erro configurada, encerra a
// transferencia com DONE = ERR = 1. Gera atrasos de mestre (gap entre palavras, skew
// AW/W, atraso de BREADY/RREADY) e, opcionalmente, acessos AXI invalidos (SLVERR).
// SOFT_RST no DMA emulado aborta a transferencia em andamento.
// -----------------------------------------------------------------------------
class dma_axi_master_drv extends uvm_component;
  `uvm_component_utils(dma_axi_master_drv)

  virtual dma_axi_if vif;
  dma_emu_cfg        cfg;
  dma_emu_state      st;
  dma_emu_mem        mem;

  localparam bit [31:0] CP_AXI_IN_A = 32'h2000_0000, CP_AXI_IN_B = 32'h2000_0004, CP_AXI_OUT_C = 32'h2000_0008;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  task run_phase(uvm_phase phase);
    int start_idx;
    idle_all();
    forever begin
      st.start_mb.get(start_idx);
      fork
        begin : xfer
          do_transfer(start_idx);
        end
        begin : abort
          @(st.abort_ev);
          `uvm_info("DMA_EMU", "SOFT_RST recebido: transferencia AXI abortada", UVM_MEDIUM)
        end
      join_any
      disable fork;
      idle_all();
    end
  endtask

  function void idle_all();
    vif.awvalid <= 1'b0; vif.wvalid <= 1'b0; vif.bready <= 1'b0;
    vif.arvalid <= 1'b0; vif.rready <= 1'b0;
    vif.awaddr  <= 32'h0; vif.wdata <= 32'h0; vif.wstrb <= 4'h0; vif.araddr <= 32'h0;
    vif.awprot  <= 3'b000; vif.arprot <= 3'b000;
  endfunction

  task automatic do_transfer(int start_idx);
    bit [31:0] data;
    bit [1:0]  resp;
    int        phase_id;
    bit        inject_err;
    bit [15:0] len = st.xfer_len;

    phase_id   = (st.axi_addr == CP_AXI_IN_A) ? 0 : (st.axi_addr == CP_AXI_IN_B) ? 1 : (st.axi_addr == CP_AXI_OUT_C) ? 2 : -1;
    inject_err = (cfg.err_phase >= 0 && cfg.err_phase == phase_id);
    `uvm_info("DMA_EMU", $sformatf("START #%0d: DIR=%0b MEM=0x%08h AXI=0x%08h LEN=%0d%s", start_idx,
              st.dir, st.mem_addr, st.axi_addr, len, inject_err ? " (com erro injetado)" : ""), UVM_MEDIUM)

    for (int unsigned i = 0; i < len; i++) begin
      bit [31:0] maddr = st.mem_addr + 4 * i;
      bit [31:0] aaddr = st.axi_inc ? st.axi_addr + 4 * i : st.axi_addr;

      if (inject_err && i == cfg.err_after_words) begin
        if (cfg.err_one_shot) cfg.err_phase = -1;
        `uvm_info("DMA_EMU", $sformatf("erro injetado apos %0d palavras", i), UVM_MEDIUM)
        finish(1'b1);
        return;
      end

      repeat ($urandom_range(cfg.axi_gap_max, 0)) @(negedge vif.clk_i);
      if (cfg.invalid_pct > 0 && $urandom_range(99, 0) < cfg.invalid_pct) inject_invalid();

      if (!st.dir) begin
        data = mem.read_word(maddr);
        axi_write(aaddr, data, resp);
      end else begin
        axi_read(aaddr, data, resp);
        if (resp == 2'b00) mem.write_word(maddr, data);
      end
      if (resp != 2'b00) begin
        `uvm_info("DMA_EMU", $sformatf("resposta AXI %0d na palavra %0d: DONE+ERR", resp, i), UVM_MEDIUM)
        finish(1'b1);
        return;
      end
      st.xfer_cnt++;
    end
    repeat (cfg.final_delay) @(negedge vif.clk_i);
    finish(1'b0);
  endtask

  function void finish(bit with_err);
    st.err  = st.err | with_err;
    st.done = 1'b1;
    st.busy = 1'b0;
  endfunction

  // Acesso a um endereco ou direcao invalidos: o escravo deve responder SLVERR e nao
  // pode alterar os buffers. Escolhe entre escrita fora do mapa, escrita em OUT_C,
  // leitura de IN_A e leitura fora do mapa.
  task automatic inject_invalid();
    bit [31:0] d;
    bit [1:0]  r;
    case ($urandom_range(3, 0))
      0: axi_write(32'h2000_000C, 32'hDEAD_0001, r);
      1: axi_write(CP_AXI_OUT_C,     32'hDEAD_0002, r);
      2: axi_read (CP_AXI_IN_A,      d, r);
      default: axi_read(32'h2000_0100, d, r);
    endcase
  endtask

  task automatic axi_write(bit [31:0] addr, bit [31:0] data, output bit [1:0] resp);
    int unsigned aw_dly = $urandom_range(cfg.axi_skew_max, 0);
    int unsigned w_dly  = $urandom_range(cfg.axi_skew_max, 0);
    fork
      begin
        repeat (aw_dly) @(negedge vif.clk_i);
        @(negedge vif.clk_i);
        vif.awaddr <= addr; vif.awprot <= 3'b000; vif.awvalid <= 1'b1;
        do @(posedge vif.clk_i); while (!(vif.awvalid === 1'b1 && vif.awready === 1'b1));
        @(negedge vif.clk_i); vif.awvalid <= 1'b0;
      end
      begin
        repeat (w_dly) @(negedge vif.clk_i);
        @(negedge vif.clk_i);
        vif.wdata <= data; vif.wstrb <= 4'hF; vif.wvalid <= 1'b1;
        do @(posedge vif.clk_i); while (!(vif.wvalid === 1'b1 && vif.wready === 1'b1));
        @(negedge vif.clk_i); vif.wvalid <= 1'b0;
      end
    join
    repeat ($urandom_range(cfg.axi_resp_dly_max, 0)) @(negedge vif.clk_i);
    vif.bready <= 1'b1;
    do @(posedge vif.clk_i); while (vif.bvalid !== 1'b1);
    resp = vif.bresp;
    @(negedge vif.clk_i); vif.bready <= 1'b0;
  endtask

  task automatic axi_read(bit [31:0] addr, output bit [31:0] data, output bit [1:0] resp);
    repeat ($urandom_range(cfg.axi_skew_max, 0)) @(negedge vif.clk_i);
    @(negedge vif.clk_i);
    vif.araddr <= addr; vif.arprot <= 3'b000; vif.arvalid <= 1'b1;
    do @(posedge vif.clk_i); while (!(vif.arvalid === 1'b1 && vif.arready === 1'b1));
    @(negedge vif.clk_i); vif.arvalid <= 1'b0;
    repeat ($urandom_range(cfg.axi_resp_dly_max, 0)) @(negedge vif.clk_i);
    vif.rready <= 1'b1;
    do @(posedge vif.clk_i); while (vif.rvalid !== 1'b1);
    data = vif.rdata;
    resp = vif.rresp;
    @(negedge vif.clk_i); vif.rready <= 1'b0;
  endtask
endclass
