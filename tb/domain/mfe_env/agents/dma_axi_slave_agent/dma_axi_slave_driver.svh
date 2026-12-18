// -----------------------------------------------------------------------------
// dma_axi_slave_driver - escravo AMBA AXI4-Lite reativo para o canal m_axi_* do DMA.
//   * Aceita AW e W de forma independente (com backpressure configuravel por canal)
//   * Responde B (bvalid/bresp) apos receber ambos AW e W
//   * Aceita AR e responde R (rvalid/rdata/rresp) com atraso configuravel
//   * Mantem memoria interna de 1024 palavras (addr[11:2]) + FIFO opcional de leitura
//     para cenarios com AXI_INC=0 (stream de endereco fixo)
// -----------------------------------------------------------------------------
class dma_axi_slave_driver extends uvm_driver #(dma_axi_seq_item);
  `uvm_component_utils(dma_axi_slave_driver)

  dma_axi_slave_cfg   cfg;
  virtual dma_axi_if  vif;

  logic [31:0]        mem [0:1023];
  logic [31:0]        rd_fifo [$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  function void clear_mem();
    foreach (mem[i]) mem[i] = 32'h0;
    rd_fifo.delete();
  endfunction

  function void write_word(bit [31:0] addr, bit [31:0] data);
    mem[addr[11:2]] = data;
  endfunction

  function bit [31:0] read_word(bit [31:0] addr);
    return mem[addr[11:2]];
  endfunction

  function void push_rd_fifo(bit [31:0] data);
    rd_fifo.push_back(data);
  endfunction

  function void set_backpressure(int unsigned max_ws);
    cfg.max_aw_ws = max_ws;
    cfg.max_w_ws  = max_ws;
    cfg.max_b_ws  = max_ws;
    cfg.max_ar_ws = max_ws;
    cfg.max_r_ws  = max_ws;
  endfunction

  function void set_resp(logic [1:0] bresp, logic [1:0] rresp);
    cfg.force_bresp = bresp;
    cfg.force_rresp = rresp;
  endfunction

  task run_phase(uvm_phase phase);
    bit          aw_got = 0, w_got = 0, b_pend = 0;
    bit          ar_got = 0, r_pend = 0;
    logic [31:0] aw_addr_r = 0, w_data_r = 0, ar_addr_r = 0;
    logic [3:0]  w_strb_r  = 0;
    int unsigned aw_ws = 0, w_ws = 0, b_ws = 0, ar_ws = 0, r_ws = 0;
    logic [31:0] rval;

    clear_mem();
    vif.awready <= 1'b0; vif.wready <= 1'b0;
    vif.bvalid  <= 1'b0; vif.bresp  <= 2'b00;
    vif.arready <= 1'b0;
    vif.rvalid  <= 1'b0; vif.rresp  <= 2'b00; vif.rdata <= 32'h0;

    forever begin
      @(posedge vif.clk_i);
      if (!vif.rst_n_i) begin
        aw_got = 0; w_got = 0; b_pend = 0; ar_got = 0; r_pend = 0;
        aw_ws  = 0; w_ws  = 0; b_ws   = 0; ar_ws  = 0; r_ws   = 0;
        vif.awready <= 1'b1; vif.wready <= 1'b1; vif.arready <= 1'b1;
        vif.bvalid  <= 1'b0; vif.bresp  <= 2'b00;
        vif.rvalid  <= 1'b0; vif.rresp  <= 2'b00; vif.rdata <= 32'h0;
        continue;
      end

      // -------------------- Canal de Escrita (AW + W -> B) --------------------
      if (b_pend) begin
        if (vif.bvalid === 1'b1 && vif.bready === 1'b1) begin
          b_pend = 0; aw_got = 0; w_got = 0;
          vif.bvalid <= 1'b0;
          aw_ws = (cfg.max_aw_ws > 0) ? $urandom_range(0, cfg.max_aw_ws) : 0;
          w_ws  = (cfg.max_w_ws  > 0) ? $urandom_range(0, cfg.max_w_ws)  : 0;
          b_ws  = (cfg.max_b_ws  > 0) ? $urandom_range(0, cfg.max_b_ws)  : 0;
          vif.awready <= (aw_ws == 0);
          vif.wready  <= (w_ws  == 0);
        end
      end else begin
        // AW
        if (!aw_got) begin
          if (vif.awvalid === 1'b1 && vif.awready === 1'b1) begin
            aw_got    = 1;
            aw_addr_r = vif.awaddr;
            vif.awready <= 1'b0;
          end else if (vif.awready !== 1'b1) begin
            if (cfg.max_aw_ws == 0 || aw_ws == 0) begin
              aw_ws = 0; vif.awready <= 1'b1;
            end else if (vif.awvalid === 1'b1) begin
              aw_ws--;
              if (aw_ws == 0) vif.awready <= 1'b1;
            end
          end
        end

        // W
        if (!w_got) begin
          if (vif.wvalid === 1'b1 && vif.wready === 1'b1) begin
            w_got    = 1;
            w_data_r = vif.wdata;
            w_strb_r = vif.wstrb;
            vif.wready <= 1'b0;
          end else if (vif.wready !== 1'b1) begin
            if (cfg.max_w_ws == 0 || w_ws == 0) begin
              w_ws = 0; vif.wready <= 1'b1;
            end else if (vif.wvalid === 1'b1) begin
              w_ws--;
              if (w_ws == 0) vif.wready <= 1'b1;
            end
          end
        end

        // Quando AW e W foram recebidos, grava e emite B
        if (aw_got && w_got) begin
          if (cfg.max_b_ws == 0 || b_ws == 0) begin
            if (cfg.force_bresp == 2'b00) begin
              for (int lane = 0; lane < 4; lane++)
                if (w_strb_r[lane] === 1'b1)
                  mem[aw_addr_r[11:2]][lane*8 +: 8] = w_data_r[lane*8 +: 8];
            end
            b_pend     = 1;
            vif.bvalid <= 1'b1;
            vif.bresp  <= cfg.force_bresp;
          end else begin
            b_ws--;
          end
        end
      end

      // -------------------- Canal de Leitura (AR -> R) ------------------------
      if (r_pend) begin
        if (vif.rvalid === 1'b1 && vif.rready === 1'b1) begin
          r_pend = 0; ar_got = 0;
          vif.rvalid <= 1'b0;
          ar_ws = (cfg.max_ar_ws > 0) ? $urandom_range(0, cfg.max_ar_ws) : 0;
          r_ws  = (cfg.max_r_ws  > 0) ? $urandom_range(0, cfg.max_r_ws)  : 0;
          vif.arready <= (ar_ws == 0);
        end
      end else begin
        if (!ar_got) begin
          if (vif.arvalid === 1'b1 && vif.arready === 1'b1) begin
            ar_got    = 1;
            ar_addr_r = vif.araddr;
            vif.arready <= 1'b0;
          end else if (vif.arready !== 1'b1) begin
            if (cfg.max_ar_ws == 0 || ar_ws == 0) begin
              ar_ws = 0; vif.arready <= 1'b1;
            end else if (vif.arvalid === 1'b1) begin
              ar_ws--;
              if (ar_ws == 0) vif.arready <= 1'b1;
            end
          end
        end

        if (ar_got) begin
          if (cfg.max_r_ws == 0 || r_ws == 0) begin
            rval = (rd_fifo.size() > 0) ? rd_fifo.pop_front() : mem[ar_addr_r[11:2]];
            r_pend     = 1;
            vif.rvalid <= 1'b1;
            vif.rresp  <= cfg.force_rresp;
            vif.rdata  <= rval;
          end else begin
            r_ws--;
          end
        end
      end
    end
  endtask
endclass
