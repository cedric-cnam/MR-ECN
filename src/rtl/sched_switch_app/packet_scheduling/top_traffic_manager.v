module top_traffic_manager #(
    // AXIS Interface config parameters
    parameter PORT_COUNT_S= 3,
    parameter PORT_COUNT_M = 1,

    parameter AXIS_DATA_WIDTH = 64,
    parameter AXIS_KEEP_WIDTH = AXIS_DATA_WIDTH/8,
    parameter AXIS_ID_ENABLE = 0,
    parameter AXIS_ID_WIDTH = 8,

    parameter AXIS_USER_WIDTH = 2*8,

    //////////packet_scheduling//////////
    parameter PIEO_ENABLE = 1,
    parameter SHARED_MEM_EN = 1,

    // metadata parameters
    parameter PKT_LEN_WIDTH = 2*8,

    // FIFO parameters
    parameter FIFO_DEPTH = 4096*256,
    parameter FIFO_STATUS_WIDTH = $clog2(FIFO_DEPTH)+1,
    parameter N_FIFO_PER_PORT = 3,
    parameter ARRAY_FIFO_UPSCALE = 2**2,
    parameter FIFO_SEL_WIDTH = $clog2(N_FIFO_PER_PORT),
    parameter NUM_FIFO = PORT_COUNT_S*N_FIFO_PER_PORT,
    parameter SEL_WIDTH = $clog2(NUM_FIFO),

    // Parameter Store parameters
    parameter PARAM_SEL_WIDTH = 3,
    parameter PARAM_DATA_WIDTH = 16,
    parameter PRIO_WIDTH = 3,
    parameter MRECN_WIDTH = 1+MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH,

    // MRECN paramaters
    parameter MRECN_RES_ID_WIDTH = 2,
    parameter MRECN_CONG_SEV_WIDTH = 3,
    parameter PKT_DROP_CNT_WIDTH = 32,

    parameter IDLE_TIME_CNT_WDTH = 16

)
(
    input wire clk,
    input wire rst,

    // AXI Lite Control
    input wire                          axil_ps_write_enable,
    input wire [SEL_WIDTH-1:0]          axil_ps_fifo_select,
    input wire [PARAM_SEL_WIDTH-1:0]    axil_ps_param_select,
    input wire [PARAM_DATA_WIDTH-1:0]   axil_ps_wr_data,

    input wire [PKT_LEN_WIDTH-1:0]      sched_max_rate,

    output wire [NUM_FIFO-1:0]                                          axil_mrecn_mrce,
    output wire [NUM_FIFO*MRECN_RES_ID_WIDTH-1:0]                       axil_mrecn_res_id,
    output wire [NUM_FIFO*MRECN_CONG_SEV_WIDTH-1:0]                     axil_mrecn_cong_sev,
    output wire [PRIO_WIDTH+1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1:0]      axil_ps_out,
    output wire [NUM_FIFO*PKT_DROP_CNT_WIDTH-1:0]                       axil_pkt_drop_cnt,

    // MRECN Interface
    input wire [PORT_COUNT_S-1:0]                        mrecn_mrce,
    input wire [PORT_COUNT_S*MRECN_RES_ID_WIDTH-1:0]     mrecn_res_id,
    input wire [PORT_COUNT_S*MRECN_CONG_SEV_WIDTH-1:0]   mrecn_cong_sev,
 
    // AXI Stream input
    input wire  [PORT_COUNT_S*AXIS_DATA_WIDTH-1:0]     s_axis_traffic_manager_tdata,
    input wire  [PORT_COUNT_S*AXIS_USER_WIDTH-1:0]     s_axis_traffic_manager_tuser,
    input wire  [PORT_COUNT_S*AXIS_KEEP_WIDTH-1:0]     s_axis_traffic_manager_tkeep,
    input wire  [PORT_COUNT_S-1:0]                     s_axis_traffic_manager_tvalid,
    output wire [PORT_COUNT_S-1:0]                     s_axis_traffic_manager_tready,
    input wire  [PORT_COUNT_S-1:0]                     s_axis_traffic_manager_tlast,
    input wire  [PORT_COUNT_S*AXIS_ID_WIDTH-1:0]       s_axis_traffic_manager_tid,
    input wire  [PORT_COUNT_S*FIFO_SEL_WIDTH-1:0]      s_axis_traffic_manager_tdest,

    // AXI Stream output
    output wire [AXIS_DATA_WIDTH*PORT_COUNT_M-1:0]     m_axis_traffic_manager_tdata,
    output wire [AXIS_KEEP_WIDTH*PORT_COUNT_M-1:0]     m_axis_traffic_manager_tkeep,
    output wire [PORT_COUNT_M-1:0]                     m_axis_traffic_manager_tvalid,
    input  wire [PORT_COUNT_M-1:0]                     m_axis_traffic_manager_tready,
    output wire [PORT_COUNT_M-1:0]                     m_axis_traffic_manager_tlast,
    output wire [PORT_COUNT_M*AXIS_ID_WIDTH-1:0]       m_axis_traffic_manager_tid
);

