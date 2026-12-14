//(* dont_touch = "true" *)
//(* KEEP_HIERARCHY = "yes" *)
module top_scheduler#(
    // Ethernet interface configuration
    parameter PORT_COUNT_S= 3,
    parameter PORT_COUNT_M = 1,

    parameter AXIS_DATA_WIDTH = 128,
    parameter AXIS_KEEP_WIDTH = AXIS_DATA_WIDTH/8,
    parameter AXIS_ID_ENABLE = 0,
    parameter AXIS_ID_WIDTH  = 8,

    parameter PKT_LEN_WIDTH = 2*8,
    parameter AXIS_USER_WIDTH = PKT_LEN_WIDTH,    // Use ONLY inside the scheduler to transmit the pkt size

    ////////////packet_processing///////////

    // MRECN paramaters
    parameter MRECN_RES_ID_WIDTH = 2,
    parameter MRECN_CONG_SEV_WIDTH = 3,
    parameter MRECN_WIDTH = 1+MRECN_RES_ID_WIDTH+MRECN_CONG_SEV_WIDTH,

    parameter PKT_CNT_WIDTH = 32,

    //TCAM parameter
    parameter TCAM_ADDR_WIDTH=2,
    parameter TCAM_KEY_WIDTH =17,   // VLAN_TCI_WIDTH + Ether type validity (1 bit) = 17
    parameter TCAM_DATA_WIDTH=2,
    parameter TCAM_MASK_DISABLE=0,
    parameter TCAM_RAM_STYLE_DATA="block",

    //BRAM default parameter
    parameter TCAM_RULE_WIDTH = TCAM_ADDR_WIDTH+TCAM_KEY_WIDTH*2+TCAM_DATA_WIDTH,
    parameter TCAM_RD_CONTROL = TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH+1,  // +1 bit to check if result is null

    //FSM tcam management STATE
    parameter TM_N_STATE = 4,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE),
    
    //////////packet_scheduling//////////

    //FIFO parameter    
    parameter N_FIFO_PER_PORT=2**2,
    parameter SHARED_MEM_EN = 1,
    parameter SHARED_MEM_UPSCALE_FACTOR = 2**2,
    parameter TDEST_WIDTH = 2,
    parameter FIFO_SEL_WIDTH = $clog2(PORT_COUNT_S*N_FIFO_PER_PORT),
    parameter FIFO_DEPTH = 4096,

    // Parameter Store parameters
    parameter PARAM_SEL_WIDTH = 3,
    parameter PARAM_DATA_WIDTH = 16,
    parameter PRIO_WIDTH = 3,

    // Idle timeout parameter
    parameter IDLE_TIME_CNT_WDTH = 16
)
(
    // System (internal at interface module)
    input wire clk,
    input wire rst,

    /*
     * Ethernet (internal at interface module)
     */
    input wire  [PORT_COUNT_S*AXIS_DATA_WIDTH-1:0]  s_axis_top_scheduler_tdata,
    input wire  [PORT_COUNT_S*AXIS_KEEP_WIDTH-1:0]  s_axis_top_scheduler_tkeep,
    input wire  [PORT_COUNT_S-1:0]                  s_axis_top_scheduler_tvalid,
    output wire [PORT_COUNT_S-1:0]                  s_axis_top_scheduler_tready,
    input wire  [PORT_COUNT_S-1:0]                  s_axis_top_scheduler_tlast,
    input wire  [PORT_COUNT_S*AXIS_ID_WIDTH-1:0]    s_axis_top_scheduler_tid,

    output wire [PORT_COUNT_M*AXIS_DATA_WIDTH-1:0]  m_axis_top_scheduler_tdata,
    output wire [PORT_COUNT_M*AXIS_KEEP_WIDTH-1:0]  m_axis_top_scheduler_tkeep,
    output wire [PORT_COUNT_M-1:0]                  m_axis_top_scheduler_tvalid,
    input wire  [PORT_COUNT_M-1:0]                  m_axis_top_scheduler_tready,
    output wire [PORT_COUNT_M-1:0]                  m_axis_top_scheduler_tlast,
    output wire [PORT_COUNT_M*AXIS_ID_WIDTH-1:0]    m_axis_top_scheduler_tid,

    /*
     * AXI-Lite input/output
     */

    // Pkt Counters
    output wire [PORT_COUNT_S*PKT_CNT_WIDTH-1:0]   axil_pkt_rx_cnt,
    output wire [PORT_COUNT_S*PKT_CNT_WIDTH-1:0]   axil_pkt_parsed_cnt,
    output wire [PORT_COUNT_M*PKT_CNT_WIDTH-1:0]   axil_pkt_tx_cnt,
    input  wire                                    axil_pkt_cnt_rst,

    // IDLE timeout
    input wire [PKT_LEN_WIDTH-1:0]                  sched_max_rate,

    // TCAM Manager

    input wire [PORT_COUNT_S-1:0] load_enable,
    input wire [PORT_COUNT_S-1:0] def_enable,
    input wire [PORT_COUNT_S-1:0] rt_enable,
    input wire [PORT_COUNT_S-1:0] rd_enable,

    input wire [TCAM_RULE_WIDTH*PORT_COUNT_S-1:0]      s_axis_tcam_fifo_tdata,

    input  wire [TCAM_KEY_WIDTH*PORT_COUNT_S-1:0]      axil_tcam_rd_key,
    output wire [TCAM_RD_CONTROL*PORT_COUNT_S-1:0]     axil_tcam_rd_rule,   

    output wire [TM_STATE_WIDTH*PORT_COUNT_S-1:0] tm_state,

    // Parameter Store

    input wire                          axil_ps_write_enable,
    input wire [FIFO_SEL_WIDTH-1:0]     axil_ps_fifo_select,
    input wire [PARAM_SEL_WIDTH-1:0]    axil_ps_param_select,
    input wire [PARAM_DATA_WIDTH-1:0]   axil_ps_wr_data,

    input wire                          axil_mrecn_react_mode,
    
    output wire [PORT_COUNT_S*N_FIFO_PER_PORT-1:0]                          axil_mrecn_mrce,
    output wire [PORT_COUNT_S*N_FIFO_PER_PORT*MRECN_RES_ID_WIDTH-1:0]       axil_mrecn_res_id,
    output wire [PORT_COUNT_S*N_FIFO_PER_PORT*MRECN_CONG_SEV_WIDTH-1:0]     axil_mrecn_cong_sev,
    output wire [PRIO_WIDTH+1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1:0]          axil_ps_out,
    output wire [PORT_COUNT_S*N_FIFO_PER_PORT*PKT_CNT_WIDTH-1:0]            axil_pkt_drop_cnt

);
    wire [PORT_COUNT_S*AXIS_DATA_WIDTH-1:0]        w_axis_dispatcher_scheduler_tdata;
    wire [PORT_COUNT_S*AXIS_KEEP_WIDTH -1:0]       w_axis_dispatcher_scheduler_tkeep;
    wire [PORT_COUNT_S-1:0]                        w_axis_dispatcher_scheduler_tvalid;
    wire [PORT_COUNT_S-1:0]                        w_axis_dispatcher_scheduler_tready;
    wire [PORT_COUNT_S-1:0]                        w_axis_dispatcher_scheduler_tlast;
    wire [PORT_COUNT_S*AXIS_ID_WIDTH-1:0]          w_axis_dispatcher_scheduler_tid;
    wire [PORT_COUNT_S*TDEST_WIDTH-1:0]            w_axis_dispatcher_scheduler_tdest;
    wire [PORT_COUNT_S*AXIS_USER_WIDTH-1:0]        w_axis_dispatcher_scheduler_tuser;

    wire [PORT_COUNT_S-1:0]                        w_mrecn_mrce;
    wire [PORT_COUNT_S*MRECN_RES_ID_WIDTH-1:0]     w_mrecn_res_id;
    wire [PORT_COUNT_S*MRECN_CONG_SEV_WIDTH-1:0]   w_mrecn_cong_sev;
    
    localparam DISPATCHER_TEST = 0; // 1 or 0
    
    genvar i;

    /*
        PACKET DISPATCHER
    */

