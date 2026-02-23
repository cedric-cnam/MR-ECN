module tcam_management #(
    // TCAM parameters
    parameter TCAM_ADDR_WIDTH = 4,
    parameter TCAM_KEY_WIDTH = 4,
    parameter TCAM_DATA_WIDTH = 4,
    parameter MASK_DISABLE = 0,

    parameter N_RULE_MAX = 2**TCAM_ADDR_WIDTH,
    parameter DEPTH_N_RULE_MAX = $clog2(N_RULE_MAX),
    
    // Parser FSM states
    parameter PP_N_STATE = 7,
    parameter PP_STATE_WIDTH = $clog2(PP_N_STATE),

    parameter PP_IDLE                  = 0,
    parameter PP_PARSE_DATA            = 1,
    parameter PP_CONTROL               = 2,
    parameter PP_SEND_ANALYSED_DATA    = 3,
    parameter PP_SEND_REMAIN           = 4,
    parameter PP_DROP                  = 5,
    parameter PP_TCAM_BUSY             = 6,

    // tcam management fsm states
    parameter TM_N_STATE = 4,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE),

    // TCAM Manager parameters
    parameter TCAM_RULE_WIDTH = TCAM_ADDR_WIDTH+TCAM_KEY_WIDTH*2+TCAM_DATA_WIDTH,
    parameter FIFO_RULE_TCAM_DEPTH = DEPTH_N_RULE_MAX,
    parameter FIFO_RULE_TCAM_DATA_WIDTH = TCAM_RULE_WIDTH
)
(
    input wire clk,
    input wire rst,
    // TCAM signals
	output reg [TCAM_ADDR_WIDTH-1:0]    set_addr=0,
	output reg [TCAM_DATA_WIDTH-1:0]    set_data=0,
	output reg [TCAM_KEY_WIDTH-1:0]     set_key=0,
	output reg [TCAM_KEY_WIDTH-1:0]     set_xmask=0,
	output reg                          set_clr = 1'b0,
	output reg                          set_valid= 1'b0,
    
	output reg                          req_valid= 1'b0,
    input  wire                         res_valid,

    // AXIL control interface
    input wire load_enable,
    input wire def_enable,
    input wire rt_enable,
    input wire rd_enable,
    input wire [TCAM_RULE_WIDTH-1:0]    s_axis_tcam_fifo_tdata,

    output reg [TM_STATE_WIDTH-1:0]     tm_state  
);
	
    // FSM States
    localparam TM_IDLE        = 0;
    localparam TM_RT          = 1;
    localparam TM_DEF         = 2;
    localparam TM_READ        = 3;

	wire [TCAM_RULE_WIDTH-1:0]              m_axis_fifo_tcam_tdata;
	wire                                    m_axis_fifo_tcam_tvalid;
	wire                                    s_axis_fifo_tcam_tready;
    wire [FIFO_RULE_TCAM_DEPTH:0]           status_depth_fifo_tcam;

    reg [TM_STATE_WIDTH-1:0] tm_next_state;
    reg [DEPTH_N_RULE_MAX:0] count, next_count;

    reg s_axis_fifo_tcam_tvalid;
    reg m_axis_fifo_tcam_tready;

// Synchro Block
always @(posedge clk) begin
    if (rst) begin
        tm_state <= TM_DEF;
        count    <= 0;
    end else begin
        tm_state <= tm_next_state;
        count <= next_count;
    end
end

