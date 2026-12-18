// -----------------------------------------------------------------------------
// ram_dp_driver - responder reativo de Dual-Port RAM sincrona (64 KB, READ-FIRST).
// Modela um unico array comportamental acessado simultaneamente pelas Portas A e B,
// espelhando exatamente o comportamento da dual_port_ram.v:
//   * com en=1 na borda, rdata recebe o valor ANTIGO (READ-FIRST)
//   * escritas byte-a-byte: Porta A primeiro, Porta B depois (se houver colisao, B vence)
//   * com en=0, rdata mantem o ultimo valor
// Em UVM_PASSIVE (soc_top_env), este driver nao e instanciado.
// -----------------------------------------------------------------------------
class ram_dp_driver extends uvm_driver #(ram_dp_seq_item);
  `uvm_component_utils(ram_dp_driver)

  ram_dp_agent_cfg      cfg;
  virtual ram_porta_if  vif_a;
  virtual ram_portb_if  vif_b;

  logic [31:0]          mem [0:16383];
  int unsigned          rd_count;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif_a = cfg.vif_a;
    vif_b = cfg.vif_b;
  endfunction

  function void clear_mem();
    foreach (mem[i]) mem[i] = 32'h0;
    rd_count = 0;
  endfunction

  function void write_word(bit [31:0] byte_addr, bit [31:0] data);
    mem[byte_addr[15:2]] = data;
  endfunction

  function bit [31:0] read_word(bit [31:0] byte_addr);
    return mem[byte_addr[15:2]];
  endfunction

  task run_phase(uvm_phase phase);
    logic        a_en, b_en;
    logic [3:0]  a_we, b_we;
    logic [13:0] a_addr, b_addr;
    logic [31:0] a_wdata, b_wdata;
    logic [31:0] a_old, b_old;

    clear_mem();
    vif_a.rdata <= 32'h0;
    vif_b.rdata <= 32'h0;

    forever begin
      @(posedge vif_a.clk_i);
      if (!vif_a.rst_n_i) begin
        vif_a.rdata <= 32'h0;
        vif_b.rdata <= 32'h0;
        continue;
      end

      // Amostra sinais atuais da borda (antes de qualquer atualizacao)
      a_en    = vif_a.en;    a_we    = vif_a.we;    a_addr  = vif_a.addr;    a_wdata = vif_a.wdata;
      b_en    = vif_b.en;    b_we    = vif_b.we;    b_addr  = vif_b.addr;    b_wdata = vif_b.wdata;

      // 1. Leituras READ-FIRST (valor antigo)
      if (a_en === 1'b1) begin
        a_old = mem[a_addr];
        if (cfg.inject_err && a_we == 4'h0) begin
          rd_count++;
          if (rd_count == 2) a_old = a_old ^ 32'h0000_0001; // falha injetada (+MFE_INJECT_ERR)
        end
        vif_a.rdata <= a_old;
      end
      if (b_en === 1'b1) begin
        b_old = mem[b_addr];
        vif_b.rdata <= b_old;
      end

      // 2. Escritas byte-a-byte (A primeiro, B depois)
      if (a_en === 1'b1) begin
        for (int lane = 0; lane < 4; lane++)
          if (a_we[lane] === 1'b1)
            mem[a_addr][lane*8 +: 8] = a_wdata[lane*8 +: 8];
      end
      if (b_en === 1'b1) begin
        for (int lane = 0; lane < 4; lane++)
          if (b_we[lane] === 1'b1)
            mem[b_addr][lane*8 +: 8] = b_wdata[lane*8 +: 8];
      end
    end
  endtask
endclass