// Demux - FIFO signals
wire [NUM_FIFO*AXIS_DATA_WIDTH-1:0]    w_axis_demux_fifo_tdata;
wire [NUM_FIFO*AXIS_USER_WIDTH-1:0]    w_axis_demux_fifo_tuser;
wire [NUM_FIFO*AXIS_KEEP_WIDTH-1:0]    w_axis_demux_fifo_tkeep;
wire [NUM_FIFO-1:0]                    w_axis_demux_fifo_tvalid;
wire [NUM_FIFO-1:0]                    w_axis_demux_fifo_tready;
wire [NUM_FIFO-1:0]                    w_axis_demux_fifo_tlast;
wire [NUM_FIFO*AXIS_ID_WIDTH-1:0]      w_axis_demux_fifo_tid;


// FIFO output signals
wire [NUM_FIFO*AXIS_DATA_WIDTH-1:0]    w_axis_fifo_tdata;
wire [NUM_FIFO*AXIS_USER_WIDTH-1:0]    w_axis_fifo_tuser;
wire [NUM_FIFO*AXIS_KEEP_WIDTH-1:0]    w_axis_fifo_tkeep;
wire [NUM_FIFO-1:0]                    w_axis_fifo_tvalid;
wire [NUM_FIFO-1:0]                    w_axis_fifo_tready;
wire [NUM_FIFO-1:0]                    w_axis_fifo_tlast;
wire [NUM_FIFO*AXIS_ID_WIDTH-1:0]      w_axis_fifo_tid;
wire [NUM_FIFO*FIFO_STATUS_WIDTH-1:0]  w_fifo_status_depth;
wire [NUM_FIFO-1:0]                    w_fifo_status_overflow;

