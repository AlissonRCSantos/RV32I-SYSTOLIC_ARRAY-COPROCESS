class dma_axi_resp_seq extends uvm_sequence #(dma_axi_seq_item);
  `uvm_object_utils(dma_axi_resp_seq)
  dma_axi_config cfg;
  function new(string name = "dma_axi_resp_seq"); super.new(name); endfunction

  task body();
    dma_axi_seq_item it;
    forever begin
      it = dma_axi_seq_item::type_id::create("resp");
      start_item(it);
      cfg.txn_count++;
      case (cfg.err_mode)
        0:       if (!it.randomize() with { resp == 2'b00; aw_delay <= cfg.delay_max; w_delay <= cfg.delay_max;
                      b_delay <= cfg.delay_max; ar_delay <= cfg.delay_max; r_delay <= cfg.delay_max; })
                   `uvm_fatal("AXI_SEQ", "randomize falhou")
        1:       if (!it.randomize() with { aw_delay <= cfg.delay_max; w_delay <= cfg.delay_max;
                      b_delay <= cfg.delay_max; ar_delay <= cfg.delay_max; r_delay <= cfg.delay_max; })
                   `uvm_fatal("AXI_SEQ", "randomize falhou")
        2:       if (!it.randomize() with { resp == 2'b10; aw_delay <= cfg.delay_max; w_delay <= cfg.delay_max;
                      b_delay <= cfg.delay_max; ar_delay <= cfg.delay_max; r_delay <= cfg.delay_max; })
                   `uvm_fatal("AXI_SEQ", "randomize falhou")
        default: if (!it.randomize() with { resp == ((cfg.txn_count == cfg.err_nth) ? 2'b10 : 2'b00);
                      aw_delay <= cfg.delay_max; w_delay <= cfg.delay_max; b_delay <= cfg.delay_max;
                      ar_delay <= cfg.delay_max; r_delay <= cfg.delay_max; })
                   `uvm_fatal("AXI_SEQ", "randomize falhou")
      endcase
      finish_item(it);
    end
  endtask
endclass
