// -----------------------------------------------------------------------------
// coproc_cfg_slave_driver - responder reativo MMIO para a faixa 0x1000_0000..00FF.
// Mantem um banco comportamental de 64 registradores de 32 bits (offsets 0x00..0xFC)
// com suporte a byte-enable e injeccao configuravel de wait states em coproc_cfg_ready_i.
// -----------------------------------------------------------------------------
class coproc_cfg_slave_driver extends uvm_driver #(coproc_cfg_seq_item);
  `uvm_component_utils(coproc_cfg_slave_driver)

  coproc_cfg_slave_cfg   cfg;
  virtual coproc_cfg_if  vif;
  logic [31:0]           regs [0:63];
  event                  regs_updated;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    vif = cfg.vif;
  endfunction

  function void reset_regs();
    foreach (regs[i]) regs[i] = 32'h0;
    -> regs_updated;
  endfunction

  function void set_wait_states(int unsigned min_ws, int unsigned max_ws);
    cfg.min_wait_states = min_ws;
    cfg.max_wait_states = (max_ws < min_ws) ? min_ws : max_ws;
  endfunction

  task run_phase(uvm_phase phase);
    reset_regs();
    fork
      drive_rdata_comb();
      drive_ready_and_writes();
    join
  endtask

  // rdata acompanha addr combinacionalmente (mesmo comportamento de coproc_regs.v)
  task drive_rdata_comb();
    vif.rdata = 32'h0;
    forever begin
      @(vif.addr or vif.req or regs_updated);
      vif.rdata = regs[vif.addr[7:2]];
    end
  endtask

  task drive_ready_and_writes();
    int unsigned ws_cnt = 0;
    int unsigned ws_target = 0;
    bit          in_req = 0;

    vif.ready <= 1'b1;
    forever begin
      @(posedge vif.clk_i);
      if (!vif.rst_n_i) begin
        reset_regs();
        ws_cnt    = 0;
        ws_target = (cfg.max_wait_states > 0) ? $urandom_range(cfg.min_wait_states, cfg.max_wait_states) : 0;
        in_req    = 0;
        vif.ready <= (ws_target == 0);
        continue;
      end

      if (vif.req === 1'b1) begin
        if (vif.ready === 1'b1) begin
          // Acesso concluido nesta borda
          if (vif.we === 1'b1) begin
            for (int lane = 0; lane < 4; lane++)
              if (vif.be[lane] === 1'b1)
                regs[vif.addr[7:2]][lane*8 +: 8] = vif.wdata[lane*8 +: 8];
            -> regs_updated;
          end
          ws_cnt    = 0;
          ws_target = (cfg.max_wait_states > 0) ? $urandom_range(cfg.min_wait_states, cfg.max_wait_states) : 0;
          in_req    = 0;
          vif.ready <= (ws_target == 0);
        end else begin
          // Ainda em wait state
          in_req = 1;
          ws_cnt++;
          vif.ready <= (ws_cnt >= ws_target);
        end
      end else begin
        ws_cnt = 0;
        if (!in_req && cfg.max_wait_states == 0) begin
          ws_target = 0;
          vif.ready <= 1'b1;
        end else if (in_req) begin
          in_req    = 0;
          ws_target = (cfg.max_wait_states > 0) ? $urandom_range(cfg.min_wait_states, cfg.max_wait_states) : 0;
          vif.ready <= (ws_target == 0);
        end
      end
    end
  endtask
endclass
