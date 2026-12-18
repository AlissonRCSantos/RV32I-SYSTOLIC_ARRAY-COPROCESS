// -----------------------------------------------------------------------------
// soc_tests.svh - classe base e os 6 testes UVM do soc_top_env:
//   1. soc_sanity_identity_test
//   2. soc_corner_cases_test
//   3. soc_inplace_overlap_test
//   4. soc_addr_sweep_test
//   5. soc_back_to_back_test
//   6. soc_random_stress_test
// Selecao por linha de comando: +UVM_TESTNAME=<teste>
// Veredito explicito no log: TEST PASS / TEST FAIL (UVM_ERROR=.. UVM_FATAL=..)
// -----------------------------------------------------------------------------
class soc_base_test extends uvm_test;
  `uvm_component_utils(soc_base_test)

  soc_env          env;
  int unsigned     array_size  = 4;
  int unsigned     num_ops     = 8;
  string           fw_hex_path = "";

  function new(string name = "soc_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    soc_mem_cfg        mcfg;
    soc_bus_cfg        bcfg;
    virtual soc_mem_if mvif;
    virtual soc_bus_if bvif;
    int                tmp_n, tmp_rm, tmp_sb;

    super.build_phase(phase);

    if (!uvm_config_db#(int)::get(this, "", "ARRAY_SIZE", tmp_n)) tmp_n = 4;
    if (!uvm_config_db#(int)::get(this, "", "ROUND_MODE", tmp_rm)) tmp_rm = 0;
    if (!uvm_config_db#(int)::get(this, "", "SHIFT_BITS", tmp_sb)) tmp_sb = 0;
    array_size = tmp_n;

    void'($value$plusargs("NUM_OPS=%d", num_ops));
    if (!$value$plusargs("FW_HEX=%s", fw_hex_path) || fw_hex_path == "") begin
      void'(uvm_config_db#(string)::get(this, "", "FW_HEX", fw_hex_path));
    end

    if (!uvm_config_db#(virtual soc_mem_if)::get(this, "", "mem_vif", mvif))
      `uvm_fatal("SOC_TEST_VIF", "mem_vif nao encontrado no config_db")
    if (!uvm_config_db#(virtual soc_bus_if)::get(this, "", "bus_vif", bvif))
      `uvm_fatal("SOC_TEST_VIF", "bus_vif nao encontrado no config_db")

    mcfg = soc_mem_cfg::type_id::create("mcfg");
    mcfg.vif         = mvif;
    mcfg.is_active   = UVM_ACTIVE;
    mcfg.array_size  = array_size;
    mcfg.round_mode  = tmp_rm;
    mcfg.shift_bits  = tmp_sb;
    mcfg.fw_hex_path = fw_hex_path;

    bcfg = soc_bus_cfg::type_id::create("bcfg");
    bcfg.vif        = bvif;
    bcfg.is_active  = UVM_PASSIVE;
    bcfg.array_size = array_size;

    uvm_config_db#(int unsigned)::set(this, "env", "ARRAY_SIZE", array_size);
    uvm_config_db#(soc_mem_cfg)::set(this, "env.mem_agt", "cfg", mcfg);
    uvm_config_db#(soc_bus_cfg)::set(this, "env.bus_agt", "cfg", bcfg);

    uvm_top.set_timeout(50_000_000ns, 0);
    env = soc_env::type_id::create("env", this);
  endfunction

  function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    uvm_top.print_topology();
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this, "cenario soc_top_env");
    run_scenario();
    #(env.clk_ns * 20);
    phase.drop_objection(this, "cenario concluido");
  endtask

  virtual task run_scenario();
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server rs = uvm_report_server::get_server();
    int ne = rs.get_severity_count(UVM_ERROR);
    int nf = rs.get_severity_count(UVM_FATAL);
    super.report_phase(phase);
    if (ne == 0 && nf == 0)
      `uvm_info("TEST_RESULT", $sformatf("TEST PASS [%s] (ARRAY_SIZE=%0d UVM_ERROR=0 UVM_FATAL=0)", get_type_name(), array_size), UVM_NONE)
    else
      `uvm_info("TEST_RESULT", $sformatf("TEST FAIL [%s] (ARRAY_SIZE=%0d UVM_ERROR=%0d UVM_FATAL=%0d)", get_type_name(), array_size, ne, nf), UVM_NONE)
  endfunction
endclass

// 1. Sanidade: matriz identidade I*B + aleatorio pequeno em modos IRQ e Polling
class soc_sanity_identity_test extends soc_base_test;
  `uvm_component_utils(soc_sanity_identity_test)
  function new(string name = "soc_sanity_identity_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_sanity_seq seq = soc_sanity_seq::type_id::create("seq");
    seq.array_size = array_size;
    seq.start(env.mem_agt.sqr);
  endtask
endclass

// 2. Casos extremos INT32 (zeros, -1, -2^31 e +2^31-1)
class soc_corner_cases_test extends soc_base_test;
  `uvm_component_utils(soc_corner_cases_test)
  function new(string name = "soc_corner_cases_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_corner_seq seq = soc_corner_seq::type_id::create("seq");
    seq.array_size = array_size;
    seq.start(env.mem_agt.sqr);
  endtask
endclass

// 3. Operacoes in-place (C sobrescreve A e C sobrescreve B em IRQ e Polling)
class soc_inplace_overlap_test extends soc_base_test;
  `uvm_component_utils(soc_inplace_overlap_test)
  function new(string name = "soc_inplace_overlap_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_inplace_seq seq = soc_inplace_seq::type_id::create("seq");
    seq.array_size = array_size;
    seq.start(env.mem_agt.sqr);
  endtask
endclass

// 4. Varredura de enderecos baixos e altos na RAM 64 KB
class soc_addr_sweep_test extends soc_base_test;
  `uvm_component_utils(soc_addr_sweep_test)
  function new(string name = "soc_addr_sweep_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_addr_sweep_seq seq = soc_addr_sweep_seq::type_id::create("seq");
    seq.array_size = array_size;
    seq.start(env.mem_agt.sqr);
  endtask
endclass

// 5. Operacoes sequenciais combinando sanidade, extremos e in-place na mesma execucao
class soc_back_to_back_test extends soc_base_test;
  `uvm_component_utils(soc_back_to_back_test)
  function new(string name = "soc_back_to_back_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_sanity_seq  s1 = soc_sanity_seq ::type_id::create("s1");
    soc_corner_seq  s2 = soc_corner_seq ::type_id::create("s2");
    soc_inplace_seq s3 = soc_inplace_seq::type_id::create("s3");
    s1.array_size = array_size; s2.array_size = array_size; s3.array_size = array_size;
    s1.start(env.mem_agt.sqr);
    s2.start(env.mem_agt.sqr);
    s3.start(env.mem_agt.sqr);
  endtask
endclass

// 6. Teste aleatorio com restricoes (seed via -svseed, quantidade via +NUM_OPS=<n>)
class soc_random_stress_test extends soc_base_test;
  `uvm_component_utils(soc_random_stress_test)
  function new(string name = "soc_random_stress_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
  task run_scenario();
    soc_random_seq seq = soc_random_seq::type_id::create("seq");
    seq.array_size = array_size;
    seq.num_ops    = num_ops;
    seq.start(env.mem_agt.sqr);
  endtask
endclass
