// -----------------------------------------------------------------------------
// mfe_scoreboard - verificador automatico ciclo-a-ciclo do memory_front_end.
//
// Recebe transacoes de TODOS os 5 agentes exclusivamente por portas TLM:
//   core_imp  <- core_dmem_agent.ap
//   ram_a_imp <- ram_dp_agent.ap_ram_a
//   ram_b_imp <- ram_dp_agent.ap_ram_b
//   ccfg_imp  <- coproc_cfg_slave_agent.ap
//   dcfg_imp  <- dma_cfg_agent.ap
//   axi_imp   <- dma_axi_slave_agent.ap
//
// E publica eventos consolidados de cobertura (derivados dos monitores) via ap_cov
// para o mfe_coverage (uvm_subscriber).
//
// Regras verificadas (Spec secao 6 + integridade E2E do DMA):
//   1. Roteamento do memory_decoder (RAM vs COPROC_MMIO vs OUT_OF_MAP)
//   2. Proibicao absoluta de escrita simultanea Porta A + Porta B no mesmo addr[15:2]
//   3. Prioridade do bus_arbiter (DMA nunca sofre stall; Core sofre stall sse Write-Write
//      no mesmo addr[15:2], completando sem perda no ciclo seguinte com byte-enable)
//   4. Integridade de dados RAM (64 KB, READ-FIRST, byte-enable) e MMIO contra o
//      Golden Model (Python via DPI-C ou nativo SV com +define+MFE_NO_DPI)
//   5. Integridade ponta-a-ponta do DMA (RAM <-> AXI4-Lite, sem palavras perdidas/extras)
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_core)
`uvm_analysis_imp_decl(_rama)
`uvm_analysis_imp_decl(_ramb)
`uvm_analysis_imp_decl(_ccfg)
`uvm_analysis_imp_decl(_dcfg)
`uvm_analysis_imp_decl(_axi)

class mfe_scoreboard extends uvm_component;
  `uvm_component_utils(mfe_scoreboard)

  uvm_analysis_imp_core #(core_dmem_seq_item,  mfe_scoreboard) core_imp;
  uvm_analysis_imp_rama #(ram_dp_seq_item,     mfe_scoreboard) ram_a_imp;
  uvm_analysis_imp_ramb #(ram_dp_seq_item,     mfe_scoreboard) ram_b_imp;
  uvm_analysis_imp_ccfg #(coproc_cfg_seq_item, mfe_scoreboard) ccfg_imp;
  uvm_analysis_imp_dcfg #(dma_cfg_seq_item,    mfe_scoreboard) dcfg_imp;
  uvm_analysis_imp_axi  #(dma_axi_seq_item,    mfe_scoreboard) axi_imp;

  uvm_analysis_port #(mfe_cov_item) ap_cov;

  mfe_ref_wrapper ref_model;

  // Buffers indexados por ciclo para avaliacao em ordem cronologica exata
  localparam int unsigned RETIRE_LAG = 32;
  longint unsigned max_obs_cyc   = 0;
  longint unsigned processed_cyc = 0;

  core_dmem_seq_item  core_acc_by_cyc [longint unsigned];
  core_dmem_seq_item  core_stl_by_cyc [longint unsigned];
  ram_dp_seq_item     ram_a_by_cyc    [longint unsigned];
  ram_dp_seq_item     ram_b_by_cyc    [longint unsigned];
  coproc_cfg_seq_item ccfg_by_cyc     [longint unsigned];
  dma_cfg_seq_item    dcfg_by_cyc     [longint unsigned];
  dma_axi_seq_item    axi_wr_by_cyc   [longint unsigned];
  dma_axi_seq_item    axi_rd_by_cyc   [longint unsigned];

  // Dado READ-FIRST esperado na Porta A para loads de 2 ciclos do Core
  bit [31:0] exp_core_ld_by_start [longint unsigned];

  // Estado e filas E2E do DMA
  bit          dma_active;
  bit          dma_dir;
  int unsigned dma_xfer_len;
  int unsigned dma_words_rem;
  bit [31:0]   dma_ram_rd_q [$];   // DIR=0: lido da RAM (Porta B) -> esperado na AXI WR
  bit [31:0]   dma_axi_rd_q [$];   // DIR=1: lido da AXI RD (OKAY) -> esperado na RAM (Porta B)

  // Contadores para o resumo final
  int unsigned cnt_core_ram_rd;
  int unsigned cnt_core_ram_wr;
  int unsigned cnt_core_mmio;
  int unsigned cnt_core_oom;
  int unsigned cnt_dma_rd;
  int unsigned cnt_dma_wr;
  int unsigned cnt_ww_conflicts;
  int unsigned cnt_parallel_cycles;
  int unsigned cnt_checks;
  int unsigned cnt_errors;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ref_model = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    core_imp  = new("core_imp",  this);
    ram_a_imp = new("ram_a_imp", this);
    ram_b_imp = new("ram_b_imp", this);
    ccfg_imp  = new("ccfg_imp",  this);
    dcfg_imp  = new("dcfg_imp",  this);
    axi_imp   = new("axi_imp",   this);
    ap_cov    = new("ap_cov",    this);
    ref_model.reset();
  endfunction

  // Permite pre-carga de memoria sincronizada com o Golden Model (quando usada por um teste)
  function void preload_ram_word(bit [31:0] addr, bit [31:0] data);
    ref_model.mem_write(0, addr, 4'hF, data);
  endfunction

  function void sb_err(string id, string msg);
    cnt_errors++;
    `uvm_error(id, msg)
  endfunction

  // ------------------------------------------------------------------ callbacks TLM
  function void bump_cyc(longint unsigned c);
    if (c > max_obs_cyc) max_obs_cyc = c;
    retire_ready_cycles();
  endfunction

  function void write_core(core_dmem_seq_item t);
    core_dmem_seq_item c;
    $cast(c, t.clone());
    core_acc_by_cyc[c.accept_cycle] = c;
    for (longint unsigned k = c.start_cycle; k < c.accept_cycle; k++)
      core_stl_by_cyc[k] = c;
    bump_cyc(c.accept_cycle);
  endfunction

  function void write_rama(ram_dp_seq_item t);
    ram_dp_seq_item c;
    $cast(c, t.clone());
    ram_a_by_cyc[c.cycle_id] = c;
    bump_cyc(c.cycle_id);
  endfunction

  function void write_ramb(ram_dp_seq_item t);
    ram_dp_seq_item c;
    $cast(c, t.clone());
    ram_b_by_cyc[c.cycle_id] = c;
    bump_cyc(c.cycle_id);
  endfunction

  function void write_ccfg(coproc_cfg_seq_item t);
    coproc_cfg_seq_item c;
    $cast(c, t.clone());
    ccfg_by_cyc[c.cycle_id] = c;
    bump_cyc(c.cycle_id);
  endfunction

  function void write_dcfg(dma_cfg_seq_item t);
    dma_cfg_seq_item c;
    $cast(c, t.clone());
    dcfg_by_cyc[c.cycle_id] = c;
    bump_cyc(c.cycle_id);
  endfunction

  function void write_axi(dma_axi_seq_item t);
    dma_axi_seq_item c;
    $cast(c, t.clone());
    if (c.is_write) axi_wr_by_cyc[c.cycle_id] = c;
    else            axi_rd_by_cyc[c.cycle_id] = c;
    bump_cyc(c.cycle_id);
  endfunction

  function void retire_ready_cycles();
    while (max_obs_cyc > RETIRE_LAG && processed_cyc < (max_obs_cyc - RETIRE_LAG)) begin
      processed_cyc++;
      process_cycle(processed_cyc);
    end
  endfunction

  function void flush_all();
    while (processed_cyc < max_obs_cyc) begin
      processed_cyc++;
      process_cycle(processed_cyc);
    end
  endfunction

  // ------------------------------------------------------------------ emissao de cobertura
  function void emit_cov_decoder(core_dmem_seq_item it);
    mfe_cov_item cv = mfe_cov_item::type_id::create("cov_dec");
    cv.kind         = COV_EVT_DECODER;
    cv.dec_region   = classify_dec_region(it.addr);
    cv.core_we      = it.we;
    cv.core_be_kind = classify_be(it.be);
    ap_cov.write(cv);
  endfunction

  function void emit_cov_arbiter(mfe_conc_e conc, int unsigned arb_stall, bit [3:0] be);
    mfe_cov_item cv = mfe_cov_item::type_id::create("cov_arb");
    cv.kind             = COV_EVT_ARBITER;
    cv.concurrency      = conc;
    cv.arb_stall_cycles = arb_stall;
    cv.core_be_kind     = classify_be(be);
    ap_cov.write(cv);
  endfunction

  function void emit_cov_dma_conc(bit dir, bit is_mmio);
    mfe_cov_item cv = mfe_cov_item::type_id::create("cov_dma");
    cv.kind = COV_EVT_DMA_CONC;
    if (!dir) cv.dma_conc = is_mmio ? DMA_DIR0_CORE_MMIO : DMA_DIR0_CORE_RAM;
    else      cv.dma_conc = is_mmio ? DMA_DIR1_CORE_MMIO : DMA_DIR1_CORE_RAM;
    ap_cov.write(cv);
  endfunction

  // ------------------------------------------------------------------ avaliacao ciclo-a-ciclo
  function void process_cycle(longint unsigned c);
    bit                 has_ca   = core_acc_by_cyc.exists(c);
    bit                 has_cs   = core_stl_by_cyc.exists(c);
    bit                 has_ra   = ram_a_by_cyc.exists(c);
    bit                 has_rb   = ram_b_by_cyc.exists(c);
    bit                 has_cc   = ccfg_by_cyc.exists(c);
    bit                 has_dc   = dcfg_by_cyc.exists(c);
    bit                 has_axw  = axi_wr_by_cyc.exists(c);
    bit                 has_axr  = axi_rd_by_cyc.exists(c);

    core_dmem_seq_item  cit      = has_ca ? core_acc_by_cyc[c] : (has_cs ? core_stl_by_cyc[c] : null);
    ram_dp_seq_item     ra       = has_ra ? ram_a_by_cyc[c] : null;
    ram_dp_seq_item     rb       = has_rb ? ram_b_by_cyc[c] : null;
    coproc_cfg_seq_item cc       = has_cc ? ccfg_by_cyc[c]  : null;
    dma_cfg_seq_item    dc       = has_dc ? dcfg_by_cyc[c]  : null;
    dma_axi_seq_item    axw      = has_axw ? axi_wr_by_cyc[c] : null;
    dma_axi_seq_item    axr      = has_axr ? axi_rd_by_cyc[c] : null;

    int                 exp_reg;
    int                 rc;
    bit [31:0]          exp_word;

    // --------------------------------------------------------- 0. Acompanha configuracao do DMA
    if (has_dc && dc.we) begin
      if (dc.addr[7:2] == DMA_R_XFER_LEN[7:2] && !dma_active)
        dma_xfer_len = {16'h0, dc.wdata[15:0]};
      else if (dc.addr[7:2] == DMA_R_CTRL[7:2] && dc.be[0]) begin
        if (dc.wdata[3]) begin
          // SOFT_RST do DMA
          dma_active    = 0;
          dma_words_rem = 0;
          dma_ram_rd_q.delete();
          dma_axi_rd_q.delete();
        end else if (dc.wdata[0] && !dma_active) begin
          dma_dir       = dc.wdata[1];
          dma_words_rem = dma_xfer_len;
          dma_active    = (dma_xfer_len > 0);
        end
      end
    end

    // --------------------------------------------------------- 1. Regra inviolavel: colisao WW na RAM
    if (has_ra && ra.we && has_rb && rb.we && (ra.addr[15:2] == rb.addr[15:2])) begin
      sb_err("ARB_COLLISION", $sformatf(
        "Escrita simultanea PROIBIDA em Porta A e Porta B na palavra 0x%04h (cyc=%0d)", ra.addr[15:2], c));
    end

    // --------------------------------------------------------- 2. Checagem READ-FIRST da RAM (antes das escritas do ciclo c)
    if (has_ra && !ra.we) begin
      cnt_checks++;
      if (ref_model.mem_read(0, {16'h0, ra.addr}, ra.rdata) != 0) begin
        sb_err("RAM_A_RDATA", $sformatf(
          "Porta A leitura divergente em 0x%04h (cyc=%0d): obtido=0x%08h esperado=0x%08h",
          ra.addr, c, ra.rdata, ref_model.mem_peek({16'h0, ra.addr})));
      end
    end

    if (has_rb && !rb.we) begin
      cnt_checks++;
      cnt_dma_rd++;
      if (ref_model.mem_read(1, {16'h0, rb.addr}, rb.rdata) != 0) begin
        sb_err("RAM_B_RDATA", $sformatf(
          "Porta B (DMA) leitura divergente em 0x%04h (cyc=%0d): obtido=0x%08h esperado=0x%08h",
          rb.addr, c, rb.rdata, ref_model.mem_peek({16'h0, rb.addr})));
      end
      dma_ram_rd_q.push_back(rb.rdata);
    end

    // --------------------------------------------------------- 3. Checagem de roteamento e arbitragem do Core
    if (cit != null) begin
      exp_reg = ref_model.decode_addr(cit.addr);

      // ----- 3A. Regiao RAM (0x0000_0000 .. 0x0000_FFFF)
      if (exp_reg == 0) begin
        if (has_cc)
          sb_err("DEC_ROUTE", $sformatf("Acesso RAM (0x%08h, cyc=%0d) vazou para coproc_cfg", cit.addr, c));

        if (cit.we) begin
          // Core STORE -> verifica regra do bus_arbiter via Golden Model
          bit        dma_req_c  = has_rb;
          bit        dma_we_c   = has_rb ? rb.we : 1'b0;
          bit [31:0] dma_addr_c = has_rb ? {16'h0, rb.addr} : 32'h0;
          bit        core_rdy_c = has_ca ? 1'b1 : 1'b0;
          cnt_checks++;
          rc = ref_model.check_arbiter(1'b1, 1'b1, cit.addr, dma_req_c, dma_we_c, dma_addr_c, core_rdy_c, 1'b1);
          if (rc != 0) begin
            sb_err("ARB_RULE", $sformatf(
              "Violacao bus_arbiter em Core ST 0x%08h (cyc=%0d): ready_obs=%0b dma_req=%0b dma_we=%0b dma_addr=0x%08h (rc=%0d)",
              cit.addr, c, core_rdy_c, dma_req_c, dma_we_c, dma_addr_c, rc));
          end

          if (!has_ca) begin
            // Ciclo de stall do Core por conflito Write-Write
            if (has_ra)
              sb_err("ARB_BLOCK", $sformatf("Porta A permaneceu ativa durante write_conflict (addr=0x%08h cyc=%0d)", cit.addr, c));
            cnt_ww_conflicts++;
            emit_cov_arbiter(CONC_WRITE_WRITE_SAME_ADDR, 1, cit.be);
          end else begin
            // Core STORE aceito neste ciclo
            cnt_core_ram_wr++;
            if (cit.addr_err)
              sb_err("DEC_ERR", $sformatf("addr_err_o=1 em escrita RAM 0x%08h (cyc=%0d)", cit.addr, c));
            if (!has_ra || !ra.we || ra.addr[15:2] != cit.addr[15:2] || ra.be != cit.be || ra.wdata != cit.wdata) begin
              sb_err("DEC_RAM_ST", $sformatf(
                "Core ST 0x%08h (be=%04b wdata=0x%08h cyc=%0d) nao refletiu corretamente na Porta A (%s)",
                cit.addr, cit.be, cit.wdata, c, has_ra ? ra.convert2string() : "AUSENTE"));
            end
            // Cobertura de concorrencia quando DMA tambem acessa RAM neste ciclo
            if (has_rb) begin
              cnt_parallel_cycles++;
              if (rb.addr[15:2] != cit.addr[15:2])
                emit_cov_arbiter(CONC_NO_CONFLICT_DIFF_ADDR, 0, cit.be);
              else if (!rb.we)
                emit_cov_arbiter(CONC_CORE_WR_DMA_RD_SAME_ADDR, 0, cit.be);
            end
            emit_cov_decoder(cit);
            if (dma_active) emit_cov_dma_conc(dma_dir, 1'b0);
          end
        end else begin
          // Core LOAD (2 ciclos por conta do ram_read_latency_adapter: start_cycle + accept_cycle)
          if (c == cit.start_cycle) begin
            if (has_ca)
              sb_err("LD_LAT", $sformatf("Core LOAD em RAM 0x%08h aceito em 1 ciclo (esperado 2 ciclos sync RAM, cyc=%0d)", cit.addr, c));
            if (!has_ra || ra.we || ra.addr[15:2] != cit.addr[15:2]) begin
              sb_err("DEC_RAM_LD", $sformatf(
                "Core LD 0x%08h (start cyc=%0d) nao gerou leitura na Porta A (%s)",
                cit.addr, c, has_ra ? ra.convert2string() : "AUSENTE"));
            end else begin
              exp_core_ld_by_start[c] = ra.rdata;
            end
            // Verifica que o arbitro NAO gerou stall extra mesmo com DMA no mesmo endereco
            if (has_rb) begin
              cnt_parallel_cycles++;
              if (rb.addr[15:2] != cit.addr[15:2])
                emit_cov_arbiter(CONC_NO_CONFLICT_DIFF_ADDR, 0, cit.be);
              else if (!rb.we)
                emit_cov_arbiter(CONC_READ_READ_SAME_ADDR, 0, cit.be);
              else
                emit_cov_arbiter(CONC_CORE_RD_DMA_WR_SAME_ADDR, 0, cit.be);
            end
          end
          if (has_ca) begin
            cnt_core_ram_rd++;
            if (has_rb && c != cit.start_cycle) begin
              cnt_parallel_cycles++;
              if (rb.addr[15:2] != cit.addr[15:2])
                emit_cov_arbiter(CONC_NO_CONFLICT_DIFF_ADDR, 0, cit.be);
              else if (!rb.we)
                emit_cov_arbiter(CONC_READ_READ_SAME_ADDR, 0, cit.be);
              else
                emit_cov_arbiter(CONC_CORE_RD_DMA_WR_SAME_ADDR, 0, cit.be);
            end
            if (cit.addr_err)
              sb_err("DEC_ERR", $sformatf("addr_err_o=1 em leitura RAM 0x%08h (cyc=%0d)", cit.addr, c));
            if (cit.stall_cycles != 1)
              sb_err("ARB_LD_STALL", $sformatf(
                "Core LOAD RAM 0x%08h teve stall_cycles=%0d (esperado 1 da latencia sincrona, 0 do arbitro, cyc=%0d)",
                cit.addr, cit.stall_cycles, c));
            if (exp_core_ld_by_start.exists(cit.start_cycle)) begin
              cnt_checks++;
              exp_word = exp_core_ld_by_start[cit.start_cycle];
              if (cit.rdata !== exp_word) begin
                sb_err("CORE_LD_RDATA", $sformatf(
                  "Core LOAD RAM 0x%08h (cyc=%0d): rdata=0x%08h != Porta A rdata=0x%08h",
                  cit.addr, c, cit.rdata, exp_word));
              end
              exp_core_ld_by_start.delete(cit.start_cycle);
            end
            emit_cov_decoder(cit);
            if (dma_active) emit_cov_dma_conc(dma_dir, 1'b0);
          end
        end

      // ----- 3B. Regiao COPROC_MMIO (0x1000_0000 .. 0x1000_00FF)
      end else if (exp_reg == 1) begin
        if (has_ra)
          sb_err("DEC_ROUTE", $sformatf("Acesso MMIO (0x%08h, cyc=%0d) vazou para RAM Porta A", cit.addr, c));
        if (has_ca) begin
          cnt_core_mmio++;
          if (cit.addr_err)
            sb_err("DEC_ERR", $sformatf("addr_err_o=1 em acesso MMIO 0x%08h (cyc=%0d)", cit.addr, c));
          if (!has_cc) begin
            sb_err("DEC_MMIO_MISS", $sformatf("Acesso MMIO 0x%08h aceito sem transacao em coproc_cfg (cyc=%0d)", cit.addr, c));
          end else begin
            cnt_checks++;
            if (cc.we !== cit.we || cc.addr !== cit.addr[7:0] || cc.be !== cit.be ||
                (cit.we && cc.wdata !== cit.wdata) || (!cit.we && cit.rdata !== cc.rdata)) begin
              sb_err("DEC_MMIO_DATA", $sformatf(
                "Divergencia Core <-> coproc_cfg (cyc=%0d): core=(%s) coproc=(%s)",
                c, cit.convert2string(), cc.convert2string()));
            end
            if (ref_model.check_coproc_mmio(cc.we, cc.addr, cc.be, cc.wdata, cc.rdata) != 0) begin
              sb_err("MMIO_REF", $sformatf(
                "Leitura MMIO off=0x%02h (cyc=%0d): obtido=0x%08h esperado=0x%08h",
                cc.addr, c, cc.rdata, ref_model.mmio_peek(cc.addr)));
            end
          end
          emit_cov_decoder(cit);
          if (dma_active) emit_cov_dma_conc(dma_dir, 1'b1);
        end

      // ----- 3C. Regiao OUT_OF_MAP
      end else begin
        if (has_ra)
          sb_err("OOM_RAM", $sformatf("Acesso fora do mapa 0x%08h gerou atividade na Porta A (cyc=%0d)", cit.addr, c));
        if (has_cc)
          sb_err("OOM_MMIO", $sformatf("Acesso fora do mapa 0x%08h gerou atividade em coproc_cfg (cyc=%0d)", cit.addr, c));
        if (!has_ca)
          sb_err("OOM_STALL", $sformatf("Acesso fora do mapa 0x%08h sofreu stall (deve responder ready=1 imediato, cyc=%0d)", cit.addr, c));
        else begin
          cnt_core_oom++;
          cnt_checks++;
          if (!cit.addr_err)
            sb_err("OOM_ERR", $sformatf("addr_err_o permaneceu 0 em acesso fora do mapa 0x%08h (cyc=%0d)", cit.addr, c));
          if (!cit.we && cit.rdata !== 32'h0)
            sb_err("OOM_RDATA", $sformatf("Leitura fora do mapa 0x%08h retornou 0x%08h (esperado 0, cyc=%0d)", cit.addr, cit.rdata, c));
          emit_cov_decoder(cit);
        end
      end
    end else begin
      // Core ocioso -> nenhuma atividade espúria em Porta A ou MMIO
      if (has_ra)
        sb_err("SPUR_RAM_A", $sformatf("Atividade espúria na Porta A com Core ocioso (cyc=%0d): %s", c, ra.convert2string()));
      if (has_cc)
        sb_err("SPUR_MMIO", $sformatf("Atividade espúria em coproc_cfg com Core ocioso (cyc=%0d): %s", c, cc.convert2string()));
    end

    // --------------------------------------------------------- 4. Atualizacao de escritas na RAM + checagem E2E AXI <-> RAM
    if (has_ra && ra.we) begin
      ref_model.mem_write(0, {16'h0, ra.addr}, ra.be, ra.wdata);
    end

    if (has_rb && rb.we) begin
      cnt_dma_wr++;
      if (rb.be !== 4'hF)
        sb_err("DMA_BE", $sformatf("Escrita DMA na Porta B com be=%04b != 4'hF (cyc=%0d)", rb.be, c));
      if (dma_axi_rd_q.size() == 0) begin
        sb_err("DMA_XPORT", $sformatf("Escrita DMA na Porta B (0x%04h, cyc=%0d) sem leitura AXI correspondente", rb.addr, c));
      end else begin
        cnt_checks++;
        exp_word = dma_axi_rd_q.pop_front();
        if (rb.wdata !== exp_word) begin
          sb_err("DMA_XPORT", $sformatf(
            "DMA AXI->RAM corrupcao em 0x%04h (cyc=%0d): escrito=0x%08h lido_AXI=0x%08h",
            rb.addr, c, rb.wdata, exp_word));
        end
      end
      ref_model.mem_write(1, {16'h0, rb.addr}, rb.be, rb.wdata);
      if (dma_active && dma_dir == 1'b1) begin
        if (dma_words_rem > 0) dma_words_rem--;
        if (dma_words_rem == 0) dma_active = 0;
      end
    end

    if (has_axw) begin
      if (axw.wstrb !== 4'hF)
        sb_err("AXI_STRB", $sformatf("DMA AXI write com wstrb=%04b != 4'hF (cyc=%0d)", axw.wstrb, c));
      if (dma_ram_rd_q.size() == 0) begin
        sb_err("DMA_XPORT", $sformatf("Escrita AXI (addr=0x%08h, cyc=%0d) sem leitura previa na Porta B", axw.addr, c));
      end else begin
        cnt_checks++;
        exp_word = dma_ram_rd_q.pop_front();
        if (axw.wdata !== exp_word) begin
          sb_err("DMA_XPORT", $sformatf(
            "DMA RAM->AXI corrupcao (addr=0x%08h, cyc=%0d): enviado_AXI=0x%08h lido_RAM=0x%08h",
            axw.addr, c, axw.wdata, exp_word));
        end
      end
      if (dma_active && dma_dir == 1'b0) begin
        if (axw.resp != 2'b00) begin
          dma_active    = 0;
          dma_words_rem = 0;
        end else begin
          if (dma_words_rem > 0) dma_words_rem--;
          if (dma_words_rem == 0) dma_active = 0;
        end
      end
    end

    if (has_axr) begin
      if (axr.resp == 2'b00) begin
        dma_axi_rd_q.push_back(axr.rdata);
      end else if (dma_active && dma_dir == 1'b1) begin
        // Erro AXI aborta transferencia: DMA nao deve escrever esta palavra na RAM
        dma_active    = 0;
        dma_words_rem = 0;
      end
    end

    // Limpeza de memoria dos arrays associativos ja aposentados
    if (has_ca)  core_acc_by_cyc.delete(c);
    if (has_cs)  core_stl_by_cyc.delete(c);
    if (has_ra)  ram_a_by_cyc.delete(c);
    if (has_rb)  ram_b_by_cyc.delete(c);
    if (has_cc)  ccfg_by_cyc.delete(c);
    if (has_dc)  dcfg_by_cyc.delete(c);
    if (has_axw) axi_wr_by_cyc.delete(c);
    if (has_axr) axi_rd_by_cyc.delete(c);
  endfunction

  // ------------------------------------------------------------------ check & report
  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    flush_all();
    if (dma_ram_rd_q.size() != 0)
      sb_err("PENDING", $sformatf("Restaram %0d palavra(s) lidas pelo DMA na RAM sem escrita AXI correspondente", dma_ram_rd_q.size()));
    if (dma_axi_rd_q.size() != 0)
      sb_err("PENDING", $sformatf("Restaram %0d palavra(s) lidas pelo DMA na AXI sem escrita na RAM correspondente", dma_axi_rd_q.size()));
    if (exp_core_ld_by_start.num() != 0)
      sb_err("PENDING", $sformatf("Restaram %0d leitura(s) do Core pendentes sem conclusao", exp_core_ld_by_start.num()));
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("MFE_SB_SUMMARY", $sformatf(
      "Resumo MFE Scoreboard: checks=%0d erros=%0d | Core(RAM_RD=%0d RAM_WR=%0d MMIO=%0d OOM=%0d) | DMA(RD=%0d WR=%0d) | Conflitos_WW=%0d Ciclos_Paralelos=%0d",
      cnt_checks, cnt_errors, cnt_core_ram_rd, cnt_core_ram_wr, cnt_core_mmio, cnt_core_oom,
      cnt_dma_rd, cnt_dma_wr, cnt_ww_conflicts, cnt_parallel_cycles), UVM_LOW)
  endfunction
endclass
