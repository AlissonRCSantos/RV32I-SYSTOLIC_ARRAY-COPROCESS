class dma_base_test extends uvm_test;
  `uvm_component_utils(dma_base_test)
  dma_env env;

  function new(string name = "dma_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "env.cfg_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "env.mem_agt", "is_active", UVM_ACTIVE);
    uvm_config_db#(uvm_active_passive_enum)::set(this, "env.axi_agt", "is_active", UVM_ACTIVE);
    env = dma_env::type_id::create("env", this);
  endfunction

  task preload_ram(bit [31:0] base, int unsigned words);
    for (int unsigned i = 0; i < words; i++)
      env.mem_agt.cfg.ram.write(base + i*4, $urandom);
  endtask

  task run_xfer(bit [31:0] mem_a, bit [31:0] axi_a, int unsigned len, bit dir, bit inc, bit wait_done = 1);
    dma_xfer_seq s = dma_xfer_seq::type_id::create("s");
    s.mem_addr = mem_a; s.axi_addr = axi_a; s.len = len; s.dir = dir; s.axi_inc = inc;
    s.wait_done = wait_done;
    s.start(env.cfg_agt.sqr);
  endtask
endclass

class dma_sanity_test extends dma_base_test;
  `uvm_component_utils(dma_sanity_test)
  function new(string name = "dma_sanity_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    preload_ram(32'h0000_0100, 4);
    run_xfer(32'h0000_0100, 32'h2000_0000, 4, 0, 1);
    run_xfer(32'h0000_0200, 32'h2000_0000, 4, 1, 1);
    phase.drop_objection(this);
  endtask
endclass

class dma_matrix_sizes_test extends dma_base_test;
  `uvm_component_utils(dma_matrix_sizes_test)
  function new(string name = "dma_matrix_sizes_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    int unsigned sizes[] = '{4, 16, 64};
    phase.raise_objection(this);
    foreach (sizes[i]) begin
      preload_ram(32'h0000_0000, sizes[i]);
      for (int dir = 0; dir < 2; dir++)
        for (int inc = 0; inc < 2; inc++)
          run_xfer(32'h0000_0000, 32'h3000_0000, sizes[i], dir, inc);
    end
    phase.drop_objection(this);
  endtask
endclass

class dma_zero_len_test extends dma_base_test;
  `uvm_component_utils(dma_zero_len_test)
  function new(string name = "dma_zero_len_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    run_xfer(32'h0000_0000, 32'h2000_0000, 0, 0, 0);
    run_xfer(32'h0000_0000, 32'h2000_0000, 0, 1, 1);
    phase.drop_objection(this);
  endtask
endclass

class dma_backpressure_test extends dma_base_test;
  `uvm_component_utils(dma_backpressure_test)
  function new(string name = "dma_backpressure_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    env.mem_agt.cfg.stall_en  = 1;
    env.mem_agt.cfg.stall_max = 5;
    env.axi_agt.cfg.delay_max = 4;
    preload_ram(32'h0000_0400, 16);
    run_xfer(32'h0000_0400, 32'h4000_0000, 16, 0, 1);
    run_xfer(32'h0000_0500, 32'h4000_0000, 16, 1, 1);
    phase.drop_objection(this);
  endtask
endclass

class dma_error_injection_test extends dma_base_test;
  `uvm_component_utils(dma_error_injection_test)
  function new(string name = "dma_error_injection_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    dma_start_busy_seq sb_seq;
    phase.raise_objection(this);
    preload_ram(32'h0000_0000, 8);
    env.axi_agt.cfg.err_mode = 2;
    run_xfer(32'h0000_0000, 32'h5000_0000, 8, 0, 1);
    run_xfer(32'h0000_0000, 32'h5000_0000, 8, 1, 1);
    env.axi_agt.cfg.err_mode = 0;
    run_xfer(32'h0000_0000, 32'h5000_0000, 16, 0, 1, 0);
    sb_seq = dma_start_busy_seq::type_id::create("sb_seq");
    sb_seq.start(env.cfg_agt.sqr);
    phase.drop_objection(this);
  endtask
endclass

class dma_soft_rst_test extends dma_base_test;
  `uvm_component_utils(dma_soft_rst_test)
  function new(string name = "dma_soft_rst_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    dma_soft_rst_seq rst_s = dma_soft_rst_seq::type_id::create("rst_s");
    phase.raise_objection(this);
    rst_s.start(env.cfg_agt.sqr);
    preload_ram(32'h0000_0000, 32);
    run_xfer(32'h0000_0000, 32'h6000_0000, 32, 0, 1, 0);
    #100ns;
    rst_s.start(env.cfg_agt.sqr);
    run_xfer(32'h0000_0000, 32'h6000_0000, 4, 0, 1);
    phase.drop_objection(this);
  endtask
endclass

class dma_random_test extends dma_base_test;
  `uvm_component_utils(dma_random_test)
  function new(string name = "dma_random_test", uvm_component parent = null); super.new(name, parent); endfunction
  task run_phase(uvm_phase phase);
    int unsigned n = 10, len;
    bit dir, inc;
    void'($value$plusargs("NUM_XFERS=%d", n));
    phase.raise_objection(this);
    env.mem_agt.cfg.stall_en  = 1;
    env.mem_agt.cfg.stall_max = 5;
    env.axi_agt.cfg.delay_max = 4;
    env.axi_agt.cfg.err_mode  = 1;
    repeat (n) begin
      len = $urandom_range(1, 64);
      dir = $urandom_range(0, 1);
      inc = $urandom_range(0, 1);
      preload_ram(32'h0000_0000, len);
      run_xfer(32'h0000_0000, 32'h7000_0000, len, dir, inc);
    end
    phase.drop_objection(this);
  endtask
endclass
