// -----------------------------------------------------------------------------
// soc_ref_model - componente UVM de referencia separado (Spec secao 4.1 e 5).
// Recebe transacoes observadas do monitor via TLM (A, B, n, ROUND_MODE, SHIFT_BITS),
// calcula a matriz C esperada via Golden Model Python/DPI-C (ou SV nativo com
// +define+SOC_NO_DPI) e publica para o scoreboard via uvm_analysis_port.
// -----------------------------------------------------------------------------
`ifndef SOC_NO_DPI
import "DPI-C" function void dpi_soc_reset();
import "DPI-C" function void dpi_soc_set_a(int idx, int val);
import "DPI-C" function void dpi_soc_set_b(int idx, int val);
import "DPI-C" function int  dpi_soc_compute(int n, int round_mode, int shift_bits);
import "DPI-C" function int  dpi_soc_get_c(int idx);
`endif

class soc_ref_model extends uvm_component;
  `uvm_component_utils(soc_ref_model)

  uvm_analysis_imp  #(soc_op_item, soc_ref_model) in_imp;
  uvm_analysis_port #(soc_op_item)                ap;

  function new(string name = "soc_ref_model", uvm_component parent = null);
    super.new(name, parent);
    in_imp = new("in_imp", this);
    ap     = new("ap", this);
  endfunction

  function void write(soc_op_item t);
    soc_op_item exp_item;
    int unsigned n;
    int signed   a_s, b_s;
    longint signed acc;
    bit signed [65:0] acc_66;
    bit [31:0]   trunc_w;
    bit [31:0]   res_w;

    n = t.n;
    exp_item = soc_op_item::type_id::create($sformatf("exp_op_%0d", t.op_id));
    exp_item.do_copy(t);

`ifdef SOC_NO_DPI
    for (int unsigned i = 0; i < n; i++) begin
      for (int unsigned j = 0; j < n; j++) begin
        acc = 64'sd0;
        for (int unsigned k = 0; k < n; k++) begin
          a_s = t.mat_a[i * n + k];
          b_s = t.mat_b[k * n + j];
          acc += longint'(a_s) * longint'(b_s);
        end
        acc_66 = acc;
        if (t.round_mode != 0 && t.shift_bits > 0) begin
          trunc_w = acc_66[t.shift_bits +: 32];
          res_w   = trunc_w + {31'b0, acc_66[t.shift_bits - 1]};
        end else begin
          res_w   = acc_66[t.shift_bits +: 32];
        end
        exp_item.mat_c[i * n + j] = res_w;
      end
    end
`else
    dpi_soc_reset();
    for (int unsigned idx = 0; idx < n * n; idx++) begin
      dpi_soc_set_a(int'(idx), int'(t.mat_a[idx]));
      dpi_soc_set_b(int'(idx), int'(t.mat_b[idx]));
    end
    if (dpi_soc_compute(int'(n), int'(t.round_mode), int'(t.shift_bits)) != 0) begin
      `uvm_error("SOC_REF_DPI", $sformatf("Falha no dpi_soc_compute para N=%0d", n))
    end
    for (int unsigned idx = 0; idx < n * n; idx++) begin
      exp_item.mat_c[idx] = unsigned'(dpi_soc_get_c(int'(idx)));
    end
`endif

    ap.write(exp_item);
  endfunction
endclass
