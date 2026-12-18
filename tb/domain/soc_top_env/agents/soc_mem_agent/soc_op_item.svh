// -----------------------------------------------------------------------------
// soc_op_item - transacao de operacao matricial completa C = A x B no soc_top.
//   Estimulo (rand): dimensao n, padrao de dados, layout em memoria, uso de IRQ,
//                    enderecos base e matrizes A e B (INT32).
//   Resposta (obs.): matriz C, sentinela, flags do firmware, latencia e timeout,
//                    preenchidos exclusivamente pelo monitor passivo a partir do DUT.
// -----------------------------------------------------------------------------
typedef enum int {
  SOC_PAT_IDENTITY        = 0,
  SOC_PAT_ZEROS           = 1,
  SOC_PAT_ALL_MINUS1      = 2,
  SOC_PAT_SIGNED_EXTREMES = 3,
  SOC_PAT_RANDOM_SMALL    = 4,
  SOC_PAT_RANDOM_FULL     = 5
} soc_data_pattern_e;

typedef enum int {
  SOC_LAYOUT_DISJOINT   = 0,
  SOC_LAYOUT_INPLACE_CA = 1,
  SOC_LAYOUT_INPLACE_CB = 2,
  SOC_LAYOUT_RAM_LOW    = 3,
  SOC_LAYOUT_RAM_HIGH   = 4
} soc_layout_e;

