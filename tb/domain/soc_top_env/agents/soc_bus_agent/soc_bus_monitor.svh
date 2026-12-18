// -----------------------------------------------------------------------------
// soc_bus_monitor - monitor passivo de barramento interno (CPU <-> Front-End/DMA).
// Garante que apos START do coprocessador, todas as escritas na regiao de C sao
// feitas exclusivamente pelo DMA (Porta B) e nenhuma parte da CPU.
// -----------------------------------------------------------------------------
class soc_bus_monitor extends uvm_monitor;
  `uvm_component_utils(soc_bus_monitor)

  soc_bus_cfg                    cfg;
  virtual soc_bus_if             vif;
  uvm_analysis_port #(soc_bus_event) ap;

  function new(string name = "soc_bus_monitor", uvm_component parent = null);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(soc_bus_cfg)::get(this, "", "cfg", cfg) || cfg == null)
      `uvm_fatal("SOC_BMON_CFG", "soc_bus_cfg nao encontrado no config_db")
    vif = cfg.vif;
    if (vif == null)
      `uvm_fatal("SOC_BMON_VIF", "virtual soc_bus_if nulo em soc_bus_monitor")
  endfunction

  task run_phase(uvm_phase phase);
    soc_bus_event ev;
    bit           in_op;
    bit           in_dma_win;
    bit           irq_q;
    int unsigned  n2_bytes;
    bit [31:0]    dma_b_byte_addr;

    n2_bytes = 4 * cfg.array_size * cfg.array_size;

    forever begin
      // Aguarda liberacao de reset
      do begin
        @(posedge vif.clk_i);
      end while (vif.rst_n_i !== 1'b1);

      ev = soc_bus_event::type_id::create("bus_ev");
      in_op      = 1'b1;
      in_dma_win = 1'b0;
      irq_q      = (vif.irq === 1'b1);
      begin
        int unsigned cyc = 0;
        while (vif.rst_n_i === 1'b1 && in_op && cyc < 250000) begin
          @(posedge vif.clk_i);
          cyc++;
          if (vif.rst_n_i !== 1'b1) break;

        if (in_dma_win) ev.coproc_cycles++;

        if (vif.addr_err === 1'b1) ev.addr_err_count++;
        if (vif.irq === 1'b1 && !irq_q) ev.irq_edges++;
        irq_q = (vif.irq === 1'b1);

        // Conflito Write-Write no bus_arbiter
        if (vif.core_dmem_req && vif.core_dmem_we && !vif.core_dmem_ready &&
            (vif.core_dmem_addr[31:16] == 16'h0000) && vif.ram_b_en && (|vif.ram_b_we)) begin
          ev.ww_stalls++;
        end

        // Captura escrita MMIO da CPU (incluindo ADDR_C = 0x1000_0010)
        if (vif.core_dmem_req && vif.core_dmem_we && vif.core_dmem_ready) begin
          if (vif.core_dmem_addr[31:8] == 24'h100000) begin
            ev.core_mmio_wr++;
            if (vif.core_dmem_addr[7:0] == 8'h10) begin
              ev.addr_c = vif.core_dmem_wdata;
            end
          end else if (vif.core_dmem_addr[31:16] == 16'h0000) begin
            ev.core_ram_wr++;
            if (in_dma_win &&
                vif.core_dmem_addr >= ev.addr_c &&
                vif.core_dmem_addr <  ev.addr_c + n2_bytes) begin
              ev.cpu_writes_to_c++;
            end
          end

          // Fim do firmware (FLAG_END = 0x600D em 0x0108)
          if (vif.core_dmem_addr == 32'h0000_0108 && vif.core_dmem_wdata == 32'h0000_600D) begin
            in_dma_win = 1'b0;
            in_op      = 1'b0;
          end
        end

        // Monitora escritas do DMA pela Porta B na regiao de C
        if (in_dma_win && vif.ram_b_en && (|vif.ram_b_we)) begin
          dma_b_byte_addr = {16'h0000, vif.ram_b_addr, 2'b00};
          if (dma_b_byte_addr >= ev.addr_c && dma_b_byte_addr < ev.addr_c + n2_bytes) begin
            ev.dma_writes_to_c++;
          end
        end

        if (vif.coproc_start === 1'b1) begin
          in_dma_win = 1'b1;
        end
        end
      end

      ev.dma_autonomy_ok = (ev.cpu_writes_to_c == 0) && (ev.dma_writes_to_c >= cfg.array_size * cfg.array_size);
      ap.write(ev);

      while (vif.rst_n_i === 1'b1) begin
        @(posedge vif.clk_i);
      end
    end
  endtask
endclass