genvar i,j;
generate
    if (SHARED_MEM_EN) begin : SHARED_MEM_FIFO
        for (i = 0; i < PORT_COUNT_S; i = i + 1) begin : gen_shared_memory_fifo
            shared_mem_fifo #(
                .NUM_SLICES(N_FIFO_PER_PORT),
                .ARRAY_FIFO_UPSCALE(ARRAY_FIFO_UPSCALE),
                .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
                .AXIS_ID_ENABLE(AXIS_ID_ENABLE),
                .AXIS_ID_WIDTH(AXIS_ID_WIDTH),
                .AXIS_USER_WIDTH(AXIS_USER_WIDTH),
                .AXIS_DEST_WIDTH(FIFO_SEL_WIDTH)
            ) shared_memory_fifo_inst (
                .clk(clk),
                .rst(rst),
                // input
                .s_axis_tdata(      s_axis_traffic_manager_tdata    [AXIS_DATA_WIDTH*(1+i)-1    -:  AXIS_DATA_WIDTH]  ),
                .s_axis_tuser(      s_axis_traffic_manager_tuser    [AXIS_USER_WIDTH*(1+i)-1    -:  AXIS_USER_WIDTH]  ),
                .s_axis_tkeep(      s_axis_traffic_manager_tkeep    [AXIS_KEEP_WIDTH*(1+i)-1    -:  AXIS_KEEP_WIDTH]  ),
                .s_axis_tvalid(     s_axis_traffic_manager_tvalid   [i]  ),
                .s_axis_tready(     s_axis_traffic_manager_tready   [i]  ),
                .s_axis_tlast(      s_axis_traffic_manager_tlast    [i]  ),
                .s_axis_tid(        s_axis_traffic_manager_tid      [AXIS_ID_WIDTH*(1+i)-1      -:  AXIS_ID_WIDTH]  ),
                .s_axis_tdest(      s_axis_traffic_manager_tdest    [FIFO_SEL_WIDTH*(1+i)-1     -:  FIFO_SEL_WIDTH]  ),
                // output
                .m_axis_tdata(      w_axis_fifo_tdata               [N_FIFO_PER_PORT*AXIS_DATA_WIDTH*(1+i)-1 -: N_FIFO_PER_PORT*AXIS_DATA_WIDTH] ),
                .m_axis_tuser(      w_axis_fifo_tuser               [N_FIFO_PER_PORT*AXIS_USER_WIDTH*(1+i)-1 -: N_FIFO_PER_PORT*AXIS_USER_WIDTH] ),
                .m_axis_tkeep(      w_axis_fifo_tkeep               [N_FIFO_PER_PORT*AXIS_KEEP_WIDTH*(1+i)-1 -: N_FIFO_PER_PORT*AXIS_KEEP_WIDTH] ),
                .m_axis_tvalid(     w_axis_fifo_tvalid              [N_FIFO_PER_PORT*(1+i)-1 -: N_FIFO_PER_PORT]   ),
                .m_axis_tready(     w_axis_fifo_tready              [N_FIFO_PER_PORT*(1+i)-1 -: N_FIFO_PER_PORT]   ),
                .m_axis_tlast(      w_axis_fifo_tlast               [N_FIFO_PER_PORT*(1+i)-1 -: N_FIFO_PER_PORT]   ),
                .m_axis_tid(        w_axis_fifo_tid                 [N_FIFO_PER_PORT*AXIS_ID_WIDTH*(1+i)-1 -: N_FIFO_PER_PORT*AXIS_ID_WIDTH] )
            );
        end
    end else begin : STATIC_FIFO
        for (i = 0; i < PORT_COUNT_S; i = i + 1) begin : gen_demux
            axis_demux #(
                .M_COUNT(N_FIFO_PER_PORT),
                .DATA_WIDTH(AXIS_DATA_WIDTH),
                .ID_ENABLE(AXIS_ID_ENABLE),
                .ID_WIDTH(AXIS_ID_WIDTH),
                .S_DEST_WIDTH(FIFO_SEL_WIDTH),
                .USER_WIDTH(AXIS_USER_WIDTH),
                .DEST_ENABLE(1),
                .TDEST_ROUTE(1)
            ) port_fifo_demux (
                .clk(clk),
                .rst(rst),
                // AXI input
                .s_axis_tdata(s_axis_traffic_manager_tdata[AXIS_DATA_WIDTH+AXIS_DATA_WIDTH*i-1-:AXIS_DATA_WIDTH]),
                .s_axis_tuser(s_axis_traffic_manager_tuser[AXIS_USER_WIDTH+AXIS_USER_WIDTH*i-1-:AXIS_USER_WIDTH]),
                .s_axis_tkeep(s_axis_traffic_manager_tkeep[AXIS_KEEP_WIDTH+AXIS_KEEP_WIDTH*i-1-:AXIS_KEEP_WIDTH]),
                .s_axis_tvalid(s_axis_traffic_manager_tvalid[i]),
                .s_axis_tready(s_axis_traffic_manager_tready[i]),
                .s_axis_tlast(s_axis_traffic_manager_tlast[i]),
                .s_axis_tid(s_axis_traffic_manager_tid[AXIS_ID_WIDTH*(1+i)-1-:AXIS_ID_WIDTH]),
                .s_axis_tdest(s_axis_traffic_manager_tdest[FIFO_SEL_WIDTH+FIFO_SEL_WIDTH*i-1-:FIFO_SEL_WIDTH]),
                // AXI output
                .m_axis_tdata(w_axis_demux_fifo_tdata[(N_FIFO_PER_PORT*AXIS_DATA_WIDTH)+(N_FIFO_PER_PORT*AXIS_DATA_WIDTH)*i-1-:(N_FIFO_PER_PORT*AXIS_DATA_WIDTH)]),
                .m_axis_tuser(w_axis_demux_fifo_tuser[(N_FIFO_PER_PORT*AXIS_USER_WIDTH)+(N_FIFO_PER_PORT*AXIS_USER_WIDTH)*i-1-:(N_FIFO_PER_PORT*AXIS_USER_WIDTH)]),
                .m_axis_tkeep(w_axis_demux_fifo_tkeep[(N_FIFO_PER_PORT*AXIS_KEEP_WIDTH)+(N_FIFO_PER_PORT*AXIS_KEEP_WIDTH)*i-1-:(N_FIFO_PER_PORT*AXIS_KEEP_WIDTH)]),
                .m_axis_tvalid(w_axis_demux_fifo_tvalid[N_FIFO_PER_PORT+N_FIFO_PER_PORT*i-1-:N_FIFO_PER_PORT]),
                .m_axis_tready(w_axis_demux_fifo_tready[N_FIFO_PER_PORT+N_FIFO_PER_PORT*i-1-:N_FIFO_PER_PORT]),
                .m_axis_tlast(w_axis_demux_fifo_tlast[N_FIFO_PER_PORT+N_FIFO_PER_PORT*i-1-:N_FIFO_PER_PORT]),
                .m_axis_tid(w_axis_demux_fifo_tid[N_FIFO_PER_PORT*AXIS_ID_WIDTH*(1+i)-1 -: N_FIFO_PER_PORT*AXIS_ID_WIDTH]),
                // Control
                .enable(1'b1)
            );
            
            for (j = 0; j < N_FIFO_PER_PORT; j = j + 1) begin : gen_fifo
                
                axis_fifo #(
                    .DEPTH(FIFO_DEPTH),
                    .DATA_WIDTH(AXIS_DATA_WIDTH),
                    .USER_WIDTH(AXIS_USER_WIDTH),
                    .ID_ENABLE(AXIS_ID_ENABLE),
                    .ID_WIDTH(AXIS_ID_WIDTH),
                    .OUTPUT_FIFO_ENABLE(1),
                    .FRAME_FIFO(1),
                    .DROP_WHEN_FULL(1)
                ) fifo_inst (
                    .clk(clk),
                    .rst(rst),

                    .s_axis_tdata(w_axis_demux_fifo_tdata[(AXIS_DATA_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_DATA_WIDTH)-1 -: AXIS_DATA_WIDTH]),
                    .s_axis_tuser(w_axis_demux_fifo_tuser[(AXIS_USER_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_USER_WIDTH)-1 -: AXIS_USER_WIDTH]),
                    .s_axis_tkeep(w_axis_demux_fifo_tkeep[(AXIS_KEEP_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_KEEP_WIDTH)-1 -: AXIS_KEEP_WIDTH]),
                    .s_axis_tvalid(w_axis_demux_fifo_tvalid[(N_FIFO_PER_PORT*i+j)]),
                    .s_axis_tready(w_axis_demux_fifo_tready[(N_FIFO_PER_PORT*i+j)]),
                    .s_axis_tlast(w_axis_demux_fifo_tlast[(N_FIFO_PER_PORT*i+j)]),
                    .s_axis_tid(w_axis_demux_fifo_tid[(AXIS_ID_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_ID_WIDTH)-1 -: AXIS_ID_WIDTH]),
                    
                    .m_axis_tdata(w_axis_fifo_tdata[(AXIS_DATA_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_DATA_WIDTH)-1 -: AXIS_DATA_WIDTH]),
                    .m_axis_tuser(w_axis_fifo_tuser[(AXIS_USER_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_USER_WIDTH)-1 -: AXIS_USER_WIDTH]),
                    .m_axis_tkeep(w_axis_fifo_tkeep[(AXIS_KEEP_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_KEEP_WIDTH)-1 -: AXIS_KEEP_WIDTH]),
                    .m_axis_tvalid(w_axis_fifo_tvalid[(N_FIFO_PER_PORT*i+j)]),
                    .m_axis_tready(w_axis_fifo_tready[(N_FIFO_PER_PORT*i+j)]),
                    .m_axis_tlast(w_axis_fifo_tlast[(N_FIFO_PER_PORT*i+j)]),
                    .m_axis_tid(w_axis_fifo_tid[(AXIS_ID_WIDTH+(N_FIFO_PER_PORT*i+j)*AXIS_ID_WIDTH)-1 -: AXIS_ID_WIDTH]),

                    .status_depth(w_fifo_status_depth[(FIFO_STATUS_WIDTH+(N_FIFO_PER_PORT*i+j)*FIFO_STATUS_WIDTH)-1 -: FIFO_STATUS_WIDTH]),
                    .status_overflow(w_fifo_status_overflow[(N_FIFO_PER_PORT*i+j)])
                );
            end
        end
    end
