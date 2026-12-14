module pieo_sched #(
    // scheduler parameters
    parameter NUM_FIFO = 16,
    parameter PKT_LEN_WIDTH = 16,
    parameter SEL_WIDTH = $clog2(NUM_FIFO),
    parameter TB_SCALE = 4,
    parameter IDLE_TIME_CNT_WDTH = 16,
    // pieo parameters
    parameter ID_LOG = SEL_WIDTH,
    parameter LIST_SIZE = (2**ID_LOG),
    parameter RANK_LOG = ID_LOG,
    parameter TIME_LOG = 32,
    parameter NUM_OF_ELEMENTS_PER_SUBLIST = 1+(2**(ID_LOG/2)),  //sqrt(LIST_SIZE)
    parameter NUM_OF_SUBLIST = (2*NUM_OF_ELEMENTS_PER_SUBLIST)
)
(
    input wire                                      clk, rst,
    
    input wire  [TIME_LOG-1:0]                      curr_time,
    input wire  [PKT_LEN_WIDTH-1:0]                 sched_max_rate,
    
    // from fifos
    input wire  [NUM_FIFO-1:0]                      fifo_tvalid,
    input wire  [NUM_FIFO*PKT_LEN_WIDTH-1:0]        fifo_packet_length,
    input wire  [NUM_FIFO-1:0]                      pe_tlast,

    // from parameter store
    input wire  [NUM_FIFO*RANK_LOG-1:0]             fifo_priority,
    input wire  [NUM_FIFO-1:0]                      fifo_enable_shaping,
    input wire  [NUM_FIFO*PKT_LEN_WIDTH-1:0]        fifo_max_rate,             
    input wire  [NUM_FIFO*PKT_LEN_WIDTH-1:0]        fifo_starvation_timeout,
    input wire  [NUM_FIFO*PKT_LEN_WIDTH-1:0]        fifo_drr_quantum,

    // to mux
    output wire [SEL_WIDTH-1:0]                     sel_out,
    output wire                                     en_out
);

wire                                    pieo_ready_w;
wire                                    pieo_empty_w;
wire                                    pieo_enq_trigger_w;       
wire [ID_LOG+RANK_LOG+TIME_LOG-1:0]     pieo_enq_element_w;    
wire                                    pieo_deq_trigger_w;    
wire                                    pieo_deq_valid_w;
wire [ID_LOG+RANK_LOG+TIME_LOG-1:0]     pieo_deq_element_w;


/*
    TRACK ENQUEUED FIFOS AND DETERMINE FIFO TO ENQUEUE NEXT
*/

wire [NUM_FIFO-1:0]     post_deq_end_w;
wire [NUM_FIFO-1:0]     tb_fifo_eligible_w;

wire                    fifo_to_push_valid;
wire [SEL_WIDTH-1:0]    fifo_to_push_w;

fifo_enqueue_tracker #(
    .NUM_FIFO(NUM_FIFO)
) fifo_enqueue_tracker_inst (
    .clk(clk),
    .rst(rst),
    //// Control signals ////
    .fifo_valid(fifo_tvalid),
    .fifo_eligible(tb_fifo_eligible_w),
    .pieo_enq_trigger(pieo_enq_trigger_w),
    .post_deq_end(post_deq_end_w),
    //// Outputs ////
    .fifo_to_enqueue_valid(fifo_to_push_valid),
    .fifo_to_enqueue(fifo_to_push_w)
);

/*
    PRE ENQUEUE FUNCTION
*/

// determine when pieo is ready for push
wire                     pieo_ready_for_enq;
assign pieo_ready_for_enq = pieo_ready_w && fifo_to_push_valid;

pieo_pre_enq_priority #(
    .NUM_FIFO(NUM_FIFO),
    .ID_LOG(ID_LOG),
    .RANK_LOG(RANK_LOG),
    .TIME_LOG(TIME_LOG)
) pieo_pre_enq_inst (
    // from fifos
    .fifo_id(fifo_to_push_w),
    // from parameter store
    .fifo_priority(fifo_priority),
    // from/to pieo
    .pieo_ready_for_enq(pieo_ready_for_enq),
    .pieo_enq_element(pieo_enq_element_w),
    .pieo_enq_trigger(pieo_enq_trigger_w)
);


/*
    PIEO QUEUE
*/

