module parser_logic #(
    // Ethernet interface configuration
    parameter AXIS_DATA_WIDTH = 128,

    // Buffer configuration
    parameter BUFFER_DATA_WIDTH= 192,
    parameter COUNT_META_DATA_MAX=(BUFFER_DATA_WIDTH/AXIS_DATA_WIDTH),
    parameter COUNTER_WIDTH= $clog2(COUNT_META_DATA_MAX+1),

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

    // Header parameters
    parameter ETHER_TYPE_OFFSET = 96,
    parameter ETHER_TYPE_WIDTH = 16,
    parameter VLAN_TYPE = 16'h8100,
    parameter VLAN_TCI_OFFSET = 112,
    parameter VLAN_TAG_WIDTH = 32,
    parameter VLAN_TCI_WIDTH = 16,
    parameter TCAM_KEY_WIDTH = 16, // Portion of VLAN_TCI_WIDTH to retain
    parameter PACKET_LENGTH_OFFSET = 128 + VLAN_TAG_WIDTH,
    parameter PACKET_LENGTH_WIDTH = 16,
    parameter MRECN_OFFSET = 120 + VLAN_TAG_WIDTH,
    parameter MRECN_WIDTH = 6,
    parameter ETH_HEADER_SIZE = 18, // In bytes
    parameter VLAN_HEADER_SIZE = 4  // In bytes
)(
    input wire                              clk,
    // Control signals
    input wire [PP_STATE_WIDTH-1:0]         pp_state,
    input wire [COUNTER_WIDTH-1:0]          count,
    // Dataplane Input/Output
    input wire [AXIS_DATA_WIDTH-1:0]        s_axis_parser_tdata,
    output wire [AXIS_DATA_WIDTH-1:0]       m_axis_parser_tdata,
    // Parsed elements
    output wire                             vlan_valid,
    output wire [TCAM_KEY_WIDTH-1:0]        tcam_key,
    output wire [MRECN_WIDTH-1:0]           mrecn_field,
    output wire [PACKET_LENGTH_WIDTH-1:0]   packet_length 

);
reg [BUFFER_DATA_WIDTH-1:0] reg_metadata=0;
reg packet_length_valid = 0;

wire [VLAN_TCI_WIDTH-1:0] vlan_tci;

assign vlan_valid       = (reg_metadata[BUFFER_DATA_WIDTH-ETHER_TYPE_OFFSET-1   -:  ETHER_TYPE_WIDTH]==VLAN_TYPE) ? 1'b1 : 1'b0;
assign vlan_tci         =  reg_metadata[BUFFER_DATA_WIDTH-VLAN_TCI_OFFSET-1     -:  VLAN_TCI_WIDTH];
assign tcam_key         =  vlan_tci[TCAM_KEY_WIDTH-1 : 0];

assign packet_length =  reg_metadata[BUFFER_DATA_WIDTH - PACKET_LENGTH_OFFSET-1 -: PACKET_LENGTH_WIDTH] +ETH_HEADER_SIZE + VLAN_HEADER_SIZE;

assign mrecn_field = reg_metadata[BUFFER_DATA_WIDTH-MRECN_OFFSET-1-:MRECN_WIDTH];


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

always @(posedge clk) begin
    case(pp_state)
        PP_IDLE:begin
            reg_metadata        <=0;
            packet_length_valid <= 0;
        end
        PP_PARSE_DATA:begin
            reg_metadata  [(BUFFER_DATA_WIDTH)-count*AXIS_DATA_WIDTH-1-:AXIS_DATA_WIDTH]=reverse_bytes(s_axis_parser_tdata);
            if (count == COUNT_META_DATA_MAX) begin
                packet_length_valid <= 1; // Mark valid when sufficient data is available
            end
        end
        default: begin
            reg_metadata        <= reg_metadata;
            packet_length_valid <= packet_length_valid;
        end
    endcase
end

// Drive parsed pkt out
assign m_axis_parser_tdata = reverse_bytes(reg_metadata[BUFFER_DATA_WIDTH-count*AXIS_DATA_WIDTH-1-:AXIS_DATA_WIDTH]);
    
endmodule