endgenerate

// Scheduling Parameter Store
localparam TOKEN_BUCKET_SCALE = 6;

wire [NUM_FIFO*PRIO_WIDTH-1:0]       ps_fifo_priority_out;
wire [NUM_FIFO-1:0]                  ps_fifo_enable_shaping_out;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]    ps_fifo_max_rate_out;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]    ps_fifo_drr_quantum_out;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]    ps_fifo_starvation_timeout_out;
wire [NUM_FIFO*(MRECN_WIDTH+1)-1:0]  ps_fifo_mrecn_field_out;

parameter_store #(
    .PORT_COUNT_S(PORT_COUNT_S),
    .N_FIFO_PER_PORT(N_FIFO_PER_PORT),
    .PKT_DROP_CNT_WIDTH(PKT_DROP_CNT_WIDTH),
    // AXIL interface params
    .PARAM_SEL_WIDTH(PARAM_SEL_WIDTH),
    .PARAM_DATA_WIDTH(PARAM_DATA_WIDTH),
    .PRIO_WIDTH(PRIO_WIDTH),
    // MRECN params
    .MRECN_RES_ID_WIDTH(MRECN_RES_ID_WIDTH),
    .MRECN_CONG_SEV_WIDTH(MRECN_CONG_SEV_WIDTH)
) parameter_store_inst(
    .clk(clk),
    .rst(rst),
    .fifo_status_overflow(w_fifo_status_overflow),
    // AXI Lite Control
    .axil_ps_write_enable(axil_ps_write_enable),
    .axil_ps_fifo_select(axil_ps_fifo_select),
    .axil_ps_param_select(axil_ps_param_select),
    .axil_ps_wr_data(axil_ps_wr_data),
    .axil_mrecn_mrce(axil_mrecn_mrce),
    .axil_mrecn_res_id(axil_mrecn_res_id),
    .axil_mrecn_cong_sev(axil_mrecn_cong_sev),
    .axil_ps_out(axil_ps_out),
    .axil_pkt_drop_cnt(axil_pkt_drop_cnt),
    // MRECN Interface
    .mrecn_mrce(mrecn_mrce),
    .mrecn_res_id(mrecn_res_id),
    .mrecn_cong_sev(mrecn_cong_sev),
    .mrecn_fifo_select(s_axis_traffic_manager_tdest),
    // PS Output
    .ps_fifo_priority_out(ps_fifo_priority_out),
    .ps_fifo_enable_shaping_out(ps_fifo_enable_shaping_out),
    .ps_fifo_max_rate_out(ps_fifo_max_rate_out),
    .ps_fifo_drr_quantum_out(ps_fifo_drr_quantum_out),
    .ps_fifo_starvation_timeout_out(ps_fifo_starvation_timeout_out),
    .ps_fifo_mrecn_field_out(ps_fifo_mrecn_field_out)
);