// set_property MARK_DEBUG true [get_nets -of [get_pins *core_inst/core_inst/core_pcie_inst/core_inst/app.app_block_inst/top_scheduler_tx/*_s_*tvalid*]]

    generate
        if (1) begin : packet_dispatchers
            for (i = 0; i < PORT_COUNT_S; i = i + 1) begin : gen_packet_dispatchers         

                counter #(
                    .COUNTER_WIDTH(PKT_CNT_WIDTH)
                ) pkt_rx_counter (
                    .clk(clk),
                    .rst(axil_pkt_cnt_rst),
                    .trigger(s_axis_top_scheduler_tlast[i] && s_axis_top_scheduler_tvalid[i] && s_axis_top_scheduler_tready[i]),
                    .cnt_out(axil_pkt_rx_cnt[(1+i)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH])
                );

                top_packet_dispatcher #(
                    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
                    .AXIS_KEEP_WIDTH(AXIS_KEEP_WIDTH),
                    //.AXIS_ID_ENABLE(AXIS_ID_ENABLE),
                    .AXIS_ID_WIDTH(AXIS_ID_WIDTH),
                    .AXIS_TDEST_WIDTH(TDEST_WIDTH),
                    .AXIS_USER_WIDTH(AXIS_USER_WIDTH),
                    
                    .TCAM_ADDR_WIDTH(TCAM_ADDR_WIDTH),
                    .TCAM_KEY_WIDTH(TCAM_KEY_WIDTH),
                    .TCAM_DATA_WIDTH(TCAM_DATA_WIDTH),
                    .TCAM_MASK_DISABLE(TCAM_MASK_DISABLE),
                    .TCAM_RULE_WIDTH(TCAM_RULE_WIDTH),

                    .MRECN_RES_ID_WIDTH(MRECN_RES_ID_WIDTH),
                    .MRECN_CONG_SEV_WIDTH(MRECN_CONG_SEV_WIDTH)
                ) top_packet_dispatcher_inst (
                    .clk(clk),
                    .rst(rst),

                    .s_axis_top_packet_dispatcher_tdata(s_axis_top_scheduler_tdata[AXIS_DATA_WIDTH+AXIS_DATA_WIDTH*i-1-:AXIS_DATA_WIDTH]),
                    .s_axis_top_packet_dispatcher_tkeep(s_axis_top_scheduler_tkeep[AXIS_KEEP_WIDTH+AXIS_KEEP_WIDTH*i-1-:AXIS_KEEP_WIDTH]),
                    .s_axis_top_packet_dispatcher_tvalid(s_axis_top_scheduler_tvalid[i]),
                    .s_axis_top_packet_dispatcher_tready(s_axis_top_scheduler_tready[i]),
                    .s_axis_top_packet_dispatcher_tlast(s_axis_top_scheduler_tlast[i]),
                    .s_axis_top_packet_dispatcher_tid(s_axis_top_scheduler_tid[AXIS_ID_WIDTH+AXIS_ID_WIDTH*i-1-:AXIS_ID_WIDTH]),

                    .m_axis_top_packet_dispatcher_tdata(w_axis_dispatcher_scheduler_tdata[AXIS_DATA_WIDTH+AXIS_DATA_WIDTH*i-1-:AXIS_DATA_WIDTH]),
                    .m_axis_top_packet_dispatcher_tuser(w_axis_dispatcher_scheduler_tuser[AXIS_USER_WIDTH+AXIS_USER_WIDTH*i-1-:AXIS_USER_WIDTH]),
                    .m_axis_top_packet_dispatcher_tkeep(w_axis_dispatcher_scheduler_tkeep[AXIS_KEEP_WIDTH+AXIS_KEEP_WIDTH*i-1-:AXIS_KEEP_WIDTH]),
                    .m_axis_top_packet_dispatcher_tvalid(w_axis_dispatcher_scheduler_tvalid[i]),
                    .m_axis_top_packet_dispatcher_tready(w_axis_dispatcher_scheduler_tready[i]),
                    .m_axis_top_packet_dispatcher_tlast(w_axis_dispatcher_scheduler_tlast[i]),
                    .m_axis_top_packet_dispatcher_tid(w_axis_dispatcher_scheduler_tid[AXIS_ID_WIDTH+AXIS_ID_WIDTH*i-1-:AXIS_ID_WIDTH]),
                    .m_axis_top_packet_dispatcher_tdest(w_axis_dispatcher_scheduler_tdest[TDEST_WIDTH+TDEST_WIDTH*i-1-:TDEST_WIDTH]),

                    .mrecn_mrce(w_mrecn_mrce[i]),
                    .mrecn_res_id(w_mrecn_res_id[MRECN_RES_ID_WIDTH+MRECN_RES_ID_WIDTH*i-1 -: MRECN_RES_ID_WIDTH]),
                    .mrecn_cong_sev(w_mrecn_cong_sev[MRECN_CONG_SEV_WIDTH+MRECN_CONG_SEV_WIDTH*i-1 -: MRECN_CONG_SEV_WIDTH]),

                    .load_enable(load_enable[i]),
                    .def_enable(def_enable[i]),
                    .rt_enable(rt_enable[i]),
                    .rd_enable(rd_enable[i]),

                    .s_axis_tcam_fifo_tdata(s_axis_tcam_fifo_tdata[TCAM_RULE_WIDTH+TCAM_RULE_WIDTH*i-1-:TCAM_RULE_WIDTH]),

                    .tcam_rd_key (axil_tcam_rd_key   [TCAM_KEY_WIDTH* (1+i)-1 -: TCAM_KEY_WIDTH]),
                    .tcam_rd_rule(axil_tcam_rd_rule  [TCAM_RD_CONTROL*(1+i)-1 -: TCAM_RD_CONTROL]),

                    .tm_state(tm_state[TM_STATE_WIDTH+TM_STATE_WIDTH*i-1-:TM_STATE_WIDTH]) 
                );

                counter #(
                    .COUNTER_WIDTH(PKT_CNT_WIDTH)
                ) pkt_parsed_counter (
                    .clk(clk),
                    .rst(axil_pkt_cnt_rst),
                    .trigger(w_axis_dispatcher_scheduler_tlast[i] && w_axis_dispatcher_scheduler_tvalid[i] && w_axis_dispatcher_scheduler_tready[i]),
                    .cnt_out(axil_pkt_parsed_cnt[(1+i)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH])
                );
            end
        end
    endgenerate

    /*
        PACKET SCHEDULER
    */
    top_traffic_manager #(
        .PORT_COUNT_S(PORT_COUNT_S),
        .PORT_COUNT_M(PORT_COUNT_M),
        
        .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
        .AXIS_KEEP_WIDTH(AXIS_KEEP_WIDTH),
        .AXIS_ID_ENABLE(AXIS_ID_ENABLE),
        .AXIS_ID_WIDTH(AXIS_ID_WIDTH),
        .AXIS_USER_WIDTH(AXIS_USER_WIDTH),

        .N_FIFO_PER_PORT(N_FIFO_PER_PORT),
        .FIFO_SEL_WIDTH(TDEST_WIDTH),
        
        .FIFO_DEPTH(FIFO_DEPTH),

        .PARAM_SEL_WIDTH(PARAM_SEL_WIDTH),
        .PARAM_DATA_WIDTH(PARAM_DATA_WIDTH),
        .PRIO_WIDTH(PRIO_WIDTH),

        .MRECN_RES_ID_WIDTH(MRECN_RES_ID_WIDTH),
        .MRECN_CONG_SEV_WIDTH(MRECN_CONG_SEV_WIDTH),
        
        .IDLE_TIME_CNT_WDTH(IDLE_TIME_CNT_WDTH),
        
        .SHARED_MEM_EN(SHARED_MEM_EN)
    ) top_traffic_manager_inst(
        .clk(clk),
        .rst(rst),

        .sched_max_rate(sched_max_rate),

        .axil_ps_write_enable(axil_ps_write_enable),
        .axil_ps_fifo_select(axil_ps_fifo_select),
        .axil_ps_param_select(axil_ps_param_select),
        .axil_ps_wr_data(axil_ps_wr_data),
        .axil_mrecn_react_mode(axil_mrecn_react_mode),
        .axil_mrecn_mrce(axil_mrecn_mrce),
        .axil_mrecn_res_id(axil_mrecn_res_id),
        .axil_mrecn_cong_sev(axil_mrecn_cong_sev),
        .axil_ps_out(axil_ps_out),
        .axil_pkt_drop_cnt(axil_pkt_drop_cnt),

        .mrecn_mrce(w_mrecn_mrce),
        .mrecn_res_id(w_mrecn_res_id),
        .mrecn_cong_sev(w_mrecn_cong_sev),

        .s_axis_traffic_manager_tdata(w_axis_dispatcher_scheduler_tdata),
        .s_axis_traffic_manager_tuser(w_axis_dispatcher_scheduler_tuser),
        .s_axis_traffic_manager_tkeep(w_axis_dispatcher_scheduler_tkeep),
        .s_axis_traffic_manager_tvalid(w_axis_dispatcher_scheduler_tvalid),
        .s_axis_traffic_manager_tready(w_axis_dispatcher_scheduler_tready),
        .s_axis_traffic_manager_tlast(w_axis_dispatcher_scheduler_tlast),
        .s_axis_traffic_manager_tid(w_axis_dispatcher_scheduler_tid),
        .s_axis_traffic_manager_tdest(w_axis_dispatcher_scheduler_tdest),
                
        .m_axis_traffic_manager_tdata(m_axis_top_scheduler_tdata),
        .m_axis_traffic_manager_tkeep(m_axis_top_scheduler_tkeep),
        .m_axis_traffic_manager_tvalid(m_axis_top_scheduler_tvalid),
        .m_axis_traffic_manager_tready(m_axis_top_scheduler_tready),
        .m_axis_traffic_manager_tlast(m_axis_top_scheduler_tlast),
        .m_axis_traffic_manager_tid(m_axis_top_scheduler_tid)
    );

    generate
        if (1) begin : sched_pkt_counters
            for (i = 0; i < PORT_COUNT_M; i = i + 1) begin : gen_tx_pkt_counter       
                counter #(
                    .COUNTER_WIDTH(PKT_CNT_WIDTH)
                ) pkt_tx_counter (
                    .clk(clk),
                    .rst(axil_pkt_cnt_rst),
                    .trigger(m_axis_top_scheduler_tlast[i] && m_axis_top_scheduler_tvalid[i] && m_axis_top_scheduler_tready[i]),
                    .cnt_out(axil_pkt_tx_cnt[(1+i)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH])
                );
            end
        end
    endgenerate

endmodule
