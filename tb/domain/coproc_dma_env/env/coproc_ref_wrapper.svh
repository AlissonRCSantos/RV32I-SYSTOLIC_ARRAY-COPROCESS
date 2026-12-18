// -----------------------------------------------------------------------------
// coproc_ref_wrapper - fachada do Golden Model.
//   Padrao : DPI-C -> coproc_dpi_wrapper.c -> coproc_ref_model.py (Python embutido)
//   +define+COPROC_NO_DPI : modelo nativo em SystemVerilog (mesma aritmetica), util quando a
//   biblioteca DPI/Python ainda nao esta disponivel. Ambos seguem pe_mac.v.
// -----------------------------------------------------------------------------
`ifndef COPROC_NO_DPI
import "DPI-C" function void   dpi_coproc_init(int array_size, int round_mode, int shift_bits);
import "DPI-C" function void   dpi_coproc_reset_op();
import "DPI-C" function void   dpi_coproc_push_a(int idx, int val);
import "DPI-C" function void   dpi_coproc_push_b(int idx, int val);
import "DPI-C" function int    dpi_coproc_compute();                  // 0 = ok, 1 = faltaram palavras
import "DPI-C" function int    dpi_coproc_check_c(int idx, int obs);  // 0 = igual, 1 = divergente, 2 = invalido
import "DPI-C" function int    dpi_coproc_expected(int idx);
`endif

class coproc_ref_wrapper;
  int unsigned n, rm, sb;
`ifdef COPROC_NO_DPI
  int        a_v[], b_v[];
  bit [31:0] c_v[];
  bit        computed;
`endif

  function void init(int unsigned array_size, int unsigned round_mode, int unsigned shift_bits);
    n = array_size; rm = round_mode; sb = shift_bits;
`ifdef COPROC_NO_DPI
    reset_op();
`else
    dpi_coproc_init(int'(array_size), int'(round_mode), int'(shift_bits));
`endif
  endfunction

  function void reset_op();
`ifdef COPROC_NO_DPI
    a_v = new[n*n]; b_v = new[n*n]; c_v = new[n*n]; computed = 0;
`else
    dpi_coproc_reset_op();
`endif
  endfunction

  function void push_a(int idx, int val);
`ifdef COPROC_NO_DPI
    a_v[idx] = val;
`else
    dpi_coproc_push_a(idx, val);
`endif
  endfunction

  function void push_b(int idx, int val);
`ifdef COPROC_NO_DPI
    b_v[idx] = val;
`else
    dpi_coproc_push_b(idx, val);
`endif
  endfunction

  // 0 = ok
  function int compute();
`ifdef COPROC_NO_DPI
    bit signed [127:0] acc, sh;
    bit [31:0]         r;
    for (int i = 0; i < n; i++)
      for (int j = 0; j < n; j++) begin
        acc = 0;
        for (int k = 0; k < n; k++)
          acc = acc + $signed(a_v[i*n+k]) * $signed(b_v[k*n+j]);
        sh = acc >>> sb;
        r  = sh[31:0];
        if (rm != 0 && sb > 0) r = r + acc[sb-1];
        c_v[i*n+j] = r;
      end
    computed = 1;
    return 0;
`else
    return dpi_coproc_compute();
`endif
  endfunction

  function bit [31:0] expected(int idx);
`ifdef COPROC_NO_DPI
    return c_v[idx];
`else
    return dpi_coproc_expected(idx);
`endif
  endfunction

  // 0 = igual
  function int check_c(int idx, bit [31:0] obs);
`ifdef COPROC_NO_DPI
    if (!computed || idx < 0 || idx >= n*n) return 2;
    return (c_v[idx] === obs) ? 0 : 1;
`else
    return dpi_coproc_check_c(idx, int'(obs));
`endif
  endfunction
endclass
