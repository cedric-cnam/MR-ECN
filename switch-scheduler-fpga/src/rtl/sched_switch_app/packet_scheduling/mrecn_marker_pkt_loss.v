`timescale 1ns / 1ps

module mrecn_marker_pkt_loss #
(
    // AXIS parameters
    parameter AXIS_DATA_WIDTH = 128,
    // MRECN Parameters
    parameter MRECN_OFFSET = 120+32,
    parameter MRECN_RES_ID_WIDTH = 2,
    parameter MRECN_CONG_SEV_WIDTH = 3,
    parameter MRECN_WIDTH = 1+MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH,
    // Structural Parameters
    parameter PKT_DROP_CNT_WIDTH = 32,
    parameter CLK_CNT_MAX = (MRECN_OFFSET/AXIS_DATA_WIDTH),
    parameter CLK_CNT_WIDTH = $clog2(CLK_CNT_MAX)
)
(
    input  wire                                     clk, rst,
    // Control signals
    input  wire [PKT_DROP_CNT_WIDTH-1:0]            fifo_pkt_drop_cnt,
    // AXIS Signals
    input  wire [AXIS_DATA_WIDTH-1:0]               s_axis_tdata,
    input  wire                                     s_axis_tvalid,
    input  wire                                     s_axis_tready,
    input  wire                                     s_axis_tlast,
    output wire [AXIS_DATA_WIDTH-1:0]               m_axis_tdata
);

/* CONTROL LOGIC */

localparam STATE_WIDTH = 2;
localparam IDLE = 0;
localparam PARSE = 1;
localparam SEND_REMAIN = 2;

reg [STATE_WIDTH-1:0]   state, state_next;
reg [CLK_CNT_WIDTH-1:0] clk_cnt, clk_cnt_next;

always @(posedge clk) begin
    if (rst) begin
        state <= IDLE;
        clk_cnt <= 0;
    end else begin
        state <= state_next;
        clk_cnt <= clk_cnt_next;
    end
end

reg                         mark_trigger;

always @(*) begin
    // Defaults
    state_next = state;
    clk_cnt_next = clk_cnt;
    mark_trigger = 1'b0;

    case(state)
        IDLE: begin
            clk_cnt_next = 0;
            if (s_axis_tvalid & s_axis_tready) begin
                clk_cnt_next = 1;
                state_next = PARSE;
            end
        end

        PARSE: begin
            clk_cnt_next = clk_cnt + 1;
            if (clk_cnt == CLK_CNT_MAX) begin
                state_next = SEND_REMAIN;
                if (|fifo_pkt_drop_cnt) begin
                    mark_trigger = 1'b1;
                end
            end
            if (s_axis_tlast) begin
                state_next = IDLE;
            end
        end

        SEND_REMAIN: begin
            if (s_axis_tlast) begin
                state_next = IDLE;
            end
        end

    endcase
end

/* PKT MARKER */

function [AXIS_DATA_WIDTH-1:0] reverse_bytes(input [AXIS_DATA_WIDTH-1:0] data);
    parameter BYTE_WIDTH = 8;
    parameter NUM_BYTES = AXIS_DATA_WIDTH / BYTE_WIDTH;
    integer i;
    begin
        for (i = 0; i < NUM_BYTES; i = i + 1) begin
            reverse_bytes[i*BYTE_WIDTH +: BYTE_WIDTH] = data[(NUM_BYTES-1-i)*BYTE_WIDTH +: BYTE_WIDTH];
        end
    end
endfunction

function [MRECN_CONG_SEV_WIDTH-1:0] congestion_severity(input [PKT_DROP_CNT_WIDTH-1:0] pkt_drop_cnt);
    parameter BIN_WIDTH = PKT_DROP_CNT_WIDTH/(2**MRECN_CONG_SEV_WIDTH);
    integer i;
    begin
        congestion_severity = 0;
        for (i = 0; i < 2**MRECN_CONG_SEV_WIDTH; i = i + 1) begin
            if (|pkt_drop_cnt[i*BIN_WIDTH +: BIN_WIDTH]) begin
                congestion_severity = i;
            end
        end
    end
endfunction

wire [MRECN_WIDTH-1:0] new_mrecn_field;
assign new_mrecn_field = {1'b1, {MRECN_RES_ID_WIDTH{1'b1}}, congestion_severity(fifo_pkt_drop_cnt)};

localparam REL_MRECN_OFFSET = MRECN_OFFSET - AXIS_DATA_WIDTH*CLK_CNT_MAX;

wire [AXIS_DATA_WIDTH-1:0]   reversed_tdata, marked_tdata;
assign reversed_tdata = reverse_bytes(s_axis_tdata);
assign marked_tdata = { reversed_tdata[AXIS_DATA_WIDTH-1 -: REL_MRECN_OFFSET], 
                        new_mrecn_field, 
                        reversed_tdata[AXIS_DATA_WIDTH-1-REL_MRECN_OFFSET-MRECN_WIDTH :0]};

// Drive AXIS Output
assign m_axis_tdata = mark_trigger ? reverse_bytes(marked_tdata) : s_axis_tdata;

endmodule