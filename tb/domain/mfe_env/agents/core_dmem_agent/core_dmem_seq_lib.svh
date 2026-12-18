// -----------------------------------------------------------------------------
// Biblioteca de sequences do core_dmem_agent.
//   core_dmem_rw_seq     : 1 acesso dirigido (LD ou ST) em endereco/be especificos
//   core_dmem_burst_seq  : N acessos aleatorios em uma regiao ou janela de enderecos
// -----------------------------------------------------------------------------
class core_dmem_rw_seq extends uvm_sequence #(core_dmem_seq_item);
  `uvm_object_utils(core_dmem_rw_seq)

  bit          we;
  bit [31:0]   addr;
  bit [3:0]    be          = 4'hF;
  bit [31:0]   wdata       = 32'h0;
  int unsigned idle_cycles = 0;

  // resultados devolvidos apos o acesso
  bit [31:0]   rdata;
  int unsigned stall_cycles;
  bit          addr_err;

  function new(string name = "core_dmem_rw_seq");
    super.new(name);
  endfunction

  task body();
    core_dmem_seq_item it = core_dmem_seq_item::type_id::create("it");
    it.c_region_addr.constraint_mode(0);
    it.c_be_align.constraint_mode(0);
    it.c_region_dist.constraint_mode(0);
    it.c_idle.constraint_mode(0);
    start_item(it);
    if (!it.randomize() with {
      this.we          == local::we;
      this.addr        == local::addr;
      this.be          == local::be;
      this.wdata       == local::wdata;
      this.idle_cycles == local::idle_cycles;
    }) `uvm_fatal("CORE_SEQ", "randomize falhou em core_dmem_rw_seq")
    finish_item(it);
    rdata        = it.rdata;
    stall_cycles = it.stall_cycles;
    addr_err     = it.addr_err;
  endtask
endclass

class core_dmem_rand_seq extends uvm_sequence #(core_dmem_seq_item);
  `uvm_object_utils(core_dmem_rand_seq)

  int unsigned num_items      = 20;
  bit          force_region   = 0;
  addr_region_e target_region = REG_RAM;
  bit          use_window     = 0;
  bit [31:0]   win_lo         = 32'h0000_0000;
  bit [31:0]   win_hi         = 32'h0000_00FC;
  bit          force_we       = 0;
  bit          target_we      = 1'b0;
  int unsigned max_idle       = 3;

  function new(string name = "core_dmem_rand_seq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned i = 0; i < num_items; i++) begin
      core_dmem_seq_item it = core_dmem_seq_item::type_id::create($sformatf("it_%0d", i));
      start_item(it);
      if (!it.randomize() with {
        if (local::force_region) region == local::target_region;
        if (local::use_window)   addr inside {[local::win_lo : local::win_hi]};
        if (local::force_we)     we == local::target_we;
        idle_cycles <= local::max_idle;
      }) `uvm_fatal("CORE_SEQ", "randomize falhou em core_dmem_rand_seq")
      finish_item(it);
    end
  endtask
endclass
