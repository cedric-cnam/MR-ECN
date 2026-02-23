module axis_packet_dispatcher_multiplexeur #(
    // Ethernet interface configuration
    parameter AXIS_DATA_WIDTH = 128,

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
    parameter PP_TCAM_RT               = 7
)(
    input wire [PP_STATE_WIDTH-1:0] pp_state,

    input wire [AXIS_DATA_WIDTH-1:0]   s_axis_demultiplexeur_to_multiplexeur_tdata,
    input wire [AXIS_DATA_WIDTH-1:0]   s_axis_parser_to_multiplexeur_tdata,

    output wire  [AXIS_DATA_WIDTH-1:0]  m_axis_multiplexeur_tdata
 
);
    assign m_axis_multiplexeur_tdata = (pp_state == PP_SEND_ANALYSED_DATA) ? s_axis_parser_to_multiplexeur_tdata :
    (pp_state == PP_SEND_REMAIN) ? s_axis_demultiplexeur_to_multiplexeur_tdata : 0;

endmodule
