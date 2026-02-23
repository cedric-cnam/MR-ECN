module top_packet_dispatcher #(
    // AXIS interface
    parameter AXIS_DATA_WIDTH = 128,
    parameter AXIS_KEEP_WIDTH = AXIS_DATA_WIDTH/8,
    parameter AXIS_ID_ENABLE = 0,
    parameter AXIS_ID_WIDTH = 8,
    parameter AXIS_TDEST_WIDTH = 2,
    parameter AXIS_USER_WIDTH = 2*8,

    //TCAM parameter
    parameter TCAM_ADDR_WIDTH=2,
    parameter TCAM_KEY_WIDTH =17,   // VLAN_TCI_WIDTH + Ether type validity (1 bit) = 17
    parameter TCAM_DATA_WIDTH=2,
    parameter TCAM_MASK_DISABLE=0,
    parameter TCAM_RAM_STYLE_DATA="block",

    parameter TCAM_RULE_WIDTH = TCAM_ADDR_WIDTH+TCAM_KEY_WIDTH*2+TCAM_DATA_WIDTH,
    parameter TCAM_RD_CONTROL = TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH+1,  // +1 bit to check if result is null

    // MRECN paramaters
    parameter MRECN_RES_ID_WIDTH = 2,
    parameter MRECN_CONG_SEV_WIDTH = 3,

    // Dispatcher FSM states
    parameter PP_N_STATE               = 7,
    parameter PP_STATE_WIDTH           = $clog2(PP_N_STATE),

    parameter PP_SEND_ANALYSED_DATA    = 3,
    parameter PP_SEND_REMAIN           = 4,

    //FSM tcam management states
    parameter TM_N_STATE = 4,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE)
)(
    input wire clk,
    input wire rst,

    /*
     * AXIS interface
     */
    input wire [AXIS_DATA_WIDTH-1:0]    	    s_axis_top_packet_dispatcher_tdata,
    input wire [AXIS_KEEP_WIDTH-1:0]    	    s_axis_top_packet_dispatcher_tkeep,
    input wire                          	    s_axis_top_packet_dispatcher_tvalid,
    input wire                          	    m_axis_top_packet_dispatcher_tready,
    input wire                          	    s_axis_top_packet_dispatcher_tlast,
    input wire  [AXIS_ID_WIDTH-1:0]    	        s_axis_top_packet_dispatcher_tid,
    input wire  [AXIS_USER_WIDTH-1:0]  	        s_axis_top_packet_dispatcher_tuser,

    output wire  [AXIS_DATA_WIDTH-1:0] 	        m_axis_top_packet_dispatcher_tdata,
    output wire  [AXIS_USER_WIDTH-1:0]  	    m_axis_top_packet_dispatcher_tuser,
    output wire  [AXIS_KEEP_WIDTH-1:0]  	    m_axis_top_packet_dispatcher_tkeep,
    output wire                         	    m_axis_top_packet_dispatcher_tvalid,
    output wire                         	    s_axis_top_packet_dispatcher_tready,
    output wire                         	    m_axis_top_packet_dispatcher_tlast,
    output wire  [AXIS_ID_WIDTH-1:0]    	    m_axis_top_packet_dispatcher_tid,
    output wire  [AXIS_TDEST_WIDTH-1:0]         m_axis_top_packet_dispatcher_tdest,

    // MRECN Interface
    output wire                             mrecn_mrce,
    output wire [MRECN_RES_ID_WIDTH-1:0]    mrecn_res_id,
    output wire [MRECN_CONG_SEV_WIDTH-1:0]  mrecn_cong_sev,

    // AXIL control interface
    input wire load_enable,
    input wire def_enable,
    input wire rt_enable,
    input wire rd_enable,

    input wire [TCAM_RULE_WIDTH-1:0]    s_axis_tcam_fifo_tdata,

    input  wire [TCAM_KEY_WIDTH-1:0]    tcam_rd_key,
    output wire [TCAM_RD_CONTROL-1:0]   tcam_rd_rule,   

    output wire [TM_STATE_WIDTH-1:0]    tm_state
);

    //IP header byte configuration
    localparam MRECN_WIDTH = 6;
    localparam IP_HEADER_OFFSET = (14+4) * 8;  // IP header starts after Ethernet (14 bytes) and dot1q (4 bytes) headers
    localparam PACKET_LENGTH_OFFSET = IP_HEADER_OFFSET + 2 * 8; // Total Length field is at bytes 2-3 of IP header
    localparam PACKET_LENGTH_WIDTH = 2*8;

    // Parser/Mat/deparser configuration
    localparam BITS_TO_PARSE= PACKET_LENGTH_OFFSET + PACKET_LENGTH_WIDTH;
    localparam BITS_TO_PARSE_ROUND=  (BITS_TO_PARSE/AXIS_DATA_WIDTH+1)*AXIS_DATA_WIDTH;
    localparam COUNTER_WIDTH= $clog2(BITS_TO_PARSE_ROUND/AXIS_DATA_WIDTH+1);

    // fsm flow control wires
    wire    w_axis_fsm_tlast;
    wire    w_axis_fsm_tvalid;
    wire    w_axis_fsm_tready;

    // TCAM signals
    wire [TCAM_ADDR_WIDTH-1:0]  w_tcam_control_set_addr;
    wire [TCAM_DATA_WIDTH-1:0]  w_tcam_control_set_data;
    wire [TCAM_KEY_WIDTH-1:0]   w_tcam_control_set_key;
    wire [TCAM_KEY_WIDTH-1:0]   w_tcam_control_set_xmask;
    wire                        w_tcam_control_set_clear;
    wire                        w_tcam_control_set_valid;
    wire [TCAM_KEY_WIDTH-1:0]   w_tcam_control_req_key,     w_tcam_dataplane_req_key,   w_tcam_req_key;
    wire                        w_tcam_control_req_valid,   w_tcam_dataplane_req_valid, w_tcam_req_valid;
    wire                        w_tcam_req_ready;
    wire [TCAM_ADDR_WIDTH-1:0]  w_tcam_res_addr;
    wire [TCAM_DATA_WIDTH-1:0]  w_tcam_res_data;
    wire                        w_tcam_res_valid;
    wire                        w_tcam_res_null;

    // parser signals
    wire [AXIS_DATA_WIDTH-1:0]     w_axis_parser_tdata;
    wire                           w_vlan_valid;
    wire [PACKET_LENGTH_WIDTH-1:0] w_pkt_len_field;    
    wire [MRECN_WIDTH-1:0]         w_mrecn_field;
    
    // Dispatcher FSM signals
    wire [PP_STATE_WIDTH-1:0] pp_state;
    wire [(COUNTER_WIDTH)-1:0] w_count;

    parser_logic #(
        .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
        // Buffer configuration    
        .BUFFER_DATA_WIDTH(BITS_TO_PARSE_ROUND),
        .COUNTER_WIDTH(COUNTER_WIDTH),
        .TCAM_KEY_WIDTH(TCAM_KEY_WIDTH),
        // Parser FSM states
        .PP_N_STATE(PP_N_STATE)
    ) parser_inst (
        .clk(clk),
        // control signals
        .pp_state(pp_state),
        .count(w_count),
        // Dataplane Input/Output
        .s_axis_parser_tdata(s_axis_top_packet_dispatcher_tdata),
        .m_axis_parser_tdata(w_axis_parser_tdata),
        // Parsed elements
        .vlan_valid(w_vlan_valid),
        .tcam_key(w_tcam_dataplane_req_key),
        .mrecn_field(w_mrecn_field),
        .packet_length(w_pkt_len_field)
    );

    assign mrecn_mrce       = (pp_state == PP_SEND_ANALYSED_DATA) ? w_mrecn_field[MRECN_WIDTH-1]                                              : 0;
    assign mrecn_res_id     = (pp_state == PP_SEND_ANALYSED_DATA) ? w_mrecn_field[MRECN_WIDTH-1-1                    -: MRECN_RES_ID_WIDTH]   : 0;
    assign mrecn_cong_sev   = (pp_state == PP_SEND_ANALYSED_DATA) ? w_mrecn_field[MRECN_WIDTH-1-1-MRECN_RES_ID_WIDTH -: MRECN_CONG_SEV_WIDTH] : 0;
    
    dispatcher_fsm #(
        .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
        .BUFFER_DATA_WIDTH(BITS_TO_PARSE_ROUND),
        .PP_N_STATE(PP_N_STATE),
        .TM_N_STATE(TM_N_STATE)
    ) dispatcher_fsm_inst (
        .clk(clk),
        .rst(rst),

        .s_axis_FSM_tlast(s_axis_top_packet_dispatcher_tlast),
        .s_axis_FSM_tvalid(s_axis_top_packet_dispatcher_tvalid),
        .s_axis_FSM_tready(w_axis_fsm_tready),

        .m_axis_FSM_tlast(w_axis_fsm_tlast),
        .m_axis_FSM_tvalid(w_axis_fsm_tvalid),
        .m_axis_FSM_tready(w_axis_pipeline_reg_tready),

        .reg_tcam_req_valid(w_tcam_dataplane_req_valid),
        .tcam_req_ready(w_tcam_req_ready),

        .pp_state(pp_state),
        .count(w_count),

        .tm_state(tm_state),

        .tcam_res_valid(w_tcam_res_valid),
        .tcam_res_null(w_tcam_res_null|~w_vlan_valid)
    );

    // Drive w_tcam_req signals
    assign w_tcam_req_valid = (w_tcam_control_req_valid) ? w_tcam_control_req_valid : w_tcam_dataplane_req_valid;
    assign w_tcam_req_key   = (w_tcam_control_req_valid) ? w_tcam_control_req_key   : w_tcam_dataplane_req_key;

    assign w_tcam_control_req_key = tcam_rd_key;

    tcam #(
        .ADDR_WIDTH(TCAM_ADDR_WIDTH),
        .KEY_WIDTH(TCAM_KEY_WIDTH),
        .DATA_WIDTH(TCAM_DATA_WIDTH),
        .MASK_DISABLE(TCAM_MASK_DISABLE),
        .RAM_STYLE_DATA(TCAM_RAM_STYLE_DATA)
    ) tcam_inst (
        .clk(clk),
        .rst(rst),

        .set_addr(w_tcam_control_set_addr),
        .set_data(w_tcam_control_set_data),
        .set_key(w_tcam_control_set_key),
        .set_xmask(w_tcam_control_set_xmask),
        .set_clr(w_tcam_control_set_clear),
        .set_valid(w_tcam_control_set_valid),

        .req_key(w_tcam_req_key),
        .req_valid(w_tcam_req_valid),
        .req_ready(w_tcam_req_ready),

        .res_addr(w_tcam_res_addr),
        .res_data(w_tcam_res_data),
        .res_valid(w_tcam_res_valid),
        .res_null(w_tcam_res_null)
    );

    tcam_management #(
        .TCAM_ADDR_WIDTH (TCAM_ADDR_WIDTH),
        .TCAM_KEY_WIDTH (TCAM_KEY_WIDTH),
        .TCAM_DATA_WIDTH (TCAM_DATA_WIDTH),
        .TCAM_RULE_WIDTH(TCAM_RULE_WIDTH),
        .MASK_DISABLE(TCAM_MASK_DISABLE),

        .PP_N_STATE(PP_N_STATE),
        .TM_N_STATE(TM_N_STATE)
    ) tcam_management_inst (
        .clk(clk),
        .rst(rst),

        .set_addr(w_tcam_control_set_addr),
        .set_data(w_tcam_control_set_data),
        .set_key(w_tcam_control_set_key),
        .set_xmask(w_tcam_control_set_xmask),
        .set_clr(w_tcam_control_set_clear),
        .set_valid(w_tcam_control_set_valid),

        .req_valid(w_tcam_control_req_valid),
        .res_valid(w_tcam_res_valid),

        .load_enable(load_enable),
        .def_enable(def_enable),
        .rt_enable(rt_enable),
        .rd_enable(rd_enable),
        .s_axis_tcam_fifo_tdata(s_axis_tcam_fifo_tdata),

        .tm_state(tm_state)
    );

    // Sticky enable register to store the tcam read from control
    sticky_en_register #(
        .WIDTH(TCAM_RD_CONTROL),
        .DEFAULT_OUT({1'b1,{(TCAM_RD_CONTROL-1){1'b0}}})
    ) tcam_rd_rule_reg (
        .clk(clk),
        .rst(rst),
        .en(w_tcam_control_req_valid),
        .valid_in(w_tcam_res_valid),
        .data_in({w_tcam_res_null,w_tcam_res_addr,w_tcam_res_data}),
        .data_out(tcam_rd_rule)
    );

    // Pipeline Skid Register
    wire  [AXIS_DATA_WIDTH-1:0] 	        w_axis_pipeline_reg_tdata;
    wire  [AXIS_USER_WIDTH-1:0]  	        w_axis_pipeline_reg_tuser;
    wire  [AXIS_KEEP_WIDTH-1:0]  	        w_axis_pipeline_reg_tkeep;
    wire                         	        w_axis_pipeline_reg_tvalid;
    wire                         	        w_axis_pipeline_reg_tready;
    wire                         	        w_axis_pipeline_reg_tlast;
    wire  [AXIS_ID_WIDTH-1:0]    	        w_axis_pipeline_reg_tid;
    wire  [AXIS_TDEST_WIDTH-1:0]            w_axis_pipeline_reg_tdest;

    assign w_axis_pipeline_reg_tdata            = (pp_state == PP_SEND_ANALYSED_DATA) ? w_axis_parser_tdata :
                                                  (pp_state == PP_SEND_REMAIN)        ? s_axis_top_packet_dispatcher_tdata : 0;
    assign w_axis_pipeline_reg_tuser            = w_pkt_len_field;
    assign w_axis_pipeline_reg_tkeep            = s_axis_top_packet_dispatcher_tkeep;
    assign w_axis_pipeline_reg_tvalid           = w_axis_fsm_tvalid;
    assign s_axis_top_packet_dispatcher_tready  = w_axis_fsm_tready;
    assign w_axis_pipeline_reg_tlast            = w_axis_fsm_tlast;
    assign w_axis_pipeline_reg_tid              = s_axis_top_packet_dispatcher_tid;
    assign w_axis_pipeline_reg_tdest            = w_tcam_res_data;

    axis_pipeline_register #(
        .DATA_WIDTH(AXIS_DATA_WIDTH),
        .ID_ENABLE(AXIS_ID_ENABLE),
        .ID_WIDTH(AXIS_ID_WIDTH),
        .DEST_ENABLE(1),
        .DEST_WIDTH(AXIS_TDEST_WIDTH),
        .USER_ENABLE(1),
        .USER_WIDTH(AXIS_USER_WIDTH),
        .LENGTH(1)
    ) pipeline_register_inst (
        .clk(clk),
        .rst(rst),

        .s_axis_tdata(  w_axis_pipeline_reg_tdata),
        .s_axis_tuser(  w_axis_pipeline_reg_tuser),
        .s_axis_tkeep(  w_axis_pipeline_reg_tkeep),
        .s_axis_tvalid( w_axis_pipeline_reg_tvalid),
        .s_axis_tready( w_axis_pipeline_reg_tready),
        .s_axis_tlast(  w_axis_pipeline_reg_tlast),
        .s_axis_tid(    w_axis_pipeline_reg_tid),
        .s_axis_tdest(  w_axis_pipeline_reg_tdest),

        .m_axis_tdata(  m_axis_top_packet_dispatcher_tdata),
        .m_axis_tuser(  m_axis_top_packet_dispatcher_tuser),
        .m_axis_tkeep(  m_axis_top_packet_dispatcher_tkeep),
        .m_axis_tvalid( m_axis_top_packet_dispatcher_tvalid),
        .m_axis_tready( m_axis_top_packet_dispatcher_tready),
        .m_axis_tlast(  m_axis_top_packet_dispatcher_tlast),
        .m_axis_tid(    m_axis_top_packet_dispatcher_tid),
        .m_axis_tdest(  m_axis_top_packet_dispatcher_tdest)
    );

endmodule