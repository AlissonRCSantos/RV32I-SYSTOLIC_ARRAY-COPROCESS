`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// pipe_regs - registradores de pipeline IF/ID, ID/EX, EX/MEM e MEM/WB
// Cada um com 'en' (stall) e 'clr' (flush sincrono) independentes; reset
// assincrono ativo baixo. 'clr' tem prioridade sobre 'en'.
// -----------------------------------------------------------------------------
module pipe_if_id (
    input  wire        clk_i, input wire rst_n_i, input wire en_i, input wire clr_i,
    input  wire [31:0] pc_i, input wire [31:0] pc_plus_4_i, input wire [31:0] inst_i,
    output reg  [31:0] pc_o, output reg [31:0] pc_plus_4_o, output reg [31:0] inst_o,
    output reg         valid_o
);
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            pc_o <= 32'd0; pc_plus_4_o <= 32'd0; inst_o <= 32'h0000_0013; valid_o <= 1'b0;
        end else if (clr_i) begin
            pc_o <= 32'd0; pc_plus_4_o <= 32'd0; inst_o <= 32'h0000_0013; valid_o <= 1'b0;
        end else if (en_i) begin
            pc_o <= pc_i; pc_plus_4_o <= pc_plus_4_i; inst_o <= inst_i; valid_o <= 1'b1;
        end
    end
endmodule

module pipe_id_ex (
    input  wire        clk_i, input wire rst_n_i, input wire en_i, input wire clr_i,
    input  wire        valid_i,
    input  wire [31:0] pc_i, pc_plus_4_i, rs1_data_i, rs2_data_i, imm_i,
    input  wire [4:0]  rs1_addr_i, rs2_addr_i, rd_addr_i,
    input  wire [2:0]  funct3_i,
    input  wire        funct7_5_i,
    input  wire [11:0] csr_addr_i,
    input  wire [1:0]  alu_op_i,
    input  wire        rs1_sel_i, rs2_sel_i,
    input  wire        mem_we_i, mem_re_i, reg_we_i,
    input  wire [1:0]  reg_sel_i,
    input  wire        is_branch_i, is_jal_i, is_jalr_i, is_csr_i, is_mret_i,
    output reg         valid_o,
    output reg  [31:0] pc_o, pc_plus_4_o, rs1_data_o, rs2_data_o, imm_o,
    output reg  [4:0]  rs1_addr_o, rs2_addr_o, rd_addr_o,
    output reg  [2:0]  funct3_o,
    output reg         funct7_5_o,
    output reg  [11:0] csr_addr_o,
    output reg  [1:0]  alu_op_o,
    output reg         rs1_sel_o, rs2_sel_o,
    output reg         mem_we_o, mem_re_o, reg_we_o,
    output reg  [1:0]  reg_sel_o,
    output reg         is_branch_o, is_jal_o, is_jalr_o, is_csr_o, is_mret_o
);
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            valid_o <= 1'b0;
            pc_o <= 32'd0; pc_plus_4_o <= 32'd0; rs1_data_o <= 32'd0; rs2_data_o <= 32'd0; imm_o <= 32'd0;
            rs1_addr_o <= 5'd0; rs2_addr_o <= 5'd0; rd_addr_o <= 5'd0;
            funct3_o <= 3'd0; funct7_5_o <= 1'b0; csr_addr_o <= 12'd0; alu_op_o <= 2'd0;
            rs1_sel_o <= 1'b0; rs2_sel_o <= 1'b0;
            mem_we_o <= 1'b0; mem_re_o <= 1'b0; reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
            is_branch_o <= 1'b0; is_jal_o <= 1'b0; is_jalr_o <= 1'b0; is_csr_o <= 1'b0; is_mret_o <= 1'b0;
        end else if (clr_i) begin
            valid_o <= 1'b0;
            pc_o <= 32'd0; pc_plus_4_o <= 32'd0; rs1_data_o <= 32'd0; rs2_data_o <= 32'd0; imm_o <= 32'd0;
            rs1_addr_o <= 5'd0; rs2_addr_o <= 5'd0; rd_addr_o <= 5'd0;
            funct3_o <= 3'd0; funct7_5_o <= 1'b0; csr_addr_o <= 12'd0; alu_op_o <= 2'd0;
            rs1_sel_o <= 1'b0; rs2_sel_o <= 1'b0;
            mem_we_o <= 1'b0; mem_re_o <= 1'b0; reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
            is_branch_o <= 1'b0; is_jal_o <= 1'b0; is_jalr_o <= 1'b0; is_csr_o <= 1'b0; is_mret_o <= 1'b0;
        end else if (en_i) begin
            valid_o <= valid_i;
            pc_o <= pc_i; pc_plus_4_o <= pc_plus_4_i; rs1_data_o <= rs1_data_i; rs2_data_o <= rs2_data_i; imm_o <= imm_i;
            rs1_addr_o <= rs1_addr_i; rs2_addr_o <= rs2_addr_i; rd_addr_o <= rd_addr_i;
            funct3_o <= funct3_i; funct7_5_o <= funct7_5_i; csr_addr_o <= csr_addr_i; alu_op_o <= alu_op_i;
            rs1_sel_o <= rs1_sel_i; rs2_sel_o <= rs2_sel_i;
            mem_we_o <= mem_we_i & valid_i; mem_re_o <= mem_re_i & valid_i; reg_we_o <= reg_we_i & valid_i;
            reg_sel_o <= reg_sel_i;
            is_branch_o <= is_branch_i & valid_i; is_jal_o <= is_jal_i & valid_i; is_jalr_o <= is_jalr_i & valid_i;
            is_csr_o <= is_csr_i & valid_i; is_mret_o <= is_mret_i & valid_i;
        end
    end
endmodule

module pipe_ex_mem (
    input  wire        clk_i, input wire rst_n_i, input wire en_i, input wire clr_i,
    input  wire [31:0] alu_result_i, rs2_data_i, pc_plus_4_i,
    input  wire [4:0]  rd_addr_i,
    input  wire [2:0]  funct3_i,
    input  wire        mem_we_i, mem_re_i, reg_we_i,
    input  wire [1:0]  reg_sel_i,
    output reg  [31:0] alu_result_o, rs2_data_o, pc_plus_4_o,
    output reg  [4:0]  rd_addr_o,
    output reg  [2:0]  funct3_o,
    output reg         mem_we_o, mem_re_o, reg_we_o,
    output reg  [1:0]  reg_sel_o
);
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            alu_result_o <= 32'd0; rs2_data_o <= 32'd0; pc_plus_4_o <= 32'd0; rd_addr_o <= 5'd0;
            funct3_o <= 3'd0; mem_we_o <= 1'b0; mem_re_o <= 1'b0; reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
        end else if (clr_i) begin
            alu_result_o <= 32'd0; rs2_data_o <= 32'd0; pc_plus_4_o <= 32'd0; rd_addr_o <= 5'd0;
            funct3_o <= 3'd0; mem_we_o <= 1'b0; mem_re_o <= 1'b0; reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
        end else if (en_i) begin
            alu_result_o <= alu_result_i; rs2_data_o <= rs2_data_i; pc_plus_4_o <= pc_plus_4_i; rd_addr_o <= rd_addr_i;
            funct3_o <= funct3_i; mem_we_o <= mem_we_i; mem_re_o <= mem_re_i; reg_we_o <= reg_we_i; reg_sel_o <= reg_sel_i;
        end
    end
endmodule

module pipe_mem_wb (
    input  wire        clk_i, input wire rst_n_i, input wire en_i, input wire clr_i,
    input  wire [31:0] mem_read_data_i, alu_result_i, pc_plus_4_i,
    input  wire [4:0]  rd_addr_i,
    input  wire        reg_we_i,
    input  wire [1:0]  reg_sel_i,
    output reg  [31:0] mem_read_data_o, alu_result_o, pc_plus_4_o,
    output reg  [4:0]  rd_addr_o,
    output reg         reg_we_o,
    output reg  [1:0]  reg_sel_o
);
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            mem_read_data_o <= 32'd0; alu_result_o <= 32'd0; pc_plus_4_o <= 32'd0; rd_addr_o <= 5'd0;
            reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
        end else if (clr_i) begin
            mem_read_data_o <= 32'd0; alu_result_o <= 32'd0; pc_plus_4_o <= 32'd0; rd_addr_o <= 5'd0;
            reg_we_o <= 1'b0; reg_sel_o <= 2'd0;
        end else if (en_i) begin
            mem_read_data_o <= mem_read_data_i; alu_result_o <= alu_result_i; pc_plus_4_o <= pc_plus_4_i; rd_addr_o <= rd_addr_i;
            reg_we_o <= reg_we_i; reg_sel_o <= reg_sel_i;
        end
    end
endmodule
