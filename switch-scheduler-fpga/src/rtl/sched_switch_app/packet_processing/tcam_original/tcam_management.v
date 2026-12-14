module tcam_management #(
    parameter TCAM_ADDR_WIDTH = 4,
    parameter TCAM_KEY_WIDTH = 4,
    parameter TCAM_DATA_WIDTH = 4,
    parameter TCAM_MASK_DISABLE = 0,
    parameter TCAM_RAM_STYLE_DATA = "block",

    parameter N_RULE_MAX = 2**TCAM_ADDR_WIDTH,
    parameter DEPTH_N_RULE_MAX = $clog2(N_RULE_MAX),

    parameter AXIL_APP_CTRL_DATA_WIDTH=32,

    //BRAM default parameter
    parameter TCAM_RULE_WIDTH = TCAM_ADDR_WIDTH+TCAM_KEY_WIDTH*2+TCAM_DATA_WIDTH,
    parameter TCAM_N_RULE_INIT = 3,
    parameter TCAM_RULE_INIT_DEPTH = $clog2(TCAM_N_RULE_INIT) ,
    parameter TCAM_LOAD_COUNT_MAX = TCAM_RULE_WIDTH/AXIL_APP_CTRL_DATA_WIDTH,

    //FSM Packet Processing STATE
    parameter PP_N_STATE = 8,
    parameter PP_STATE_WIDTH = $clog2(PP_N_STATE),

    parameter PP_IDLE                  = 0,
    parameter PP_PARSE_DATA            = 1,
    parameter PP_CONTROL               = 2,
    parameter PP_SEND_ANALYSED_DATA    = 3,
    parameter PP_SEND_REMAIN           = 4,
    parameter PP_DROP                  = 5,
    parameter PP_TCAM_INIT             = 6,
    parameter PP_TCAM_RT               = 7,

    //FSM tcam management STATE
    parameter TM_N_STATE = 5,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE),

    parameter TM_IDLE        = 0,
    parameter TM_RT          = 1,
    parameter TM_DEF         = 2,
    parameter TM_FIFO_LOAD   = 3,
    parameter TM_CLEAR       = 4,

    //TCAM_FIFO_RT

    parameter FIFO_RULE_TCAM_DEPTH = DEPTH_N_RULE_MAX,
    parameter FIFO_RULE_TCAM_DATA_WIDTH = TCAM_RULE_WIDTH
)
(
    input wire clk,
    input wire rst,
    //TCAM
	output reg [TCAM_ADDR_WIDTH-1:0]set_addr=0,
	output reg [TCAM_DATA_WIDTH-1:0]set_data=0,
	output reg [TCAM_KEY_WIDTH-1:0]set_key=0,
	output reg [TCAM_KEY_WIDTH-1:0]set_xmask=0,
	output reg set_clr = 1'b0,
	output reg set_valid= 1'b0,

    input wire [PP_STATE_WIDTH-1:0] pp_state,

    //AXIL control
    input wire load_enable,
    input wire clear_enable,
    input wire def_enable,
    input wire rt_enable,
    input wire [TCAM_RULE_WIDTH-1:0] s_axis_tcam_fifo_tdata,

    output reg [TM_STATE_WIDTH-1:0]tm_state=TM_CLEAR   
);
	wire [TCAM_ADDR_WIDTH-1:0]tm_init_set_addr;
	wire [TCAM_DATA_WIDTH-1:0]tm_init_set_data;
	wire [TCAM_KEY_WIDTH-1:0]tm_init_set_key;
	wire [TCAM_KEY_WIDTH-1:0]tm_init_set_xmask;
	wire tm_init_set_clear;
	wire tm_init_set_valid;
	
	wire [TCAM_RULE_WIDTH-1:0] m_axis_fifo_tcam_tdata;
	wire m_axis_fifo_tcam_tvalid;
	wire s_axis_fifo_tcam_tready;

    reg [TM_STATE_WIDTH-1:0]tm_next_state = TM_CLEAR;
    reg [DEPTH_N_RULE_MAX:0] count, next_count = 0;

    reg s_axis_fifo_tcam_tvalid=0;
    reg m_axis_fifo_tcam_tready=0;

    reg def_launch, def_launch_next;

//Synchro Block
always @(posedge clk) begin
    if (rst) begin
        tm_state <= TM_CLEAR;
        def_launch <= 1'b1;
    end else begin
        tm_state <= tm_next_state;
        count <= next_count;
        def_launch <= def_launch_next;
    end
end