class soc_op_item extends uvm_sequence_item;
  `uvm_object_utils(soc_op_item)

  // Configuracao da operacao
  rand int unsigned       n;
  rand soc_data_pattern_e pattern;
  rand soc_layout_e       layout;
  rand bit                use_irq;
  rand bit [31:0]         addr_a;
  rand bit [31:0]         addr_b;
  rand bit [31:0]         addr_c;
  rand int signed         mat_a[64];
  rand int signed         mat_b[64];

  // Campos preenchidos pelo MONITOR (observados no DUT) / REF_MODEL
  bit [31:0]              mat_c[64];
  bit [31:0]              sentinel_obs;
  bit                     check_sentinel;
  bit [31:0]              flag_mode_done;
  bit [31:0]              status_after_done;
  bit [31:0]              flag_end;
  bit [31:0]              obs_dim;
  int unsigned            latency_cycles;
  int unsigned            total_cycles;
  int unsigned            irq_edges;
  bit                     addr_err_seen;
  bit                     timed_out;
  int unsigned            round_mode;
  int unsigned            shift_bits;
  longint unsigned        op_id;

  constraint c_order {
    solve n       before addr_a, addr_b, addr_c, mat_a, mat_b;
    solve layout  before addr_a, addr_b, addr_c;
    solve pattern before mat_a, mat_b;
  }

  constraint c_n_valid {
    n inside {2, 4, 8};
  }

  constraint c_addr_align {
    addr_a[1:0] == 2'b00;
    addr_b[1:0] == 2'b00;
    addr_c[1:0] == 2'b00;
    addr_a >= SOC_RAM_SAFE_MIN;
    addr_b >= SOC_RAM_SAFE_MIN;
    addr_c >= SOC_RAM_SAFE_MIN;
    // Garante espaco para n*n palavras + sentinela dentro dos 64 KB
    addr_a <= (SOC_RAM_SAFE_MAX - 4 * n * n);
    addr_b <= (SOC_RAM_SAFE_MAX - 4 * n * n);
    addr_c <= (SOC_RAM_SAFE_MAX - 4 * (n * n + 1));
  }

  constraint c_layout_rules {
    if (layout == SOC_LAYOUT_DISJOINT || layout == SOC_LAYOUT_RAM_LOW || layout == SOC_LAYOUT_RAM_HIGH) {
      // A, B e C em regioes disjuntas (margem para sentinela)
      (addr_a + 4 * n * n <= addr_b) || (addr_b + 4 * n * n <= addr_a);
      (addr_a + 4 * n * n <= addr_c) || (addr_c + 4 * (n * n + 1) <= addr_a);
      (addr_b + 4 * n * n <= addr_c) || (addr_c + 4 * (n * n + 1) <= addr_b);
    } else if (layout == SOC_LAYOUT_INPLACE_CA) {
      addr_c == addr_a;
      (addr_a + 4 * (n * n + 1) <= addr_b) || (addr_b + 4 * n * n <= addr_a);
    } else if (layout == SOC_LAYOUT_INPLACE_CB) {
      addr_c == addr_b;
      (addr_b + 4 * (n * n + 1) <= addr_a) || (addr_a + 4 * n * n <= addr_b);
    }
    if (layout == SOC_LAYOUT_RAM_LOW) {
      addr_a inside {[32'h0000_0200 : 32'h0000_1800]};
      addr_b inside {[32'h0000_0200 : 32'h0000_1800]};
      addr_c inside {[32'h0000_0200 : 32'h0000_1800]};
    }
    if (layout == SOC_LAYOUT_RAM_HIGH) {
      addr_a inside {[32'h0000_C000 : 32'h0000_F800]};
      addr_b inside {[32'h0000_C000 : 32'h0000_F800]};
      addr_c inside {[32'h0000_C000 : 32'h0000_F800]};
    }
  }

  constraint c_data_values {
    foreach (mat_a[idx]) {
      if (idx >= n * n) {
        mat_a[idx] == 0;
        mat_b[idx] == 0;
      } else if (pattern == SOC_PAT_ZEROS) {
        mat_a[idx] == 0;
        mat_b[idx] == 0;
      } else if (pattern == SOC_PAT_ALL_MINUS1) {
        mat_a[idx] == -1;
        mat_b[idx] == -1;
      } else if (pattern == SOC_PAT_RANDOM_SMALL) {
        mat_a[idx] inside {[-256 : 256]};
        mat_b[idx] inside {[-256 : 256]};
      } else if (pattern == SOC_PAT_SIGNED_EXTREMES) {
        mat_a[idx] inside {32'sh8000_0000, 32'sh7FFF_FFFF, -1, 0, 1, -1024, 1024};
        mat_b[idx] inside {-1, 0, 1, 2, -2, 32'sh7FFF_FFFF};
      }
    }
  }

  function new(string name = "soc_op_item");
    super.new(name);
  endfunction

  function void post_randomize();
    if (pattern == SOC_PAT_IDENTITY) begin
      for (int i = 0; i < n; i++) begin
        for (int j = 0; j < n; j++) begin
          mat_a[i * n + j] = (i == j) ? 1 : 0;
        end
      end
    end
  endfunction

  function string convert2string();
    return $sformatf(
      "op#%0d N=%0d pat=%s layout=%s irq=%0b addr_A=0x%04h addr_B=0x%04h addr_C=0x%04h lat=%0d cyc=%0d end=0x%04h",
      op_id, n, pattern.name(), layout.name(), use_irq,
      addr_a, addr_b, addr_c, latency_cycles, total_cycles, flag_end
    );
  endfunction

  function void do_copy(uvm_object rhs);
    soc_op_item r;
    if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo incompativel em soc_op_item")
    super.do_copy(rhs);
    n                 = r.n;
    pattern           = r.pattern;
    layout            = r.layout;
    use_irq           = r.use_irq;
    addr_a            = r.addr_a;
    addr_b            = r.addr_b;
    addr_c            = r.addr_c;
    mat_a             = r.mat_a;
    mat_b             = r.mat_b;
    mat_c             = r.mat_c;
    sentinel_obs      = r.sentinel_obs;
    check_sentinel    = r.check_sentinel;
    flag_mode_done    = r.flag_mode_done;
    status_after_done = r.status_after_done;
    flag_end          = r.flag_end;
    obs_dim           = r.obs_dim;
    latency_cycles    = r.latency_cycles;
    total_cycles      = r.total_cycles;
    irq_edges         = r.irq_edges;
    addr_err_seen     = r.addr_err_seen;
    timed_out         = r.timed_out;
    round_mode        = r.round_mode;
    shift_bits        = r.shift_bits;
    op_id             = r.op_id;
  endfunction

  function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    soc_op_item r;
    if (!$cast(r, rhs)) return 0;
    if (n != r.n) return 0;
    for (int i = 0; i < n * n; i++) begin
      if (mat_c[i] !== r.mat_c[i]) return 0;
    end
    return 1;
  endfunction
endclass
