`timescale 1ns/1ps
// Program counter with active-low reset and enable for pipeline stalls.
module pc_reg (
    input  wire        clk_i,
    input  wire        rst_n_i,
    input  wire        pc_en_i,
    input  wire [31:0] pc_next_i,
    output reg  [31:0] pc_o
);
    always @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i)
            pc_o <= 32'b0;
        else if (pc_en_i)
            pc_o <= {pc_next_i[31:2], 2'b00};
    end
endmodule