// MRECN Marker signal
wire [PORT_COUNT_M*AXIS_DATA_WIDTH-1:0]  w_axis_mrecn_marker_tdata;

// Mux signals
localparam INPUTS_PER_PORT = N_FIFO_PER_PORT / PORT_COUNT_M;
localparam INPUTS_PER_MUX = INPUTS_PER_PORT * PORT_COUNT_S;
localparam MUX_SEL = $clog2(INPUTS_PER_MUX);

wire [PORT_COUNT_M-1:0]                w_mux_en;
wire [PORT_COUNT_M*MUX_SEL - 1:0]      w_mux_select;

wire [PORT_COUNT_M*AXIS_DATA_WIDTH-1:0]  w_axis_mux_tdata;
wire [PORT_COUNT_M*AXIS_KEEP_WIDTH-1:0]  w_axis_mux_tkeep;
wire [PORT_COUNT_M-1:0]                  w_axis_mux_tvalid;
wire [PORT_COUNT_M-1:0]                  w_axis_mux_tready;
wire [PORT_COUNT_M-1:0]                  w_axis_mux_tlast;
wire [PORT_COUNT_M*AXIS_ID_WIDTH-1:0]    w_axis_mux_tid;

wire [NUM_FIFO*AXIS_DATA_WIDTH-1:0]       mux_inputs_tdata;
wire [NUM_FIFO*AXIS_USER_WIDTH-1:0]       mux_inputs_tuser;
wire [NUM_FIFO*AXIS_KEEP_WIDTH-1:0]       mux_inputs_tkeep;
wire [NUM_FIFO-1:0]                       mux_inputs_tvalid;
wire [NUM_FIFO-1:0]                       mux_inputs_tready;
wire [NUM_FIFO-1:0]                       mux_inputs_tlast;
wire [NUM_FIFO*AXIS_ID_WIDTH-1:0]         mux_inputs_tid;

wire [NUM_FIFO*PRIO_WIDTH-1:0]            sched_fifo_priority;
wire [NUM_FIFO-1:0]                       sched_fifo_enable_shaping;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]         sched_fifo_max_rate;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]         sched_fifo_drr_quantum;
wire [NUM_FIFO*PKT_LEN_WIDTH-1:0]         sched_fifo_starvation_timeout;

