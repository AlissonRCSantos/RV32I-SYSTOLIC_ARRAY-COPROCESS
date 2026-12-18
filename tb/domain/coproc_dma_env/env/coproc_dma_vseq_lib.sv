// -----------------------------------------------------------------------------
// Sequences do coproc_dma_env
//   coproc_cfg_rw_seq        : 1 acesso MMIO ao coprocessador (sequence de itens do coproc_cfg_agent)
//   coproc_dma_vsqr          : virtual sequencer (sequencer do coproc_cfg_agt + acesso ao env)
//   coproc_dma_vseq          : operacao matricial completa (RAM -> DMA -> Coproc -> DMA -> RAM)
//   coproc_dma_softrst_vseq  : idem, com SOFT_RST em uma fase escolhida
// -----------------------------------------------------------------------------
typedef class coproc_dma_env;

class coproc_cfg_rw_seq extends uvm_sequence #(coproc_cfg_seq_item);
  `uvm_object_utils(coproc_cfg_rw_seq)
  bit        we;
  bit [7:0]  addr;
  bit [31:0] wdata;
  bit [3:0]  be = 4'hF;
  bit [31:0] rdata;                 // resultado em leituras

  function new(string name = "coproc_cfg_rw_seq"); super.new(name); endfunction

  task body();
    coproc_cfg_seq_item it = coproc_cfg_seq_item::type_id::create("it");
    start_item(it);
    if (!it.randomize() with { we == local::we; addr == local::addr; wdata == local::wdata; be == local::be; })
      `uvm_fatal("RW_SEQ", "randomize falhou (constraints do coproc_cfg_seq_item)")
    finish_item(it);
    rdata = it.rdata;
  endtask
endclass

