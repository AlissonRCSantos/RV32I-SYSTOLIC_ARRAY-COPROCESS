// -----------------------------------------------------------------------------
// soc_mem_if - interface virtual de fronteira e backdoor de memorias do soc_top.
// Referencias hierarquicas ao DUT (u_imem/u_dmem) ficam encapsuladas aqui.
// Nenhuma classe UVM acessa u_dut diretamente.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

interface soc_mem_if (
  input logic clk_i
);
  localparam integer IMEM_WORDS = 4096;
  localparam integer DMEM_WORDS = 16384;

  logic rst_n_i = 1'b0;

  // Sinais de observacao passiva conectados pelo top_tb
  logic        irq_obs;
  logic        coproc_start_obs;
  logic        addr_err_obs;

  task automatic set_reset_n(input bit val);
    @(negedge clk_i);
    rst_n_i = val;
  endtask

  task automatic wait_clk(input int unsigned n_cyc);
    repeat (n_cyc) @(posedge clk_i);
  endtask

  task automatic load_imem_hex(input string hex_path);
    int fd;
    int idx;
    string line;
    logic [31:0] word;
    int rc;
    for (idx = 0; idx < IMEM_WORDS; idx++) begin
      soc_top_uvm_tb.u_dut.u_imem.mem_r[idx] = 32'h0000_0013; // NOP
    end
    fd = $fopen(hex_path, "r");
    if (fd == 0) begin
      $fatal(1, "[soc_mem_if] Nao foi possivel abrir firmware hex: %s", hex_path);
    end
    idx = 0;
    while (!$feof(fd) && idx < IMEM_WORDS) begin
      line = "";
      rc = $fgets(line, fd);
      if (rc > 0) begin
        if ($sscanf(line, "%h", word) == 1) begin
          soc_top_uvm_tb.u_dut.u_imem.mem_r[idx] = word;
          idx++;
        end
      end
    end
    $fclose(fd);
  endtask

  task automatic clear_dmem();
    int idx;
    for (idx = 0; idx < DMEM_WORDS; idx++) begin
      soc_top_uvm_tb.u_dut.u_dmem.mem[idx] = 32'h0000_0000;
    end
  endtask

  task automatic write_dmem_word(input bit [31:0] byte_addr, input bit [31:0] data);
    int unsigned w_idx;
    w_idx = byte_addr[15:2];
    if (w_idx < DMEM_WORDS) begin
      soc_top_uvm_tb.u_dut.u_dmem.mem[w_idx] = data;
    end else begin
      $fatal(1, "[soc_mem_if] write_dmem_word fora da RAM: addr=0x%08h", byte_addr);
    end
  endtask

  function automatic bit [31:0] read_dmem_word(input bit [31:0] byte_addr);
    int unsigned w_idx;
    w_idx = byte_addr[15:2];
    if (w_idx < DMEM_WORDS) begin
      return soc_top_uvm_tb.u_dut.u_dmem.mem[w_idx];
    end
    return 32'h0000_0000;
  endfunction
endinterface