genvar mux, port, idx;
generate
    if (1) begin : cross_signals
        for (mux = 0; mux < PORT_COUNT_M; mux = mux + 1) begin
            for (port = 0; port < PORT_COUNT_S; port = port + 1) begin
                for (idx = 0; idx < INPUTS_PER_PORT; idx = idx + 1) begin
                    localparam fifo_index = port * N_FIFO_PER_PORT + mux * INPUTS_PER_PORT + idx;

                    localparam data_lsb = fifo_index * AXIS_DATA_WIDTH;
                    localparam data_msb = data_lsb + AXIS_DATA_WIDTH - 1;
                    localparam user_lsb = fifo_index * AXIS_USER_WIDTH;
                    localparam user_msb = user_lsb + AXIS_USER_WIDTH - 1;
                    localparam keep_lsb = fifo_index * AXIS_KEEP_WIDTH;
                    localparam keep_msb = keep_lsb + AXIS_KEEP_WIDTH - 1;
                    localparam tid_lsb  = fifo_index * AXIS_ID_WIDTH;
                    localparam tid_msb  = tid_lsb + AXIS_ID_WIDTH - 1;

                    localparam prio_lsb = fifo_index * PRIO_WIDTH;
                    localparam prio_msb = prio_lsb + PRIO_WIDTH - 1;
                    localparam drr_lsb  = fifo_index * PKT_LEN_WIDTH;
                    localparam drr_msb  = drr_lsb + PKT_LEN_WIDTH - 1;

                    localparam mux_input_index = mux * INPUTS_PER_MUX + port * INPUTS_PER_PORT + idx;

                    localparam mux_data_lsb = mux_input_index * AXIS_DATA_WIDTH;
                    localparam mux_data_msb = mux_data_lsb + AXIS_DATA_WIDTH - 1;
                    localparam mux_user_lsb = mux_input_index * AXIS_USER_WIDTH;
                    localparam mux_user_msb = mux_user_lsb + AXIS_USER_WIDTH - 1;
                    localparam mux_keep_lsb = mux_input_index * AXIS_KEEP_WIDTH;
                    localparam mux_keep_msb = mux_keep_lsb + AXIS_KEEP_WIDTH - 1;
                    localparam mux_tid_lsb  = mux_input_index * AXIS_ID_WIDTH;
                    localparam mux_tid_msb  = mux_tid_lsb + AXIS_ID_WIDTH - 1;

                    localparam sched_prio_lsb  = mux_input_index * PRIO_WIDTH;
                    localparam sched_prio_msb  = sched_prio_lsb + PRIO_WIDTH - 1;
                    localparam sched_drr_lsb  = mux_input_index * PKT_LEN_WIDTH;
                    localparam sched_drr_msb  = sched_drr_lsb + PKT_LEN_WIDTH - 1;

                    assign mux_inputs_tdata[mux_data_msb:mux_data_lsb] = w_axis_fifo_tdata[data_msb:data_lsb];
                    assign mux_inputs_tuser[mux_user_msb:mux_user_lsb] = w_axis_fifo_tuser[user_msb:user_lsb];
                    assign mux_inputs_tkeep[mux_keep_msb:mux_keep_lsb] = w_axis_fifo_tkeep[keep_msb:keep_lsb];
                    assign mux_inputs_tid[mux_tid_msb:mux_tid_lsb]     = w_axis_fifo_tid[tid_msb:tid_lsb];
                    assign mux_inputs_tvalid[mux_input_index]          = w_axis_fifo_tvalid[fifo_index];
                    assign w_axis_fifo_tready[fifo_index]              = mux_inputs_tready[mux_input_index];
                    assign mux_inputs_tlast[mux_input_index]           = w_axis_fifo_tlast[fifo_index];

                    assign sched_fifo_priority[sched_prio_msb:sched_prio_lsb]           = ps_fifo_priority_out[prio_msb:prio_lsb];
                    assign sched_fifo_enable_shaping[mux_input_index]                   = ps_fifo_enable_shaping_out[fifo_index];
                    assign sched_fifo_max_rate[sched_drr_msb:sched_drr_lsb]             = ps_fifo_max_rate_out[drr_msb:drr_lsb];
                    assign sched_fifo_drr_quantum[sched_drr_msb:sched_drr_lsb]          = ps_fifo_drr_quantum_out[drr_msb:drr_lsb];
                    assign sched_fifo_starvation_timeout[sched_drr_msb:sched_drr_lsb]   = ps_fifo_starvation_timeout_out[drr_msb:drr_lsb];
                end
            end
        end
    end
endgenerate

// DETECT END OF PACKET
wire [NUM_FIFO-1:0] pe_tlast;
assign pe_tlast = mux_inputs_tlast & mux_inputs_tready & mux_inputs_tvalid;

// Pipeline Register signals
wire [PORT_COUNT_M*AXIS_DATA_WIDTH-1:0]  w_axis_pipeline_0_reg_tdata,     w_axis_pipeline_1_reg_tdata;
wire [PORT_COUNT_M*AXIS_KEEP_WIDTH-1:0]  w_axis_pipeline_0_reg_tkeep,     w_axis_pipeline_1_reg_tkeep;
wire [PORT_COUNT_M-1:0]                  w_axis_pipeline_0_reg_tvalid,    w_axis_pipeline_1_reg_tvalid;
wire [PORT_COUNT_M-1:0]                  w_axis_pipeline_0_reg_tready,    w_axis_pipeline_1_reg_tready;
wire [PORT_COUNT_M-1:0]                  w_axis_pipeline_0_reg_tlast,     w_axis_pipeline_1_reg_tlast;
wire [PORT_COUNT_M*AXIS_ID_WIDTH-1:0]    w_axis_pipeline_0_reg_tid,       w_axis_pipeline_1_reg_tid;