pieo #(
    .LIST_SIZE(LIST_SIZE),
    .RANK_LOG(RANK_LOG),
    .TIME_LOG(TIME_LOG),
    .NUM_OF_ELEMENTS_PER_SUBLIST(NUM_OF_ELEMENTS_PER_SUBLIST),      //sqrt(LIST_SIZE)
    .NUM_OF_SUBLIST(NUM_OF_SUBLIST)                                 //2*NUM_OF_ELEMENTS_PER_SUBLIST
) pieo_inst (
        .clk(clk),
        .rst(rst),
        .pieo_empty_out(pieo_empty_w),
        .start(1'b1),
        .pieo_ready_for_nxt_op_out(pieo_ready_w),
        .enqueue_f_in(pieo_enq_trigger_w),
        .f_in(pieo_enq_element_w),
        .dequeue_in(pieo_deq_trigger_w),
        .curr_time_in(curr_time),
        //.dequeue_f_in(dequeue_f_in),
        //.flow_id_in(flow_id_in),
        //.sublist_id_in(sublist_id_in),
        .deq_valid_out(pieo_deq_valid_w),
        .deq_element_out(pieo_deq_element_w)
);   


/*
    SCHEDULED FIFO BUFFER
*/

wire                post_deq_ready_w;

wire                                  buff_deq_valid_out;
wire [ID_LOG+RANK_LOG+TIME_LOG-1:0]   buff_deq_element_out;

// determine when pieo is ready for dequeue
wire                     pieo_ready_for_deq;
assign pieo_ready_for_deq = pieo_ready_w && ~fifo_to_push_valid;

sched_fifo_buffer #(
    .ELEMENT_WIDTH(ID_LOG+RANK_LOG+TIME_LOG)
) sched_fifo_buffer_inst(
    .clk(clk),
    .rst(rst),
    //// pieo interface ////
    .pieo_ready_for_deq( pieo_ready_for_deq ),
    .pieo_empty(pieo_empty_w),
    .deq_valid_in(pieo_deq_valid_w), //pieo_deq_valid_w
    .deq_element_in(pieo_deq_element_w),
    .pieo_deq_trigger_out(pieo_deq_trigger_w),
    //// post deq interface ////
    .post_deq_ready(post_deq_ready_w), //
    .deq_valid_out(buff_deq_valid_out),
    .deq_element_out(buff_deq_element_out)
);

/*
    POST DEQUEUE FUNCTION
*/

/*
pieo_post_deq_dynamic #(
    .NUM_QUEUES(NUM_FIFO),
    .TB_SCALE(TB_SCALE),
    .PKT_LEN_WIDTH(PKT_LEN_WIDTH),
    .ID_LOG(ID_LOG),
    .IDLE_TIME_CNT_WDTH(IDLE_TIME_CNT_WDTH)
) pieo_post_deq_inst (
    .clk(clk),
    .rst(rst),
    // control
    .idle_time(idle_time),
    // sched fifo buffer interface
    .post_deq_ready(post_deq_ready_w),
    .deq_valid(buff_deq_valid_out),
    .deq_element(buff_deq_element_out[ID_LOG-1 : 0]),
    // from fifos
    .fifo_tvalid(fifo_tvalid),
    .pe_tlast(pe_tlast),
    .fifo_packet_length(fifo_packet_length),
    // from parameter store
    .fifo_drr_quantum(fifo_drr_quantum),
    .fifo_enable_shaping(fifo_enable_shaping),
    .fifo_max_rate(fifo_max_rate),
    // fifo enq tracker
    .post_deq_end(post_deq_end_w),
    .tb_fifo_eligible(tb_fifo_eligible_w),
    .sel_out(sel_out),
    .en_out(en_out)
);
*/

pieo_post_deq_limit #(
    .NUM_QUEUES(NUM_FIFO),
    .TB_SCALE(TB_SCALE),
    .PKT_LEN_WIDTH(PKT_LEN_WIDTH),
    .ID_LOG(ID_LOG)
) pieo_post_deq_inst (
    .clk(clk),
    .rst(rst),
    // control
    .sched_max_rate(sched_max_rate),
    // sched fifo buffer interface
    .post_deq_ready(post_deq_ready_w),
    .deq_valid(buff_deq_valid_out),
    .deq_element(buff_deq_element_out[ID_LOG-1 : 0]),
    // from fifos
    .fifo_tvalid(fifo_tvalid),
    .pe_tlast(pe_tlast),
    .fifo_packet_length(fifo_packet_length),
    // from parameter store
    .fifo_drr_quantum(fifo_drr_quantum),
    .fifo_enable_shaping(fifo_enable_shaping),
    .fifo_max_rate(fifo_max_rate),
    // fifo enq tracker
    .post_deq_end(post_deq_end_w),
    .tb_fifo_eligible(tb_fifo_eligible_w),
    .sel_out(sel_out),
    .en_out(en_out)
);


endmodule