// Combinational Block
always @(*) begin
    //// Defaults
    // fsm signals
    tm_next_state = tm_state;
    next_count  = count;
    // tcam signals
    set_addr    = 0;
    set_data    = 0;
    set_key     = 0;
    set_xmask   = 0;
    set_clr     = 1'b0;
    set_valid   = 1'b0;
    req_valid   = 1'b0;
    // rules fifo signals
    s_axis_fifo_tcam_tvalid = 1'b0;
    m_axis_fifo_tcam_tready = 1'b0;

    case (tm_state)
        TM_IDLE: begin
            next_count = 0;
            if(load_enable == 1'b1) begin
                // Accept data into rule fifo
                s_axis_fifo_tcam_tvalid = 1'b1;
            end else if (rt_enable == 1'b1) begin
                tm_next_state = TM_RT;
            end else if (def_enable == 1'b1) begin
                tm_next_state = TM_DEF;
            end else if (rd_enable == 1'b1) begin
                tm_next_state = TM_READ;
            end
        end

        TM_RT: begin
            // Accept data from rule fifo
            m_axis_fifo_tcam_tready = 1'b1;
            // Set tcam entries accordingly
            set_addr   = m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-1                                                  -:TCAM_ADDR_WIDTH];
            set_data   = m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-1                                  -:TCAM_DATA_WIDTH];
            set_key    = m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-1                  -:TCAM_KEY_WIDTH];
            set_xmask  = MASK_DISABLE ? 0 : m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-TCAM_KEY_WIDTH-1   -:TCAM_KEY_WIDTH];
            // If rule fifo data is valid, validate tcam entries
            if (m_axis_fifo_tcam_tvalid==1'b1)begin
                set_valid = 1'b1;
            end
            // When rule fifo becomes empty, go back to IDLE
            if (status_depth_fifo_tcam == 0) begin
                tm_next_state = TM_IDLE;
            end
        end

        TM_DEF: begin
            // Empty data from rule fifo
            m_axis_fifo_tcam_tready = 1'b1;
            // Set default TCAM entries, spanning on all the addresses
            next_count  = count+1;
            set_addr    = count;
            set_clr     = 1'b1;
            set_valid   = 1'b1;
            // if count == 0, write catchall rule
            if (count == 0 & !MASK_DISABLE) begin
                set_clr     = 1'b0;
                set_xmask   = {TCAM_KEY_WIDTH{1'b1}};
                set_data    = 1;
            end
            // At the end, go back to IDLE
            if (count == N_RULE_MAX-1) begin
                tm_next_state = TM_IDLE;
            end
        end

        TM_READ: begin
            // Issue a TCAM Read
            req_valid = 1'b1;
            // When the result is ready, go back to IDLE
            if (res_valid) begin
                tm_next_state = TM_IDLE;
            end
        end
    endcase
end

axis_fifo #(
    .DEPTH(N_RULE_MAX),
    .DATA_WIDTH(FIFO_RULE_TCAM_DATA_WIDTH),
    .KEEP_ENABLE(0),
    .KEEP_WIDTH(1),
    .LAST_ENABLE(0),
    .ID_ENABLE(0),
    .ID_WIDTH(1),
    .DEST_ENABLE(0),
    .DEST_WIDTH(1),
    .USER_ENABLE(0),
    .USER_WIDTH(1),
    .RAM_PIPELINE(0),
    .OUTPUT_FIFO_ENABLE(0),
    .FRAME_FIFO(0),
    .USER_BAD_FRAME_VALUE(0),
    .USER_BAD_FRAME_MASK(0),
    .DROP_OVERSIZE_FRAME(0),
    .DROP_BAD_FRAME(0),
    .DROP_WHEN_FULL(0)
) fifo_rule_tcam (
    .clk(clk),
    .rst(rst),

    .s_axis_tdata(s_axis_tcam_fifo_tdata),

    .s_axis_tvalid(s_axis_fifo_tcam_tvalid),
    .s_axis_tready(s_axis_fifo_tcam_tready),

    .m_axis_tdata(m_axis_fifo_tcam_tdata),
    .m_axis_tvalid(m_axis_fifo_tcam_tvalid),
    .m_axis_tready(m_axis_fifo_tcam_tready),

    .status_depth(status_depth_fifo_tcam)
    
    //unused
    /*
    .s_axis_tkeep(0),
    .s_axis_tlast(0),
    .s_axis_tid(0),
    .s_axis_tdest(0),
    .s_axis_tuser(0),
    .m_axis_tkeep(),
    .m_axis_tlast(),
    .m_axis_tid(),
    .m_axis_tdest(),
    .m_axis_tuser(),
    .pause_req(0),
    .pause_ack(),
    .status_depth_commit(),
    .status_overflow(),
    .status_bad_frame(),
    .status_good_frame()
    */
);

endmodule
