// -----------------------------------------------------------------------------
// soc_mem_seq_lib - biblioteca de sequences dirigidas e aleatorias do soc_top.
// Todas geram itens via start_item / randomize / finish_item.
// -----------------------------------------------------------------------------
class soc_mem_base_seq extends uvm_sequence #(soc_op_item);
  `uvm_object_utils(soc_mem_base_seq)

  int unsigned array_size = 4;

  function new(string name = "soc_mem_base_seq");
    super.new(name);
  endfunction

  task run_single(
    input soc_data_pattern_e pat,
    input soc_layout_e       lay,
    input bit                irq,
    input bit                fix_addrs = 1'b0,
    input bit [31:0]         a_addr = 32'h0000_1000,
    input bit [31:0]         b_addr = 32'h0000_2000,
    input bit [31:0]         c_addr = 32'h0000_3000
  );
    soc_op_item req;
    req = soc_op_item::type_id::create("req");
    start_item(req);
    if (!req.randomize() with {
      n       == array_size;
      pattern == pat;
      layout  == lay;
      use_irq == irq;
      if (fix_addrs) {
        addr_a == a_addr;
        addr_b == b_addr;
        addr_c == c_addr;
      }
    }) begin
      `uvm_fatal("SOC_SEQ", $sformatf("Falha ao randomizar item (pat=%s lay=%s)", pat.name(), lay.name()))
    end
    finish_item(req);
  endtask
endclass

// 1. Sanidade: I * B nos modos IRQ e Polling
class soc_sanity_seq extends soc_mem_base_seq;
  `uvm_object_utils(soc_sanity_seq)
  function new(string name = "soc_sanity_seq");
    super.new(name);
  endfunction
  task body();
    run_single(SOC_PAT_IDENTITY,     SOC_LAYOUT_DISJOINT, 1'b1, 1'b1, 32'h1000, 32'h2000, 32'h3000);
    run_single(SOC_PAT_IDENTITY,     SOC_LAYOUT_DISJOINT, 1'b0, 1'b1, 32'h1000, 32'h2000, 32'h3000);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_DISJOINT, 1'b1, 1'b1, 32'h4000, 32'h5000, 32'h6000);
  endtask
endclass

// 2. Casos extremos de dados INT32 (zeros, -1, -2^31, +2^31-1)
class soc_corner_seq extends soc_mem_base_seq;
  `uvm_object_utils(soc_corner_seq)
  function new(string name = "soc_corner_seq");
    super.new(name);
  endfunction
  task body();
    run_single(SOC_PAT_ZEROS,           SOC_LAYOUT_DISJOINT, 1'b1);
    run_single(SOC_PAT_ALL_MINUS1,      SOC_LAYOUT_DISJOINT, 1'b0);
    run_single(SOC_PAT_SIGNED_EXTREMES, SOC_LAYOUT_DISJOINT, 1'b1);
    run_single(SOC_PAT_SIGNED_EXTREMES, SOC_LAYOUT_DISJOINT, 1'b0);
  endtask
endclass

// 3. Operacoes in-place (C sobrescreve A e C sobrescreve B)
class soc_inplace_seq extends soc_mem_base_seq;
  `uvm_object_utils(soc_inplace_seq)
  function new(string name = "soc_inplace_seq");
    super.new(name);
  endfunction
  task body();
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_INPLACE_CA, 1'b1);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_INPLACE_CA, 1'b0);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_INPLACE_CB, 1'b1);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_INPLACE_CB, 1'b0);
  endtask
endclass

// 4. Varredura de faixas de endereco na RAM (LOW e HIGH)
class soc_addr_sweep_seq extends soc_mem_base_seq;
  `uvm_object_utils(soc_addr_sweep_seq)
  function new(string name = "soc_addr_sweep_seq");
    super.new(name);
  endfunction
  task body();
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_RAM_LOW,  1'b1);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_RAM_LOW,  1'b0);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_RAM_HIGH, 1'b1);
    run_single(SOC_PAT_RANDOM_SMALL, SOC_LAYOUT_RAM_HIGH, 1'b0);
  endtask
endclass

// 5. Aleatorio com restricoes (constrained-random) parametrizavel por num_ops
class soc_random_seq extends soc_mem_base_seq;
  `uvm_object_utils(soc_random_seq)

  int unsigned num_ops = 8;

  function new(string name = "soc_random_seq");
    super.new(name);
  endfunction

  task body();
    soc_op_item req;
    for (int unsigned k = 0; k < num_ops; k++) begin
      req = soc_op_item::type_id::create($sformatf("rnd_req_%0d", k));
      start_item(req);
      if (!req.randomize() with {
        n == array_size;
        pattern dist {
          SOC_PAT_RANDOM_SMALL    := 4,
          SOC_PAT_RANDOM_FULL     := 2,
          SOC_PAT_SIGNED_EXTREMES := 2,
          SOC_PAT_IDENTITY        := 1,
          SOC_PAT_ALL_MINUS1      := 1
        };
        layout dist {
          SOC_LAYOUT_DISJOINT   := 4,
          SOC_LAYOUT_INPLACE_CA := 2,
          SOC_LAYOUT_INPLACE_CB := 2,
          SOC_LAYOUT_RAM_LOW    := 1,
          SOC_LAYOUT_RAM_HIGH   := 1
        };
      }) begin
        `uvm_fatal("SOC_RND_SEQ", "Falha na randomizacao constrained-random")
      end
      finish_item(req);
    end
  endtask
endclass