//Next State Logic Block
always @(*) begin
    def_launch_next = def_launch;

    case (tm_state)
    TM_IDLE: begin
        if (rt_enable == 1'b1) begin
            tm_next_state <= TM_RT;
        end else if(load_enable == 1'b1) begin
            tm_next_state <= TM_FIFO_LOAD;
        end else if (clear_enable == 1'b1) begin
            tm_next_state <= TM_CLEAR;
        end else if (def_enable == 1'b1) begin
            tm_next_state <= TM_CLEAR;
            def_launch_next = 1'b1;
        end else begin
            tm_next_state <= TM_IDLE;
        end
    end

    TM_DEF: begin
        def_launch_next = 1'b0;
        if (end_init_tcam) begin
            tm_next_state <= TM_IDLE;
        end else begin
            tm_next_state <= TM_DEF;
        end
    end

    TM_FIFO_LOAD:begin
        if (load_enable==1'b1) begin
            tm_next_state <= TM_FIFO_LOAD;
        end else begin
            tm_next_state <= TM_IDLE;
        end
    end

    TM_RT: begin
        if (status_depth_fifo_tcam==0 && rt_enable==1'b0) begin
            tm_next_state <= TM_IDLE;
        end else begin
            tm_next_state <= TM_RT;
        end

    end


    TM_CLEAR: begin
        if (count == N_RULE_MAX) begin
            if (def_launch == 1'b1) begin
                tm_next_state <= TM_DEF;
            end else if(clear_enable == 1'b0) begin
                tm_next_state <= TM_IDLE;
            end else begin
                tm_next_state <= TM_CLEAR;
            end
        end else begin
            tm_next_state <= TM_CLEAR;
        end
    end
    default: begin
        tm_next_state <= TM_IDLE;
    end
    endcase
end

//Output Logic Block
always @(*) begin

    case (tm_state)
    TM_IDLE: begin
        next_count <= 0;

        set_addr <= 0;
        set_data <= 0;
        set_key <= 0;
        set_xmask <= 0;
        set_clr <= 0;
        set_valid <= 0;

        s_axis_fifo_tcam_tvalid <= 1'b0;
        m_axis_fifo_tcam_tready <= 1'b0;
    end

    TM_FIFO_LOAD:begin
        set_addr <= 0;
        set_data <= 0;
        set_key <= 0;
        set_xmask <= 0;
        set_clr <= 0;
        set_valid <= 0;

        if (count==0) begin
            s_axis_fifo_tcam_tvalid <= 1'b1;
            next_count<=count+1;
        end
        else begin
            s_axis_fifo_tcam_tvalid <= 1'b0;
            next_count<=count;
        end
        m_axis_fifo_tcam_tready <= 1'b0;
    end

    TM_RT: begin
        set_addr   <= m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-1                                                  -:TCAM_ADDR_WIDTH];
	    set_data   <= m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-1                                  -:TCAM_DATA_WIDTH];
	    set_key    <= m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-1                  -:TCAM_KEY_WIDTH];
	    set_xmask  <= m_axis_fifo_tcam_tdata[TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-TCAM_KEY_WIDTH-1   -:TCAM_KEY_WIDTH];
	    set_clr <= 0;

        if (m_axis_fifo_tcam_tvalid==1'b1)begin
	        set_valid <= 1'b1;
        end else begin
            set_valid <= 1'b0;
        end

        s_axis_fifo_tcam_tvalid <= 1'b0;
        m_axis_fifo_tcam_tready <= 1'b1;
    end

    TM_DEF: begin
        set_addr <= tm_init_set_addr;
	    set_data <= tm_init_set_data;
	    set_key <= tm_init_set_key;
	    set_xmask <= tm_init_set_xmask;
	    set_clr <= 0;
	    set_valid <= tm_init_set_valid;

        s_axis_fifo_tcam_tvalid <= 1'b0;
        m_axis_fifo_tcam_tready <= 1'b0;
    end

    TM_CLEAR: begin
        set_addr <= count;
        set_data <= 0;
        set_key <= 0;
        set_xmask <= 0;
        set_clr <= 1;
        set_valid <= 1;

        s_axis_fifo_tcam_tvalid <= 1'b0;
        m_axis_fifo_tcam_tready <= 1'b0;
        if (count==N_RULE_MAX) begin
            next_count<=count;
        end else begin
            next_count<=count+1;
        end
    end
    default:begin
        set_addr <= 0;
        set_data <= 0;
        set_key <= 0;
        set_xmask <= 0;
        set_clr <= 0;
        set_valid <= 0;
    
        s_axis_fifo_tcam_tvalid <= 1'b0;
        m_axis_fifo_tcam_tready <= 1'b0;
    end
    endcase
end

init_rst_tcam #(
    .TCAM_ADDR_WIDTH (TCAM_ADDR_WIDTH),
	.TCAM_KEY_WIDTH (TCAM_KEY_WIDTH),
	.TCAM_DATA_WIDTH (TCAM_DATA_WIDTH),
	.TCAM_MASK_DISABLE (TCAM_MASK_DISABLE),
	.TCAM_RAM_STYLE_DATA (TCAM_RAM_STYLE_DATA),

    .TCAM_RULE_WIDTH(TCAM_RULE_WIDTH),
    .TCAM_N_RULE_INIT(TCAM_N_RULE_INIT),
    .TCAM_RULE_INIT_DEPTH(TCAM_RULE_INIT_DEPTH)
)
init_rst_tcam(
    .clk(clk),
    .rst(rst),

    .init_set_addr(tm_init_set_addr),
	.init_set_data(tm_init_set_data),
	.init_set_key(tm_init_set_key),
	.init_set_xmask(tm_init_set_xmask),
    .init_set_clear(tm_init_set_clear),
	.init_set_valid(tm_init_set_valid),

    .end_init_tcam(end_init_tcam),

    .tm_state(tm_state)
);

wire [$clog2(FIFO_RULE_TCAM_DEPTH):0] status_depth_fifo_tcam;

axis_fifo #(
    .DEPTH(FIFO_RULE_TCAM_DEPTH),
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
