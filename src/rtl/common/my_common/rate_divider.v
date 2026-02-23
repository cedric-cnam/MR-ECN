module rate_divider #
(
    parameter READY_WIDTH = 4,
    parameter COUNTER_WIDTH = 8
)
(
    input  wire                       clk, rst,

    input  wire  [COUNTER_WIDTH-1:0]  divider,

    input  wire  [READY_WIDTH-1:0]    ready_in,
    output reg  [READY_WIDTH-1:0]     ready_out
);

reg [COUNTER_WIDTH-1:0] count_reg;

always @(posedge clk) begin
    if (rst) begin
        count_reg <= 0;
        ready_out <= 0;
    end else begin
        if (count_reg < divider) begin
            count_reg <= count_reg + 1;
            ready_out <= 0;
        end else begin
            count_reg <= 0;
            ready_out <= ready_in;
        end
    end
end

endmodule