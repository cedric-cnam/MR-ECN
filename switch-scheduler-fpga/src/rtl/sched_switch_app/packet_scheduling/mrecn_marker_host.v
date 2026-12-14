
`timescale 1ns / 1ps

module mrecn_marker_host #
(
    // AXIS parameters
    parameter AXIS_DATA_WIDTH = 128,

    // MRECN Parameters
    parameter MRECN_OFFSET = 120+32,
    parameter MRECN_RES_ID_WIDTH = 2,
    parameter MRECN_CONG_SEV_WIDTH = 3,
    parameter MRECN_WIDTH = 1+MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH,

    // Structural Parameters
    parameter CLK_CNT_MAX = (MRECN_OFFSET/AXIS_DATA_WIDTH),
    parameter CLK_CNT_WIDTH = (CLK_CNT_MAX < 2) ? 1 : $clog2(CLK_CNT_MAX+1)
)
(
    input  wire                         clk,
    input  wire                         rst,

    // Control signals
    input  wire [MRECN_WIDTH-1:0]       ps_mrecn_field,
    input  wire                         ps_mrecn_trigger,

    // AXIS Signals
    input  wire [AXIS_DATA_WIDTH-1:0]   s_axis_tdata,
    input  wire                         s_axis_tvalid,
    input  wire                         s_axis_tready,
    input  wire                         s_axis_tlast,

    output wire [AXIS_DATA_WIDTH-1:0]   m_axis_tdata
);


/* ============================================================
 * CONTROL LOGIC
 * ============================================================ */

reg [CLK_CNT_WIDTH-1:0] clk_cnt;

reg [MRECN_WIDTH-1:0] mrecn_field_reg;
reg                   mrecn_trigger_reg;

wire axis_transfer = s_axis_tvalid && s_axis_tready;

// Counter and control registers
always @(posedge clk) begin
    if (rst) begin
        clk_cnt           <= 0;
        mrecn_field_reg   <= 0;
        mrecn_trigger_reg <= 0;
    end else if (axis_transfer) begin
        // Capture control information at packet start
        if (clk_cnt == 0) begin
            mrecn_field_reg   <= ps_mrecn_field;
            mrecn_trigger_reg <= ps_mrecn_trigger;
        end
        // Reset counter at packet boundary
        if (s_axis_tlast) begin
            clk_cnt <= 0;
        end else if (clk_cnt < CLK_CNT_MAX) begin
            clk_cnt <= clk_cnt + 1'b1;
        end
    end
end


/* ============================================================
 * PKT MARKER
 * ============================================================ */

// Byte reversal function
function [AXIS_DATA_WIDTH-1:0] reverse_bytes;
    input [AXIS_DATA_WIDTH-1:0] data;
    parameter BYTE_WIDTH = 8;
    parameter NUM_BYTES = AXIS_DATA_WIDTH / BYTE_WIDTH;

    integer i;
    begin
        for (i = 0; i < NUM_BYTES; i = i + 1) begin
            reverse_bytes[i*BYTE_WIDTH +: BYTE_WIDTH] = data[(NUM_BYTES-1-i)*BYTE_WIDTH +: BYTE_WIDTH];
        end
    end
endfunction


// Relative MRECN offset inside the AXIS beat
localparam REL_MRECN_OFFSET = MRECN_OFFSET - AXIS_DATA_WIDTH*CLK_CNT_MAX;

// Data processing wires
wire [AXIS_DATA_WIDTH-1:0] reversed_tdata;
wire [AXIS_DATA_WIDTH-1:0] marked_tdata;

wire [MRECN_CONG_SEV_WIDTH-1:0] new_cong_sev;
wire [MRECN_CONG_SEV_WIDTH-1:0] current_cong_sev;

// Reverse input data
assign reversed_tdata = reverse_bytes(s_axis_tdata);

// New congestion severity
assign new_cong_sev = mrecn_field_reg[MRECN_CONG_SEV_WIDTH-1:0];

// Existing congestion severity
assign current_cong_sev = reversed_tdata[ AXIS_DATA_WIDTH-REL_MRECN_OFFSET-MRECN_WIDTH    +: MRECN_CONG_SEV_WIDTH ];

// Insert MRECN field
assign marked_tdata = { reversed_tdata[ AXIS_DATA_WIDTH-1     -: REL_MRECN_OFFSET ],
                        mrecn_field_reg,
                        reversed_tdata[ AXIS_DATA_WIDTH-1-REL_MRECN_OFFSET-MRECN_WIDTH : 0] };

// Marker decision
reg mark_trigger;
always @(*) begin
    mark_trigger = 1'b0;
    if ( (clk_cnt == CLK_CNT_MAX) && mrecn_trigger_reg && (new_cong_sev > current_cong_sev) ) begin
        mark_trigger = 1'b1;
    end
end


// Drive AXIS Output
assign m_axis_tdata = mark_trigger ? reverse_bytes(marked_tdata) : s_axis_tdata;

endmodule
