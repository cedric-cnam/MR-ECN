`timescale 1ns / 1ps

module counter #
(
    parameter COUNTER_WIDTH = 32
)
(
    input  wire                         clk, rst,

    input  wire                         trigger,
    output wire  [COUNTER_WIDTH-1:0]    cnt_out
);

reg [COUNTER_WIDTH-1:0] count_reg;

always @(posedge clk) begin
    if (rst) begin
        count_reg <= 0;
    end else begin
        count_reg <= trigger ? count_reg + 1 : count_reg;
    end
end

assign cnt_out = count_reg;

endmodule