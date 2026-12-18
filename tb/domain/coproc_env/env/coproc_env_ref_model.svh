// -----------------------------------------------------------------------------
// coproc_env_ref_model - fachada do Golden Model (spec secao 5).
//   Padrao : DPI-C -> coproc_dpi_wrapper.c -> coproc_ref_model.py (Python embutido)
//   +define+COPROC_NO_DPI : modelo nativo em SystemVerilog equivalente ao Python,
//                           para simuladores ou maquinas sem python3-dev.
// -----------------------------------------------------------------------------
`ifndef COPROC_NO_DPI
import "DPI-C" function void dpi_coproc_init(int array_size, int round_mode, int shift_bits);
import "DPI-C" function void dpi_coproc_reset_op();
import "DPI-C" function void dpi_coproc_push_a(int idx, int val);
import "DPI-C" function void dpi_coproc_push_b(int idx, int val);
import "DPI-C" function int  dpi_coproc_compute();
import "DPI-C" function int  dpi_coproc_check_c(int idx, int obs_val);
import "DPI-C" function int  dpi_coproc_expected(int idx);
`endif

class coproc_env_ref_model;
  int n, round_mode, shift_bits;
`ifdef COPROC_NO_DPI
  int a[], b[], c[];
  bit computed;
`endif

  function void init(int array_size, int rm, int sb);
    n = array_size; round_mode = rm; shift_bits = sb;
`ifdef COPROC_NO_DPI
    reset_op();
`else
    dpi_coproc_init(array_size, rm, sb);
`endif
  endfunction

  function void reset_op();
`ifdef COPROC_NO_DPI
    a = new[n*n]; b = new[n*n]; c = new[n*n]; computed = 0;
`else
    dpi_coproc_reset_op();
`endif
  endfunction

  function void push_a(int idx, int val);
`ifdef COPROC_NO_DPI
    a[idx] = val;
`else
    dpi_coproc_push_a(idx, val);
`endif
  endfunction

  function void push_b(int idx, int val);
`ifdef COPROC_NO_DPI
    b[idx] = val;
`else
    dpi_coproc_push_b(idx, val);
`endif
  endfunction

  // 0 = OK; 1 = faltaram palavras de A ou B (o DPI acompanha quais chegaram)
  function int compute();
`ifdef COPROC_NO_DPI
    for (int i = 0; i < n; i++)
      for (int j = 0; j < n; j++)
        c[i*n + j] = reduce(acc_of(i, j));
    computed = 1;
    return 0;
`else
    return dpi_coproc_compute();
`endif
  endfunction

  // 0 = igual; 1 = divergente; 2 = nao computado / indice invalido
  function int check_c(int idx, int obs);
`ifdef COPROC_NO_DPI
    if (!computed || idx < 0 || idx >= n*n) return 2;
    return (obs == c[idx]) ? 0 : 1;
`else
    return dpi_coproc_check_c(idx, obs);
`endif
  endfunction

  function int expected(int idx);
`ifdef COPROC_NO_DPI
    return c[idx];
`else
    return dpi_coproc_expected(idx);
`endif
  endfunction

`ifdef COPROC_NO_DPI
  function logic signed [127:0] acc_of(int i, int j);
    logic signed [127:0] acc = 0;
    for (int k = 0; k < n; k++) acc += 128'(signed'(a[i*n + k])) * 128'(signed'(b[k*n + j]));
    return acc;
  endfunction

  function int reduce(logic signed [127:0] acc);
    logic signed [127:0] sh = acc >>> shift_bits;
    int unsigned res = sh[31:0];
    if (round_mode != 0 && shift_bits > 0) res = res + acc[shift_bits - 1];
    return int'(res);
  endfunction
`endif
endclass
