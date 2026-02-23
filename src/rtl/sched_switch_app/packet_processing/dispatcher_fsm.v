module dispatcher_fsm #(
    // AXIS interface configuration
    parameter AXIS_DATA_WIDTH = 128,

    ////////////packet_processing///////////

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

    //FSM tcam management states
    parameter TM_N_STATE = 6,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE)
)(
    input wire clk,
    input wire rst,

    input wire s_axis_FSM_tlast,
    input wire s_axis_FSM_tvalid,
    output reg s_axis_FSM_tready,

    output reg m_axis_FSM_tlast,
    output reg m_axis_FSM_tvalid,
    input wire m_axis_FSM_tready,

    output reg [PP_STATE_WIDTH-1:0] pp_state,
    output reg [COUNTER_WIDTH-1:0] count,

    output reg reg_tcam_req_valid,
    input wire tcam_req_ready,
    
    input wire tcam_res_valid,
    input wire tcam_res_null,

    input wire [TM_STATE_WIDTH-1:0] tm_state
);
    wire tm_busy;
    assign tm_busy = (|tm_state) ? 1'b1 : 1'b0;

    reg [PP_STATE_WIDTH-1:0] next_pp_state;
    reg [COUNTER_WIDTH-1:0]  next_count;

    reg [COUNTER_WIDTH-1:0] early_tlast, next_early_tlast;
    reg valid_early_tlast,next_valid_early_tlast;
                
    always @(posedge clk) begin
        if (rst) begin
            pp_state            <= PP_TCAM_BUSY;
            count               <= 0;
            early_tlast         <= 0;
            valid_early_tlast   <= 1'b0;
        end else begin
            pp_state            <= next_pp_state;
            count               <= next_count;
            early_tlast         <= next_early_tlast;
            valid_early_tlast   <= next_valid_early_tlast;
        end
    end

    always @(*) begin
        s_axis_FSM_tready = 1'b0;
        m_axis_FSM_tlast  = 1'b0;
        m_axis_FSM_tvalid = 1'b0;
        reg_tcam_req_valid = 1'b0;
        next_pp_state = pp_state;
        next_count = count;
        next_early_tlast = early_tlast;
        next_valid_early_tlast = valid_early_tlast;

        case (pp_state)
            PP_TCAM_BUSY:begin
                // Wait for TCAM Manager to become Idle
                if(~tm_busy)begin
                    next_pp_state = PP_IDLE;
                end
            end

            PP_IDLE: begin
                // Reset control registers
                next_count = 0;
                next_early_tlast = 0;
                next_valid_early_tlast = 1'b0;
                // Wait for event
                if (tm_busy) begin
                    next_pp_state = PP_TCAM_BUSY;
                end else if (s_axis_FSM_tvalid) begin
                    next_pp_state = PP_PARSE_DATA;
                end
            end

            PP_PARSE_DATA: begin
                if (s_axis_FSM_tvalid) begin
                    // Allow data to arrive
                    s_axis_FSM_tready = 1'b1;
                    // Wait for event
                    if (s_axis_FSM_tlast) begin
                        // If tlast arrives before all elements are parsed, trigger early_tlast
                        next_early_tlast = count;
                        next_valid_early_tlast = 1'b1;
                        next_pp_state = PP_CONTROL;
                    end else if (count == COUNT_META_DATA_MAX - 1)begin
                        // After all elements have been parsed, wait for TCAM to be ready (if not already) and go to next state
                        if (tcam_req_ready == 1'b1) begin
                            next_pp_state = PP_CONTROL;
                        end else begin
                            s_axis_FSM_tready = 1'b0;
                        end
                    end else begin
                        next_count = count + 1;
                    end
                end
            end

            PP_CONTROL: begin
                // Reset counter
                next_count = 0;
                // Issue TCAM read and wait for result
                reg_tcam_req_valid = 1'b1;
                if(tcam_res_valid) begin
                    if (tcam_res_null) begin
                        next_pp_state = PP_DROP;
                    end else begin
                        next_pp_state = PP_SEND_ANALYSED_DATA;
                    end
                end
            end

            PP_SEND_ANALYSED_DATA: begin
                m_axis_FSM_tvalid = 1'b1;
                if (m_axis_FSM_tready) begin
                    if (count == COUNT_META_DATA_MAX - 1) begin
                        next_pp_state = PP_SEND_REMAIN;
                    end else if ( (count == early_tlast) && valid_early_tlast) begin
                        m_axis_FSM_tlast = 1'b1;
                        next_pp_state = PP_IDLE;
                    end else begin
                        next_count = count + 1;
                    end
                end
            end

            PP_SEND_REMAIN: begin
                if (m_axis_FSM_tready && s_axis_FSM_tvalid) begin
                    s_axis_FSM_tready = 1'b1;
                    m_axis_FSM_tvalid = 1'b1;
                    if (s_axis_FSM_tlast) begin
                        m_axis_FSM_tlast = 1'b1;
                        next_pp_state = PP_IDLE;
                    end
                end
            end

            PP_DROP: begin
                s_axis_FSM_tready = 1'b1;
                if (s_axis_FSM_tlast) begin
                    next_pp_state = PP_IDLE;
                    m_axis_FSM_tlast = 1'b1;
                end
            end
        endcase
    end
    
    endmodule