// Traffic Manager
generate
    for (i = 0; i < PORT_COUNT_M; i = i + 1) begin : TRAFFIC_MANAGER
        // MUX
        axis_mux  #(
            // Number of AXI stream inputs
            .S_COUNT(INPUTS_PER_MUX),
            // Width of AXI stream interfaces in bits
            .DATA_WIDTH(AXIS_DATA_WIDTH),
            .ID_ENABLE(AXIS_ID_ENABLE),
            .ID_WIDTH(AXIS_ID_WIDTH),
            .USER_ENABLE(0)
        ) axis_mux_inst(
            .clk(clk),
            .rst(rst),

            .s_axis_tdata(  mux_inputs_tdata    [AXIS_DATA_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  AXIS_DATA_WIDTH*INPUTS_PER_MUX]),
            .s_axis_tkeep(  mux_inputs_tkeep    [AXIS_KEEP_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  AXIS_KEEP_WIDTH*INPUTS_PER_MUX]),
            .s_axis_tvalid( mux_inputs_tvalid   [INPUTS_PER_MUX*(1+i)-1                    -:  INPUTS_PER_MUX]),
            .s_axis_tready( mux_inputs_tready   [INPUTS_PER_MUX*(1+i)-1                    -:  INPUTS_PER_MUX]),
            .s_axis_tlast(  mux_inputs_tlast    [INPUTS_PER_MUX*(1+i)-1                    -:  INPUTS_PER_MUX]),
            .s_axis_tid(    mux_inputs_tid      [AXIS_ID_WIDTH*INPUTS_PER_MUX*(1+i)-1      -:  AXIS_ID_WIDTH*INPUTS_PER_MUX]),
            
            .m_axis_tdata(  w_axis_mux_tdata    [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .m_axis_tkeep(  w_axis_mux_tkeep    [AXIS_KEEP_WIDTH*(1+i)-1    -: AXIS_KEEP_WIDTH]),
            .m_axis_tvalid( w_axis_mux_tvalid   [i]),
            .m_axis_tready( w_axis_mux_tready   [i]),
            .m_axis_tlast(  w_axis_mux_tlast    [i]),
            .m_axis_tid(    w_axis_mux_tid      [AXIS_ID_WIDTH*(1+i)-1      -: AXIS_ID_WIDTH]),
            .enable(        w_mux_en            [i]), 
            .select(        w_mux_select        [MUX_SEL*(1+i)-1            -: MUX_SEL])
        );

        // Scheduler
        pieo_sched #(
            .NUM_FIFO(INPUTS_PER_MUX),
            .TB_SCALE(TOKEN_BUCKET_SCALE),
            .IDLE_TIME_CNT_WDTH(IDLE_TIME_CNT_WDTH),
            .RANK_LOG(PRIO_WIDTH),
            .TIME_LOG(2)
        ) pieo_sched_inst (
            .clk(clk),
            .rst(rst),
            .curr_time({2{1'b1}}),
            .sched_max_rate(sched_max_rate),
            // from fifos
            .fifo_tvalid(           mux_inputs_tvalid   [INPUTS_PER_MUX*(1+i)-1                    -:  INPUTS_PER_MUX]),
            .fifo_packet_length(    mux_inputs_tuser    [AXIS_USER_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  AXIS_USER_WIDTH*INPUTS_PER_MUX]),
            .pe_tlast(              pe_tlast            [INPUTS_PER_MUX*(1+i)-1                    -:  INPUTS_PER_MUX]),
            // from parameter store
            .fifo_priority(         sched_fifo_priority            [PRIO_WIDTH*INPUTS_PER_MUX*(1+i)-1       -:  PRIO_WIDTH*INPUTS_PER_MUX]),
            .fifo_enable_shaping(   sched_fifo_enable_shaping      [INPUTS_PER_MUX*(1+i)-1                  -:  INPUTS_PER_MUX]),
            .fifo_max_rate(         sched_fifo_max_rate            [PKT_LEN_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  PKT_LEN_WIDTH*INPUTS_PER_MUX]),
            .fifo_drr_quantum(      sched_fifo_drr_quantum         [PKT_LEN_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  PKT_LEN_WIDTH*INPUTS_PER_MUX]),
            .fifo_starvation_timeout(sched_fifo_starvation_timeout [PKT_LEN_WIDTH*INPUTS_PER_MUX*(1+i)-1    -:  PKT_LEN_WIDTH*INPUTS_PER_MUX]),
            // to mux
            .en_out(                w_mux_en        [i]),
            .sel_out(               w_mux_select    [MUX_SEL*(1+i)-1 -: MUX_SEL])
        );

        // Pipeline Skid Register 0
        axis_pipeline_register #(
            .DATA_WIDTH(AXIS_DATA_WIDTH),
            .ID_ENABLE(AXIS_ID_ENABLE),
            .ID_WIDTH(AXIS_ID_WIDTH),
            .USER_ENABLE(0),
            .LENGTH(1)
        ) pipeline_0_register_inst (
            .clk(clk),
            .rst(rst),

            .s_axis_tdata(  w_axis_mux_tdata            [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .s_axis_tkeep(  w_axis_mux_tkeep            [AXIS_KEEP_WIDTH*(1+i)-1    -: AXIS_KEEP_WIDTH]),
            .s_axis_tvalid( w_axis_mux_tvalid           [i]),
            .s_axis_tready( w_axis_mux_tready           [i]),
            .s_axis_tlast(  w_axis_mux_tlast            [i]),
            .s_axis_tid(    w_axis_mux_tid              [AXIS_ID_WIDTH*(1+i)-1    -: AXIS_ID_WIDTH]),

            .m_axis_tdata(  w_axis_pipeline_0_reg_tdata   [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .m_axis_tkeep(  w_axis_pipeline_0_reg_tkeep   [AXIS_KEEP_WIDTH*(1+i)-1    -: AXIS_KEEP_WIDTH]),
            .m_axis_tvalid( w_axis_pipeline_0_reg_tvalid  [i]),
            .m_axis_tready( w_axis_pipeline_0_reg_tready  [i]),
            .m_axis_tlast(  w_axis_pipeline_0_reg_tlast   [i]),
            .m_axis_tid(    w_axis_pipeline_0_reg_tid     [AXIS_ID_WIDTH*(1+i)-1    -: AXIS_ID_WIDTH])
        );

        // MRECN Marker
        mrecn_marker_host #(
            .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
            .MRECN_RES_ID_WIDTH(MRECN_RES_ID_WIDTH),
            .MRECN_CONG_SEV_WIDTH(MRECN_CONG_SEV_WIDTH)
        ) mrecn_marker_inst (
            .clk(clk),
            .rst(rst),

            .ps_mrecn_field(    ps_fifo_mrecn_field_out[w_mux_select[MUX_SEL*(1+i)-1 -: MUX_SEL]*(MRECN_WIDTH+1) +: MRECN_WIDTH]),
            .ps_mrecn_trigger(  ps_fifo_mrecn_field_out[w_mux_select[MUX_SEL*(1+i)-1 -: MUX_SEL]*(MRECN_WIDTH+1) + MRECN_WIDTH]),

            .s_axis_tdata(      w_axis_pipeline_0_reg_tdata    [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .s_axis_tvalid(     w_axis_pipeline_0_reg_tvalid   [i]),
            .s_axis_tready(     w_axis_pipeline_0_reg_tready   [i]),
            .s_axis_tlast(      w_axis_pipeline_0_reg_tlast    [i]),

            .m_axis_tdata(w_axis_mrecn_marker_tdata[AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH])
        );

        // Pipeline Skid Register 1
        axis_pipeline_register #(
            .DATA_WIDTH(AXIS_DATA_WIDTH),
            .ID_ENABLE(AXIS_ID_ENABLE),
            .ID_WIDTH(AXIS_ID_WIDTH),
            .USER_ENABLE(0),
            .LENGTH(1)
        ) pipeline_1_register_inst (
            .clk(clk),
            .rst(rst),

            .s_axis_tdata(  w_axis_mrecn_marker_tdata       [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .s_axis_tkeep(  w_axis_pipeline_0_reg_tkeep     [AXIS_KEEP_WIDTH*(1+i)-1    -: AXIS_KEEP_WIDTH]),
            .s_axis_tvalid( w_axis_pipeline_0_reg_tvalid    [i]),
            .s_axis_tready( w_axis_pipeline_0_reg_tready    [i]),
            .s_axis_tlast(  w_axis_pipeline_0_reg_tlast     [i]),
            .s_axis_tid(    w_axis_pipeline_0_reg_tid       [AXIS_ID_WIDTH*(1+i)-1    -: AXIS_ID_WIDTH]),

            .m_axis_tdata(  w_axis_pipeline_1_reg_tdata     [AXIS_DATA_WIDTH*(1+i)-1    -: AXIS_DATA_WIDTH]),
            .m_axis_tkeep(  w_axis_pipeline_1_reg_tkeep     [AXIS_KEEP_WIDTH*(1+i)-1    -: AXIS_KEEP_WIDTH]),
            .m_axis_tvalid( w_axis_pipeline_1_reg_tvalid    [i]),
            .m_axis_tready( w_axis_pipeline_1_reg_tready    [i]),
            .m_axis_tlast(  w_axis_pipeline_1_reg_tlast     [i]),
            .m_axis_tid(    w_axis_pipeline_1_reg_tid       [AXIS_ID_WIDTH*(1+i)-1    -: AXIS_ID_WIDTH])
        );

    end
endgenerate

// Drive AXIS Output
assign m_axis_traffic_manager_tdata     = w_axis_pipeline_1_reg_tdata;
assign m_axis_traffic_manager_tkeep     = w_axis_pipeline_1_reg_tkeep;
assign m_axis_traffic_manager_tvalid    = w_axis_pipeline_1_reg_tvalid;
assign w_axis_pipeline_1_reg_tready     = m_axis_traffic_manager_tready;
assign m_axis_traffic_manager_tlast     = w_axis_pipeline_1_reg_tlast;
assign m_axis_traffic_manager_tid       = w_axis_pipeline_1_reg_tid;

endmodule