class coproc_dma_vsqr extends uvm_sequencer;
  `uvm_component_utils(coproc_dma_vsqr)
  uvm_sequencer #(coproc_cfg_seq_item) coproc_cfg_sqr;
  coproc_dma_env                       env;
  int unsigned                         n = 4;
  real                                 clk_ns = 10.0;
  real                                 op_timeout_ns = 2_000_000.0;

  function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass

class coproc_dma_vseq extends uvm_sequence #(uvm_sequence_item);
  `uvm_object_utils(coproc_dma_vseq)
  `uvm_declare_p_sequencer(coproc_dma_vsqr)

  // ---- parametros da operacao (randomizaveis)
  rand coproc_layout_e layout;
  rand coproc_arith_e  arith;
  rand bit             irq_en;
  rand bit             use_poll;       // 1: polling de STATUS.DONE; 0: espera IRQ_ROSE (exige irq_en)
  rand int unsigned    a_w, b_w, c_w;  // enderecos em palavras de 32 bits dentro da RAM (0..16383)
  bit                  check_dims = 0;
  int unsigned         n2 = 16;        // N*N : preencher com setup() ANTES de randomize()

  constraint c_wait   { (!irq_en) -> use_poll; }
  constraint c_ranges { a_w <= RAM_WORDS - n2; b_w <= RAM_WORDS - n2; c_w <= RAM_WORDS - n2; }
  constraint c_layout {
    (layout == L_DISJOINT)   -> ( ((a_w + n2 <  b_w) || (b_w + n2 <  a_w)) &&
                                  ((a_w + n2 <= c_w) || (c_w + n2 <= a_w)) &&
                                  ((b_w + n2 <= c_w) || (c_w + n2 <= b_w)) );
    (layout == L_ADJACENT)   -> ( (b_w == a_w + n2) && ((c_w + n2 <= a_w) || (c_w >= b_w + n2)) );
    (layout == L_INPLACE_A)  -> ( (c_w == a_w) && ((a_w + n2 <= b_w) || (b_w + n2 <= a_w)) );
    (layout == L_INPLACE_B)  -> ( (c_w == b_w) && ((a_w + n2 <= b_w) || (b_w + n2 <= a_w)) );
    (layout == L_BOUND_LOW)  -> ( (a_w == 0) && (n2 <= b_w) && (n2 <= c_w) &&
                                  ((b_w + n2 <= c_w) || (c_w + n2 <= b_w)) );
    (layout == L_BOUND_HIGH) -> ( (c_w == RAM_WORDS - n2) && (a_w + n2 <= c_w) && (b_w + n2 <= c_w) &&
                                  ((a_w + n2 <= b_w) || (b_w + n2 <= a_w)) );
  }

  int signed ma[], mb[];

  function new(string name = "coproc_dma_vseq"); super.new(name); endfunction

  // chamar antes de randomize()
  function void setup(int unsigned n);
    n2 = n * n;
  endfunction

  // --------------------------------------------------------------- utilidades
  task wait_cycles(int unsigned k);
    #(k * p_sequencer.clk_ns);
  endtask

  task cfg_write(bit [7:0] addr, bit [31:0] data);
    coproc_cfg_rw_seq s = coproc_cfg_rw_seq::type_id::create("wr");
    s.we = 1; s.addr = addr; s.wdata = data;
    s.start(p_sequencer.coproc_cfg_sqr, this);
  endtask

  task cfg_read(bit [7:0] addr, output bit [31:0] data);
    coproc_cfg_rw_seq s = coproc_cfg_rw_seq::type_id::create("rd");
    s.we = 0; s.addr = addr; s.wdata = 0;
    s.start(p_sequencer.coproc_cfg_sqr, this);
    data = s.rdata;
  endtask

  function int signed corner_value();
    case ($urandom_range(0, 6))
      0: return 0;
      1: return 1;
      2: return -1;
      3: return 32'sh7FFFFFFF;
      4: return 32'sh80000000;
      5: return int'($urandom_range(2, 1000));
      default: return -int'($urandom_range(2, 1000));
    endcase
  endfunction

  // --------------------------------------------------------------- geracao de A e B
  virtual function void gen_matrices(int unsigned n);
    int          sb_i;
    longint      base, hi_max, hi;
    int unsigned shift_bits;
    ma = new[n*n]; mb = new[n*n];
    if (!uvm_config_db#(int)::get(null, "*", "SHIFT_BITS", sb_i)) sb_i = 0;
    shift_bits = sb_i;
    foreach (ma[i]) begin
      case (arith)
        AR_RANDOM:  begin ma[i] = $urandom; mb[i] = $urandom; end
        AR_SMALL:   begin ma[i] = $urandom_range(0, 200) - 100; mb[i] = $urandom_range(0, 200) - 100; end
        AR_IDENT:   begin ma[i] = ((i % (n+1)) == 0) ? 1 : 0; mb[i] = $urandom_range(0, 200) - 100; end
        AR_ZERO:    begin ma[i] = 0; mb[i] = $urandom; end
        AR_MAXPOS:  begin ma[i] = 32'sh7FFFFFFF; mb[i] = 32'sh7FFFFFFF; end
        AR_MINNEG:  begin ma[i] = 32'sh80000000; mb[i] = (i % 2) ? 32'sh80000000 : 32'sh7FFFFFFF; end
        AR_SIGNMIX: begin ma[i] = corner_value(); mb[i] = corner_value(); end
        AR_GUARD:   begin
          // A = identidade; B[i] = (hi << SHIFT) + 2^(SHIFT-1): o bit de guarda de cada C vale 1
          ma[i] = ((i % (n+1)) == 0) ? 1 : 0;
          if (shift_bits == 0 || shift_bits > 29) mb[i] = $urandom;
          else begin
            base   = 64'd1 << (shift_bits - 1);
            hi_max = ((64'd1 << 30) - base) >> shift_bits;      // mantem |B| < 2^30
            hi     = $urandom_range(0, int'(hi_max));
            mb[i]  = int'((hi << shift_bits) + base) * (($urandom_range(0, 1) == 1) ? -1 : 1);
          end
        end
      endcase
    end
  endfunction

  // --------------------------------------------------------------- carga da RAM (backdoor do dma_mem_agent)
  task load_ram(int unsigned n);
    bit [31:0] a_addr = a_w * 4, b_addr = b_w * 4, c_addr = c_w * 4;
    coproc_dma_env e = p_sequencer.env;
    for (int i = 0; i < n*n; i++) e.mem_write_word(c_addr + 4*i, 32'hDEAD_BEEF);   // C "envenenada"
    for (int i = 0; i < n*n; i++) e.mem_write_word(a_addr + 4*i, ma[i]);            // A e B depois: preservam a
    for (int i = 0; i < n*n; i++) e.mem_write_word(b_addr + 4*i, mb[i]);            // sobreposicao in-place
  endtask

  task program_regs();
    cfg_write(R_ADDR_A, a_w * 4);
    cfg_write(R_ADDR_B, b_w * 4);
    cfg_write(R_ADDR_C, c_w * 4);
  endtask

  task start_op();
    cfg_write(R_CTRL, {30'b0, irq_en, 1'b1});
  endtask

  // --------------------------------------------------------------- espera de termino
  task wait_done();
    coproc_dma_probe pr = p_sequencer.env.probe;
    bit [31:0] st;
    real t0 = $realtime;
    bit timed_out = 0;
    if (!use_poll) begin
      fork
        pr.ev_irq_rose.wait_trigger();
        begin #(p_sequencer.op_timeout_ns); timed_out = 1; end
      join_any
      disable fork;
      if (timed_out) `uvm_error("VSEQ_TO", "timeout esperando IRQ_ROSE")
    end else begin
      forever begin
        cfg_read(R_STATUS, st);
        if (st[1]) break;
        if ($realtime - t0 > p_sequencer.op_timeout_ns) begin
          `uvm_error("VSEQ_TO", "timeout no polling de STATUS.DONE"); timed_out = 1; break;
        end
        wait_cycles($urandom_range(0, 8));
      end
    end
    if (!timed_out) begin
      cfg_read(R_STATUS, st);
      if (!st[1]) `uvm_error("VSEQ", $sformatf("STATUS.DONE=0 apos o termino (STATUS=0x%0h)", st))
    end
  endtask

  task finish_op();
    cfg_write(R_STATUS, 32'h2);      // W1C de DONE
    wait_cycles(6);                  // da tempo ao irq_o descer e aos monitores
  endtask

  // --------------------------------------------------------------- corpo
  virtual task body();
    int unsigned n = p_sequencer.n;
    bit [31:0] v;
    if (check_dims) begin
      cfg_read(R_DIM_M, v); if (v != n) `uvm_error("VSEQ", $sformatf("DIM_M=%0d, esperado %0d", v, n))
      cfg_read(R_DIM_N, v); if (v != n) `uvm_error("VSEQ", $sformatf("DIM_N=%0d, esperado %0d", v, n))
      cfg_read(R_DIM_K, v); if (v != n) `uvm_error("VSEQ", $sformatf("DIM_K=%0d, esperado %0d", v, n))
    end
    gen_matrices(n);
    load_ram(n);
    program_regs();
    p_sequencer.env.probe.reset_op();
    start_op();
    wait_done();
    finish_op();
  endtask
endclass

// -----------------------------------------------------------------------------
// SOFT_RST em uma fase da operacao. Depois do reset o teste faz uma operacao normal
// (a recuperacao e verificada pelo scoreboard).
// -----------------------------------------------------------------------------
class coproc_dma_softrst_vseq extends coproc_dma_vseq;
  `uvm_object_utils(coproc_dma_softrst_vseq)
  rand coproc_phase_e rst_phase;

  function new(string name = "coproc_dma_softrst_vseq"); super.new(name); endfunction

  virtual task body();
    int unsigned n = p_sequencer.n;
    coproc_dma_probe pr = p_sequencer.env.probe;
    bit [31:0] st;
    if (rst_phase == PH_IDLE) begin
      cfg_write(R_CTRL, {29'b0, 1'b1, irq_en, 1'b0});     // SOFT_RST em IDLE
      wait_cycles(12);
    end else begin
      gen_matrices(n);
      load_ram(n);
      program_regs();
      pr.reset_op();
      start_op();
      case (rst_phase)
        PH_DMA_A:    pr.wait_mem_count($urandom_range(1, n2 - 1));
        PH_DMA_B:    pr.wait_mem_count(n2 + $urandom_range(1, n2 - 1));
        PH_COMPUTE:  begin pr.wait_mem_count(2*n2); wait_cycles($urandom_range(8, 8 + 3*n - 3)); end
        PH_DMA_C:    pr.wait_mem_count(2*n2 + $urandom_range(1, n2 - 1));
        default: ;
      endcase
      cfg_write(R_CTRL, {29'b0, 1'b1, irq_en, 1'b0});     // SOFT_RST (preserva IRQ_EN)
      wait_cycles(15);                                     // janela de reset do DMA / AXI slave
    end
    cfg_read(R_STATUS, st);
    if (st[2:0] != 3'b000) `uvm_error("VSEQ", $sformatf("STATUS=0x%0h apos SOFT_RST, esperado 0", st))
  endtask
endclass
