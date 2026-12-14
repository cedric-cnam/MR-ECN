// SPDX-License-Identifier: BSD-2-Clause-Views
/*
 * Copyright (c) 2021-2023 The Regents of the University of California
 */

// Language: Verilog 2001

`resetall
`timescale 1ns / 1ps
`default_nettype none

/*
 * Application block
 */
module app_top #
(
    // Structural configuration
    parameter PORT_COUNT = 4,
    parameter IF1_ENABLE = 1,
    parameter IF2_ENABLE = 1,
    parameter METADATA_TRANSFER_EN = 0,

    // Application configuration
    parameter APP_ID = 32'h1234_2025,
    parameter APP_TYPE = 0, // 0 for nic, 1 for switch
    parameter VERSION_NUMBER = 2,
    parameter VER_ID = (APP_TYPE<<16) + VERSION_NUMBER,

    // AXI lite interface (application control from host)
    parameter AXIL_DATA_WIDTH = 32,
    parameter AXIL_ADDR_WIDTH = 16,
    parameter AXIL_STRB_WIDTH = (AXIL_DATA_WIDTH/8),

    // Ethernet interface configuration
    parameter AXIS_DATA_WIDTH       = 128,
    parameter AXIS_KEEP_WIDTH       = AXIS_DATA_WIDTH/8,
    parameter AXIS_RX_USER_WIDTH    = 1,
    parameter AXIS_TX_USER_WIDTH    = 1,

    ///////////////////////
    ///////SCHED_APP///////
    ///////////////////////

    ////////////packet_processing///////////

    //TCAM parameter
    parameter TCAM_ADDR_WIDTH = 4,
    parameter TCAM_KEY_WIDTH = 4,   // Portion of VLAN_TCI_WIDTH to retain
    parameter TCAM_DATA_WIDTH = 4,
    parameter TCAM_MASK_DISABLE = 1,
    parameter TCAM_RAM_STYLE_DATA = "block",

    parameter TCAM_RULE_WIDTH = TCAM_MASK_DISABLE ? TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH+TCAM_KEY_WIDTH : TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH+2*TCAM_KEY_WIDTH,
    parameter TCAM_RD_CONTROL = 1+TCAM_ADDR_WIDTH+TCAM_DATA_WIDTH,  // {w_tcam_res_null,w_tcam_res_addr,w_tcam_res_data}

    parameter N_RULE_MAX = 2**TCAM_ADDR_WIDTH,
    parameter DEPTH_N_RULE_MAX = $clog2(N_RULE_MAX),

    //FSM tcam management STATE
    parameter TM_N_STATE = 4,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE),
    
    //////////packet_scheduling//////////
    
    /*
    The RAMB36E2 allows access to the block RAM memory in the 36 Kb configuration. 
    This element can be configured and used as a 1-bit wide by 32K deep to an 36-bit 
    wide by 1024-bit deep true dual port RAM. This element can also be configured as 
    a 72-bit wide by 512 deep simple dual port RAM.

    FIFOs store words of 163 bits =    128 tdata + 16 tuser + 128/8 tkeep + 2 tdest + 1 tlast 
    --> we must use 3 RAMB36E2 in 72-bit mode
    --> we have 163*512 = 83456 bits of memory (10432 bytes), of which 128*512 = 65536 bits (8192 bytes) just for tdata
    --> FIFO_DEPTH should be in multiples of 8192 (2**13) to use all the available memory
    */

    // Fifo parameters
    parameter N_FIFO_PER_PORT=2**TCAM_DATA_WIDTH,
    parameter N_FIFO = PORT_COUNT*N_FIFO_PER_PORT,
    parameter FIFO_DEPTH = 2**15,
    parameter SHARED_MEM_EN = 0,
    parameter SHARED_MEM_UPSCALE_FACTOR = 2**2,
    parameter FIFO_SEL_WIDTH = $clog2(N_FIFO),

    // Parameter Store parameters
    parameter PARAM_SEL_WIDTH = 3,
    parameter PARAM_DATA_WIDTH = 16,
    parameter PRIO_WIDTH = 3,
    parameter PKT_LEN_WIDTH = 2*8,

    // MRECN paramaters
    parameter MRECN_RES_ID_WDT = 2,
    parameter MRECN_CONG_SEV_WDT = 3,

    parameter MRECN_WIDTH = 1+MRECN_RES_ID_WDT+MRECN_CONG_SEV_WDT,
    parameter MRECN_REP_PER_TRANS = AXIL_DATA_WIDTH/MRECN_WIDTH,
    parameter MRECN_TRANS_TOT = (N_FIFO/MRECN_REP_PER_TRANS) + 1,
    parameter ROUNDED_TOTAL_REPORTS = MRECN_TRANS_TOT * MRECN_REP_PER_TRANS,

    parameter PKT_CNT_WIDTH = AXIL_DATA_WIDTH
)
(
    input  wire                                           clk,
    input  wire                                           rst,

    /*
     * AXI-Lite slave interface (control from host)
     */
    input  wire [AXIL_ADDR_WIDTH-1:0]            s_axil_awaddr,
    input  wire [2:0]                            s_axil_awprot,
    input  wire                                  s_axil_awvalid,
    output wire                                  s_axil_awready,
    input  wire [AXIL_DATA_WIDTH-1:0]            s_axil_wdata,
    input  wire [AXIL_STRB_WIDTH-1:0]            s_axil_wstrb,
    input  wire                                  s_axil_wvalid,
    output wire                                  s_axil_wready,
    output wire [1:0]                            s_axil_bresp,
    output wire                                  s_axil_bvalid,
    input  wire                                  s_axil_bready,
    input  wire [AXIL_ADDR_WIDTH-1:0]            s_axil_araddr,
    input  wire [2:0]                            s_axil_arprot,
    input  wire                                  s_axil_arvalid,
    output wire                                  s_axil_arready,
    output wire [AXIL_DATA_WIDTH-1:0]            s_axil_rdata,
    output wire [1:0]                            s_axil_rresp,
    output wire                                  s_axil_rvalid,
    input  wire                                  s_axil_rready,


   /*
     * Ethernet interface
     */
    input  wire [PORT_COUNT*AXIS_DATA_WIDTH-1:0]         s_axis_1_tdata,
    input  wire [PORT_COUNT*AXIS_KEEP_WIDTH-1:0]         s_axis_1_tkeep,
    input  wire [PORT_COUNT-1:0]                         s_axis_1_tvalid,
    output wire [PORT_COUNT-1:0]                         s_axis_1_tready,
    input  wire [PORT_COUNT-1:0]                         s_axis_1_tlast,
    input  wire [PORT_COUNT*AXIS_TX_USER_WIDTH-1:0]      s_axis_1_tuser,

    output wire [PORT_COUNT*AXIS_DATA_WIDTH-1:0]         m_axis_1_tdata,
    output wire [PORT_COUNT*AXIS_KEEP_WIDTH-1:0]         m_axis_1_tkeep,
    output wire [PORT_COUNT-1:0]                         m_axis_1_tvalid,
    input  wire [PORT_COUNT-1:0]                         m_axis_1_tready,
    output wire [PORT_COUNT-1:0]                         m_axis_1_tlast,
    output wire [PORT_COUNT*AXIS_TX_USER_WIDTH-1:0]      m_axis_1_tuser,

    input  wire [PORT_COUNT*AXIS_DATA_WIDTH-1:0]         s_axis_0_tdata,
    input  wire [PORT_COUNT*AXIS_KEEP_WIDTH-1:0]         s_axis_0_tkeep,
    input  wire [PORT_COUNT-1:0]                         s_axis_0_tvalid,
    output wire [PORT_COUNT-1:0]                         s_axis_0_tready,
    input  wire [PORT_COUNT-1:0]                         s_axis_0_tlast,
    input  wire [PORT_COUNT*AXIS_RX_USER_WIDTH-1:0]      s_axis_0_tuser,

    output wire [PORT_COUNT*AXIS_DATA_WIDTH-1:0]         m_axis_0_tdata,
    output wire [PORT_COUNT*AXIS_KEEP_WIDTH-1:0]         m_axis_0_tkeep,
    output wire [PORT_COUNT-1:0]                         m_axis_0_tvalid,
    input  wire [PORT_COUNT-1:0]                         m_axis_0_tready,
    output wire [PORT_COUNT-1:0]                         m_axis_0_tlast,
    output wire [PORT_COUNT*AXIS_RX_USER_WIDTH-1:0]      m_axis_0_tuser
);

// control-driven reset
reg control_reset, control_reset_next;

// Generate local reset
reg local_rst1, local_rst2, local_rst3;
always @(posedge clk) begin
    local_rst1 <= rst | control_reset;
    local_rst2 <= rst | control_reset;
    local_rst3 <= rst | control_reset;
end

//wire axil register interface
wire [AXIL_ADDR_WIDTH-1:0]     w_reg_wr_addr;
wire [AXIL_DATA_WIDTH-1:0]     w_reg_wr_data;
wire [AXIL_STRB_WIDTH-1:0]     w_reg_wr_strb;
wire                           w_reg_wr_en;
wire                           w_reg_wr_wait;
wire                           w_reg_wr_ack;
wire [AXIL_ADDR_WIDTH-1:0]     w_reg_rd_addr;
wire                           w_reg_rd_en;
wire [AXIL_DATA_WIDTH-1:0]     w_reg_rd_data;
wire                           w_reg_rd_wait;
wire                           w_reg_rd_ack;

//wire axil register
wire [31:0] w_configurable_ipv4_address;
wire w_enable_dp;
wire w_rst_drop_counter;

wire [PORT_COUNT*32-1:0] w_drop_counter;

axil_reg_if #(
    .DATA_WIDTH(AXIL_DATA_WIDTH),
    .ADDR_WIDTH(AXIL_ADDR_WIDTH),
    .STRB_WIDTH(AXIL_STRB_WIDTH)
)
axil_reg_inst(
    .clk(clk),
    .rst(local_rst1),

    .s_axil_awaddr(s_axil_awaddr),
    .s_axil_awprot(s_axil_awprot),
    .s_axil_awvalid(s_axil_awvalid),
    .s_axil_awready(s_axil_awready),
    .s_axil_wdata(s_axil_wdata),
    .s_axil_wstrb(s_axil_wstrb),
    .s_axil_wvalid(s_axil_wvalid),
    .s_axil_wready(s_axil_wready),
    .s_axil_bresp(s_axil_bresp),
    .s_axil_bvalid(s_axil_bvalid),
    .s_axil_bready(s_axil_bready),
    .s_axil_araddr(s_axil_araddr),
    .s_axil_arprot(s_axil_arprot),
    .s_axil_arvalid(s_axil_arvalid),
    .s_axil_arready(s_axil_arready),
    .s_axil_rdata(s_axil_rdata),
    .s_axil_rresp(s_axil_rresp),
    .s_axil_rvalid(s_axil_rvalid),
    .s_axil_rready(s_axil_rready),

    .reg_wr_addr(w_reg_wr_addr),
    .reg_wr_data(w_reg_wr_data),
    .reg_wr_strb(w_reg_wr_strb),
    .reg_wr_en(w_reg_wr_en),
    .reg_wr_wait(w_reg_wr_wait),
    .reg_wr_ack(w_reg_wr_ack),
    .reg_rd_addr(w_reg_rd_addr),
    .reg_rd_en(w_reg_rd_en),
    .reg_rd_data(w_reg_rd_data),
    .reg_rd_wait(w_reg_rd_wait),
    .reg_rd_ack(w_reg_rd_ack)
);

reg                                 reg_wr_ack_reg,     reg_wr_ack_reg_next;
reg                                 reg_rd_ack_reg,     reg_rd_ack_reg_next;
reg [AXIL_DATA_WIDTH-1:0]  reg_rd_data_reg,    reg_rd_data_reg_next;

// rate divider axil
localparam IDLE_TIME_CNT_WDTH = 16;
reg [IDLE_TIME_CNT_WDTH-1:0] sched_max_rate_0, sched_max_rate_0_next, sched_max_rate_1, sched_max_rate_1_next;

// pkt counters axil
wire [PORT_COUNT*PKT_CNT_WIDTH-1:0]      axil_rx_pkt_rx_cnt,        axil_tx_pkt_rx_cnt;
wire [PORT_COUNT*PKT_CNT_WIDTH-1:0]      axil_rx_pkt_parsed_cnt,    axil_tx_pkt_parsed_cnt;
wire [PORT_COUNT*PKT_CNT_WIDTH-1:0]      axil_rx_pkt_tx_cnt,        axil_tx_pkt_tx_cnt;
reg                                      reg_axil_pkt_cnt_rst, reg_axil_pkt_cnt_rst_next;

//tcam axil

reg [PORT_COUNT-1:0]                        reg_tcam_rx_load_enable,    reg_tcam_tx_load_enable,  reg_tcam_rx_load_enable_next,  reg_tcam_tx_load_enable_next;
reg [PORT_COUNT-1:0]                        reg_tcam_rx_def_enable,     reg_tcam_tx_def_enable,   reg_tcam_rx_def_enable_next,   reg_tcam_tx_def_enable_next;
reg [PORT_COUNT-1:0]                        reg_tcam_rx_rt_enable,      reg_tcam_tx_rt_enable,    reg_tcam_rx_rt_enable_next,    reg_tcam_tx_rt_enable_next;
reg [PORT_COUNT-1:0]                        reg_tcam_rx_rd_enable,      reg_tcam_tx_rd_enable,    reg_tcam_rx_rd_enable_next,    reg_tcam_tx_rd_enable_next;
reg  [(PORT_COUNT * TCAM_RULE_WIDTH)-1:0]   reg_tcam_rx_s_axis_fifo_tdata, reg_tcam_rx_s_axis_fifo_tdata_next,
                                            reg_tcam_tx_s_axis_fifo_tdata, reg_tcam_tx_s_axis_fifo_tdata_next;

reg  [TCAM_KEY_WIDTH*PORT_COUNT-1:0]        reg_tcam_rx_rd_key, reg_tcam_rx_rd_key_next, reg_tcam_tx_rd_key, reg_tcam_tx_rd_key_next;
wire [TCAM_RD_CONTROL*PORT_COUNT-1:0]       w_tcam_rx_rd_rule, w_tcam_tx_rd_rule;  

// parameter store axil
reg                           reg_ps_rx_write_enable,  reg_ps_rx_write_enable_next,     reg_ps_tx_write_enable,  reg_ps_tx_write_enable_next;
reg [PARAM_SEL_WIDTH-1:0]     reg_ps_rx_param_select,  reg_ps_rx_param_select_next,     reg_ps_tx_param_select,  reg_ps_tx_param_select_next;
reg [FIFO_SEL_WIDTH-1:0]      reg_ps_rx_fifo_select,   reg_ps_rx_fifo_select_next,      reg_ps_tx_fifo_select,   reg_ps_tx_fifo_select_next;
reg [PARAM_DATA_WIDTH-1:0]    reg_ps_rx_wr_data,       reg_ps_rx_wr_data_next,          reg_ps_tx_wr_data,       reg_ps_tx_wr_data_next;

reg                           reg_mrecn_react_mode,    reg_mrecn_react_mode_next;

wire [N_FIFO-1:0]                                       axil_rx_mrecn_mrce,         axil_tx_mrecn_mrce;
wire [N_FIFO*MRECN_RES_ID_WDT-1:0]                      axil_rx_mrecn_res_id,       axil_tx_mrecn_res_id;
wire [N_FIFO*MRECN_CONG_SEV_WDT-1:0]                    axil_rx_mrecn_cong_sev,     axil_tx_mrecn_cong_sev;
wire [PRIO_WIDTH+1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1:0] axil_rx_ps_out,             axil_tx_ps_out;
wire [N_FIFO*PKT_CNT_WIDTH-1:0]                         axil_rx_pkt_drop_cnt,       axil_tx_pkt_drop_cnt;

wire [ROUNDED_TOTAL_REPORTS-1:0]                                       axil_rx_mrecn_mrce_padded,       axil_tx_mrecn_mrce_padded;
wire [ROUNDED_TOTAL_REPORTS*MRECN_RES_ID_WDT-1:0]                    axil_rx_mrecn_res_id_padded,     axil_tx_mrecn_res_id_padded;
wire [ROUNDED_TOTAL_REPORTS*MRECN_CONG_SEV_WDT-1:0]                  axil_rx_mrecn_cong_sev_padded,   axil_tx_mrecn_cong_sev_padded;

assign axil_rx_mrecn_mrce_padded     = {{ROUNDED_TOTAL_REPORTS-N_FIFO{1'b0}}, axil_rx_mrecn_mrce};
assign axil_rx_mrecn_res_id_padded   = {{MRECN_RES_ID_WDT*(ROUNDED_TOTAL_REPORTS-N_FIFO){1'b0}}, axil_rx_mrecn_res_id};
assign axil_rx_mrecn_cong_sev_padded = {{MRECN_CONG_SEV_WDT*(ROUNDED_TOTAL_REPORTS-N_FIFO){1'b0}}, axil_rx_mrecn_cong_sev};
assign axil_tx_mrecn_mrce_padded     = {{ROUNDED_TOTAL_REPORTS-N_FIFO{1'b0}}, axil_tx_mrecn_mrce};
assign axil_tx_mrecn_res_id_padded   = {{MRECN_RES_ID_WDT*(ROUNDED_TOTAL_REPORTS-N_FIFO){1'b0}}, axil_tx_mrecn_res_id};
assign axil_tx_mrecn_cong_sev_padded = {{MRECN_CONG_SEV_WDT*(ROUNDED_TOTAL_REPORTS-N_FIFO){1'b0}}, axil_tx_mrecn_cong_sev};

assign w_reg_wr_wait = 1'b0;
assign w_reg_wr_ack = reg_wr_ack_reg;
assign w_reg_rd_data = reg_rd_data_reg;
assign w_reg_rd_wait = 1'b0;
assign w_reg_rd_ack = reg_rd_ack_reg;

always @(posedge clk) begin
    if (local_rst1) begin
        // AXIL Interface
        reg_wr_ack_reg              <= 1'b0;
        reg_rd_ack_reg              <= 1'b0;
        reg_rd_data_reg             <= {AXIL_DATA_WIDTH{1'b0}};
        // Control-driven reset
        control_reset               <= 1'b0;
        // Rate dividers
        sched_max_rate_0            <= 15;
        sched_max_rate_1            <= 15;
        // Pkt Counters
        reg_axil_pkt_cnt_rst        <= 1'b0;
        // TCAM Manager Interface - RX
        reg_tcam_rx_load_enable         <= 0;
        reg_tcam_rx_def_enable          <= 0;
        reg_tcam_rx_rt_enable           <= 0;
        reg_tcam_rx_rd_enable           <= 0;
        reg_tcam_rx_s_axis_fifo_tdata   <= 0;
        reg_tcam_rx_rd_key              <= 0;
        // TCAM Manager Interface - TX
        reg_tcam_tx_load_enable         <= 0;
        reg_tcam_tx_def_enable          <= 0;
        reg_tcam_tx_rt_enable           <= 0;
        reg_tcam_tx_rd_enable           <= 0;
        reg_tcam_tx_s_axis_fifo_tdata   <= 0;
        reg_tcam_tx_rd_key              <= 0;
        // Parameter Store interface
        reg_ps_rx_write_enable      <= 0;
        reg_ps_rx_fifo_select       <= 0;
        reg_ps_rx_param_select      <= 0;
        reg_ps_rx_wr_data           <= 0;
        reg_ps_tx_write_enable      <= 0;
        reg_ps_tx_fifo_select       <= 0;
        reg_ps_tx_param_select      <= 0;
        reg_ps_tx_wr_data           <= 0;
        reg_mrecn_react_mode        <= 0;
    end else begin
        // Control-driven reset
        control_reset               <= control_reset_next;
        // AXIL Interface
        reg_wr_ack_reg              <= reg_wr_ack_reg_next;
        reg_rd_ack_reg              <= reg_rd_ack_reg_next;
        reg_rd_data_reg             <= reg_rd_data_reg_next;
        // Rate dividers
        sched_max_rate_0         <= sched_max_rate_0_next;
        sched_max_rate_1         <= sched_max_rate_1_next;
        // Pkt Counters
        reg_axil_pkt_cnt_rst        <= reg_axil_pkt_cnt_rst_next;
        // TCAM Manager Interface - RX
        reg_tcam_rx_load_enable         <= reg_tcam_rx_load_enable_next;
        reg_tcam_rx_def_enable          <= reg_tcam_rx_def_enable_next;
        reg_tcam_rx_rt_enable           <= reg_tcam_rx_rt_enable_next;
        reg_tcam_rx_rd_enable           <= reg_tcam_rx_rd_enable_next;
        reg_tcam_rx_s_axis_fifo_tdata   <= reg_tcam_rx_s_axis_fifo_tdata_next;
        reg_tcam_rx_rd_key              <= reg_tcam_rx_rd_key_next;
        // TCAM Manager Interface - TX
        reg_tcam_tx_load_enable         <= reg_tcam_tx_load_enable_next;
        reg_tcam_tx_def_enable          <= reg_tcam_tx_def_enable_next;
        reg_tcam_tx_rt_enable           <= reg_tcam_tx_rt_enable_next;
        reg_tcam_tx_rd_enable           <= reg_tcam_tx_rd_enable_next;
        reg_tcam_tx_s_axis_fifo_tdata   <= reg_tcam_tx_s_axis_fifo_tdata_next;
        reg_tcam_tx_rd_key              <= reg_tcam_tx_rd_key_next;
        // Parameter Store interface
        reg_ps_rx_write_enable         <= reg_ps_rx_write_enable_next;
        reg_ps_rx_fifo_select          <= reg_ps_rx_fifo_select_next;
        reg_ps_rx_param_select         <= reg_ps_rx_param_select_next;
        reg_ps_rx_wr_data              <= reg_ps_rx_wr_data_next;
        reg_ps_tx_write_enable         <= reg_ps_tx_write_enable_next;
        reg_ps_tx_fifo_select          <= reg_ps_tx_fifo_select_next;
        reg_ps_tx_param_select         <= reg_ps_tx_param_select_next;
        reg_ps_tx_wr_data              <= reg_ps_tx_wr_data_next;
        reg_mrecn_react_mode           <= reg_mrecn_react_mode_next;
    end
end

integer i,j,port_idx;
always @(*) begin
    reg_wr_ack_reg_next  = 1'b0;
    reg_rd_ack_reg_next  = 1'b0;
    reg_rd_data_reg_next = {AXIL_DATA_WIDTH{1'b0}};

    control_reset_next                  = 1'b0;

    sched_max_rate_0_next                   = sched_max_rate_0;
    sched_max_rate_1_next                   = sched_max_rate_1;

    reg_axil_pkt_cnt_rst_next           = local_rst1;

    reg_tcam_rx_load_enable_next        = 0;
    reg_tcam_rx_def_enable_next         = 0;
    reg_tcam_rx_rt_enable_next          = 0;
    reg_tcam_rx_rd_enable_next          = 0;
    reg_tcam_rx_s_axis_fifo_tdata_next  = reg_tcam_rx_s_axis_fifo_tdata;
    reg_tcam_rx_rd_key_next             = reg_tcam_rx_rd_key;
    reg_tcam_tx_load_enable_next        = 0;
    reg_tcam_tx_def_enable_next         = 0;
    reg_tcam_tx_rt_enable_next          = 0;
    reg_tcam_tx_rd_enable_next          = 0;
    reg_tcam_tx_s_axis_fifo_tdata_next  = reg_tcam_tx_s_axis_fifo_tdata;
    reg_tcam_tx_rd_key_next             = reg_tcam_tx_rd_key;

    reg_ps_rx_write_enable_next         = 0;
    reg_ps_rx_fifo_select_next          = reg_ps_rx_fifo_select;
    reg_ps_rx_param_select_next         = reg_ps_rx_param_select;
    reg_ps_rx_wr_data_next              = reg_ps_rx_wr_data;
    reg_ps_tx_write_enable_next         = 0;
    reg_ps_tx_fifo_select_next          = reg_ps_tx_fifo_select;
    reg_ps_tx_param_select_next         = reg_ps_tx_param_select;
    reg_ps_tx_wr_data_next              = reg_ps_tx_wr_data;
    reg_mrecn_react_mode_next           = reg_mrecn_react_mode;

    // write operation
    if (w_reg_wr_en && !reg_wr_ack_reg) begin
        reg_wr_ack_reg_next = 1'b1;
        // APP Control
        if (w_reg_wr_addr[15:12] == 4'h0) begin
            case (w_reg_wr_addr[7:0])
                8'h04: control_reset_next = w_reg_wr_data[0];
                8'h08: sched_max_rate_0_next = w_reg_wr_data[IDLE_TIME_CNT_WDTH-1:0];
                8'h10: sched_max_rate_1_next = w_reg_wr_data[IDLE_TIME_CNT_WDTH-1:0];
            endcase
        end
        // TCAM Manager interface
        for (port_idx = 0; port_idx < PORT_COUNT; port_idx = port_idx + 1) begin    // Decode port address
            if ( (w_reg_wr_addr[15:12] == port_idx+1) && (w_reg_wr_addr[11] == 1'b0) ) begin
                case (w_reg_wr_addr[7:0])
                    8'h00: reg_tcam_rx_load_enable_next[port_idx]             = w_reg_wr_data[0];
                    8'h04: reg_tcam_rx_def_enable_next[port_idx]              = w_reg_wr_data[0];
                    8'h08: reg_tcam_rx_rt_enable_next[port_idx]               = w_reg_wr_data[0]; 
                    8'h10: reg_tcam_rx_s_axis_fifo_tdata_next[(port_idx+1)*TCAM_RULE_WIDTH-1-:TCAM_RULE_WIDTH] = w_reg_wr_data[TCAM_RULE_WIDTH-1:0];
                    8'h20: begin
                        reg_tcam_rx_rd_key_next[(port_idx+1)*TCAM_KEY_WIDTH-1 -: TCAM_KEY_WIDTH] = w_reg_wr_data[TCAM_KEY_WIDTH-1:0];
                        reg_tcam_rx_rd_enable_next[port_idx]                                     = w_reg_wr_data[TCAM_KEY_WIDTH];
                    end
                    default: ;
                endcase
            end
            if ( (w_reg_wr_addr[15:12] == port_idx+1) && (w_reg_wr_addr[11] == 1'b1) ) begin
                case (w_reg_wr_addr[7:0])
                    8'h00: reg_tcam_tx_load_enable_next[port_idx]             = w_reg_wr_data[0];
                    8'h04: reg_tcam_tx_def_enable_next[port_idx]              = w_reg_wr_data[0];
                    8'h08: reg_tcam_tx_rt_enable_next[port_idx]               = w_reg_wr_data[0]; 
                    8'h10: reg_tcam_tx_s_axis_fifo_tdata_next[(port_idx+1)*TCAM_RULE_WIDTH-1-:TCAM_RULE_WIDTH] = w_reg_wr_data[TCAM_RULE_WIDTH-1:0];
                    8'h20: begin
                        reg_tcam_tx_rd_key_next[(port_idx+1)*TCAM_KEY_WIDTH-1 -: TCAM_KEY_WIDTH] = w_reg_wr_data[TCAM_KEY_WIDTH-1:0];
                        reg_tcam_tx_rd_enable_next[port_idx]                                     = w_reg_wr_data[TCAM_KEY_WIDTH];
                    end
                    default: ;
                endcase
            end
        end  
        // Parameter Store interface
        if (w_reg_wr_addr[15:10] == {4'h9,2'b10}) begin
            reg_ps_tx_write_enable_next = w_reg_wr_data[AXIL_DATA_WIDTH-1                                   -: 1];
            reg_ps_tx_fifo_select_next  = w_reg_wr_data[AXIL_DATA_WIDTH-2                                   -: FIFO_SEL_WIDTH];
            reg_ps_tx_param_select_next = w_reg_wr_data[AXIL_DATA_WIDTH-2-FIFO_SEL_WIDTH                    -: PARAM_SEL_WIDTH];
            reg_ps_tx_wr_data_next      = w_reg_wr_data[AXIL_DATA_WIDTH-2-FIFO_SEL_WIDTH-PARAM_SEL_WIDTH    -: PARAM_DATA_WIDTH];
        end 
        if (w_reg_wr_addr[15:10] == {4'h9,2'b00}) begin
            reg_ps_rx_write_enable_next = w_reg_wr_data[AXIL_DATA_WIDTH-1                                   -: 1];
            reg_ps_rx_fifo_select_next  = w_reg_wr_data[AXIL_DATA_WIDTH-2                                   -: FIFO_SEL_WIDTH];
            reg_ps_rx_param_select_next = w_reg_wr_data[AXIL_DATA_WIDTH-2-FIFO_SEL_WIDTH                    -: PARAM_SEL_WIDTH];
            reg_ps_rx_wr_data_next      = w_reg_wr_data[AXIL_DATA_WIDTH-2-FIFO_SEL_WIDTH-PARAM_SEL_WIDTH    -: PARAM_DATA_WIDTH];
        end
        if (w_reg_wr_addr[15:10] == {4'h9,2'b01}) begin
            reg_mrecn_react_mode_next = w_reg_wr_data[0];
        end
        // Pkt Counters interface
        if (w_reg_wr_addr[15:12] == 4'hc) begin
            reg_axil_pkt_cnt_rst_next = 1'b1;
        end
    end
    
    // read operation
    if (w_reg_rd_en && !reg_rd_ack_reg) begin
        reg_rd_ack_reg_next = 1'b1;
        // APP Info
        if (w_reg_rd_addr[15:12] == 4'h0) begin
            case (w_reg_rd_addr[11:0])
                12'h000: reg_rd_data_reg_next = APP_ID;
                12'h004: reg_rd_data_reg_next = VER_ID;
                12'h008: reg_rd_data_reg_next = TCAM_ADDR_WIDTH;
                12'h00c: reg_rd_data_reg_next = TCAM_KEY_WIDTH;
                12'h010: reg_rd_data_reg_next = TCAM_DATA_WIDTH;
                12'h014: reg_rd_data_reg_next = TCAM_MASK_DISABLE;
                12'h018: reg_rd_data_reg_next = FIFO_DEPTH;
            endcase
        end 
        // TCAM Manager interface
        for (port_idx = 0; port_idx < PORT_COUNT; port_idx = port_idx + 1) begin    // Decode port address
            if (w_reg_rd_addr[15:12] == port_idx+1) begin
                case (w_reg_rd_addr[7:0])
                    8'h04: reg_rd_data_reg_next = w_tcam_rx_rd_rule  [(port_idx+1)*TCAM_RD_CONTROL-1 -: TCAM_RD_CONTROL];
                    8'h08: reg_rd_data_reg_next = w_tcam_tx_rd_rule  [(port_idx+1)*TCAM_RD_CONTROL-1 -: TCAM_RD_CONTROL];
                    default: ;
                endcase
            end
        end
        // Parameter Store interface - PS
        if (w_reg_rd_addr[15:10] == {4'h9,2'b10}) begin
            case (reg_ps_tx_param_select)
                0 : reg_rd_data_reg_next = axil_tx_ps_out[PRIO_WIDTH+1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PRIO_WIDTH];           
                1 : reg_rd_data_reg_next = axil_tx_ps_out[1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: 1];
                2 : reg_rd_data_reg_next = axil_tx_ps_out[3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                3 : reg_rd_data_reg_next = axil_tx_ps_out[2*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                4 : reg_rd_data_reg_next = axil_tx_ps_out[1*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                5 : reg_rd_data_reg_next = axil_tx_ps_out[(MRECN_WIDTH+1)-1 -: (MRECN_WIDTH+1)];
                default: ;
            endcase
        end
        if (w_reg_rd_addr[15:10] == {4'h9,2'b00}) begin
            case (reg_ps_rx_param_select)
                0 : reg_rd_data_reg_next = axil_rx_ps_out[PRIO_WIDTH+1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PRIO_WIDTH];           
                1 : reg_rd_data_reg_next = axil_rx_ps_out[1+3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: 1];
                2 : reg_rd_data_reg_next = axil_rx_ps_out[3*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                3 : reg_rd_data_reg_next = axil_rx_ps_out[2*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                4 : reg_rd_data_reg_next = axil_rx_ps_out[1*PKT_LEN_WIDTH+(MRECN_WIDTH+1)-1 -: PKT_LEN_WIDTH];
                5 : reg_rd_data_reg_next = axil_rx_ps_out[(MRECN_WIDTH+1)-1 -: (MRECN_WIDTH+1)];
                default: ;
            endcase
        end
        if (w_reg_rd_addr[15:10] == {4'h9,2'b01}) begin
            reg_rd_data_reg_next = reg_mrecn_react_mode;
        end
        // Parameter Store interface - MRECN
        if (w_reg_rd_addr[15:11] == {4'ha,1'b1}) begin
            j = w_reg_rd_addr[$clog2(MRECN_TRANS_TOT)+2 :2];
            for (i = 0; i < MRECN_REP_PER_TRANS; i = i + 1) begin
                reg_rd_data_reg_next[MRECN_WIDTH*(1+i)-1 -: MRECN_WIDTH] 
                    = {axil_tx_mrecn_mrce_padded[(j*MRECN_REP_PER_TRANS) + i],
                       axil_tx_mrecn_res_id_padded[(j*MRECN_REP_PER_TRANS*MRECN_RES_ID_WDT) + MRECN_RES_ID_WDT*(1+i)-1 -: MRECN_RES_ID_WDT],
                       axil_tx_mrecn_cong_sev_padded[(j*MRECN_REP_PER_TRANS*MRECN_CONG_SEV_WDT) + MRECN_CONG_SEV_WDT*(1+i)-1 -: MRECN_CONG_SEV_WDT]};
            end
        end
        if (w_reg_rd_addr[15:11] == {4'ha,1'b0}) begin
            j = w_reg_rd_addr[$clog2(MRECN_TRANS_TOT)+2 :2];
            for (i = 0; i < MRECN_REP_PER_TRANS; i = i + 1) begin
                reg_rd_data_reg_next[MRECN_WIDTH*(1+i)-1 -: MRECN_WIDTH] 
                    = {axil_rx_mrecn_mrce_padded[(j*MRECN_REP_PER_TRANS) + i],
                       axil_rx_mrecn_res_id_padded[(j*MRECN_REP_PER_TRANS*MRECN_RES_ID_WDT) + MRECN_RES_ID_WDT*(1+i)-1 -: MRECN_RES_ID_WDT],
                       axil_rx_mrecn_cong_sev_padded[(j*MRECN_REP_PER_TRANS*MRECN_CONG_SEV_WDT) + MRECN_CONG_SEV_WDT*(1+i)-1 -: MRECN_CONG_SEV_WDT]};
            end
        end
        // Parameter Store interface - Pkt Drop Count
        if (w_reg_rd_addr[15:11] == {4'hb,1'b1}) begin
            j = w_reg_rd_addr[FIFO_SEL_WIDTH+2 :2];
            reg_rd_data_reg_next = axil_tx_pkt_drop_cnt[PKT_CNT_WIDTH*(1+j)-1 -: PKT_CNT_WIDTH];
        end
        if (w_reg_rd_addr[15:11] == {4'hb,1'b0}) begin
            j = w_reg_rd_addr[FIFO_SEL_WIDTH+2 :2];
            reg_rd_data_reg_next = axil_rx_pkt_drop_cnt[PKT_CNT_WIDTH*(1+j)-1 -: PKT_CNT_WIDTH];
        end
        // Pkt Counters interface
        if (w_reg_rd_addr[15:11] == {4'hc,1'b1}) begin
            case (w_reg_rd_addr[10:9])
                2'b00: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_tx_pkt_rx_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end 
                2'b01: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_tx_pkt_parsed_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end
                2'b10: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_tx_pkt_tx_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end
                default: ; 
            endcase
        end
        if (w_reg_rd_addr[15:11] == {4'hc,1'b0}) begin
            case (w_reg_rd_addr[10:9])
                2'b00: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_rx_pkt_rx_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end 
                2'b01: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_rx_pkt_parsed_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end
                2'b10: begin
                    j = w_reg_rd_addr[$clog2(PORT_COUNT-1)+2:2];
                    reg_rd_data_reg_next = axil_rx_pkt_tx_cnt[(1+j)*PKT_CNT_WIDTH -1 -: PKT_CNT_WIDTH];
                end
                default: ; 
            endcase
        end
    end
end


/*
 *  Schedulers
 */

generate
    if (IF1_ENABLE) begin : direction_0

        // Scheduler App
        top_scheduler #(        
            .PORT_COUNT_S(PORT_COUNT),
            .PORT_COUNT_M(PORT_COUNT),

            .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
            .AXIS_KEEP_WIDTH(AXIS_KEEP_WIDTH),
            .AXIS_ID_ENABLE(METADATA_TRANSFER_EN),
            .AXIS_ID_WIDTH(AXIS_RX_USER_WIDTH),

            .TCAM_ADDR_WIDTH(TCAM_ADDR_WIDTH),
            .TCAM_KEY_WIDTH(TCAM_KEY_WIDTH),
            .TCAM_DATA_WIDTH(TCAM_DATA_WIDTH),
            .TCAM_MASK_DISABLE(TCAM_MASK_DISABLE),
            .TCAM_RAM_STYLE_DATA(TCAM_RAM_STYLE_DATA),

            .TCAM_RULE_WIDTH(TCAM_RULE_WIDTH),
            
            .PRIO_WIDTH(PRIO_WIDTH),
            .N_FIFO_PER_PORT(N_FIFO_PER_PORT),
            .SHARED_MEM_EN(SHARED_MEM_EN),
            .SHARED_MEM_UPSCALE_FACTOR(SHARED_MEM_UPSCALE_FACTOR),
            .TDEST_WIDTH($clog2(N_FIFO_PER_PORT)),
            .FIFO_DEPTH(FIFO_DEPTH),
            .IDLE_TIME_CNT_WDTH(IDLE_TIME_CNT_WDTH)
        )
        top_scheduler_0 (
            .clk(clk),
            .rst(local_rst2),

            .m_axis_top_scheduler_tdata     (m_axis_0_tdata),
            .m_axis_top_scheduler_tkeep     (m_axis_0_tkeep),
            .m_axis_top_scheduler_tvalid    (m_axis_0_tvalid),
            .m_axis_top_scheduler_tready    (m_axis_0_tready),
            .m_axis_top_scheduler_tlast     (m_axis_0_tlast),
            .m_axis_top_scheduler_tid       (m_axis_0_tuser),

            .s_axis_top_scheduler_tdata     (s_axis_0_tdata),
            .s_axis_top_scheduler_tkeep     (s_axis_0_tkeep),
            .s_axis_top_scheduler_tvalid    (s_axis_0_tvalid),
            .s_axis_top_scheduler_tready    (s_axis_0_tready),
            .s_axis_top_scheduler_tlast     (s_axis_0_tlast),
            .s_axis_top_scheduler_tid       (s_axis_0_tuser),

            .axil_pkt_rx_cnt(axil_rx_pkt_rx_cnt),
            .axil_pkt_parsed_cnt(axil_rx_pkt_parsed_cnt),
            .axil_pkt_tx_cnt(axil_rx_pkt_tx_cnt),
            .axil_pkt_cnt_rst(reg_axil_pkt_cnt_rst),

            .sched_max_rate(sched_max_rate_0),

            .load_enable(   reg_tcam_rx_load_enable),
            .def_enable(    reg_tcam_rx_def_enable),
            .rt_enable(     reg_tcam_rx_rt_enable),
            .rd_enable(     reg_tcam_rx_rd_enable),
            
            .axil_tcam_rd_key(reg_tcam_rx_rd_key),
            .s_axis_tcam_fifo_tdata(reg_tcam_rx_s_axis_fifo_tdata),
            .axil_tcam_rd_rule(w_tcam_rx_rd_rule),

            .axil_ps_write_enable(reg_ps_rx_write_enable),
            .axil_ps_param_select(reg_ps_rx_param_select),
            .axil_ps_fifo_select(reg_ps_rx_fifo_select),
            .axil_ps_wr_data(reg_ps_rx_wr_data),
            .axil_mrecn_react_mode(reg_mrecn_react_mode),
            .axil_mrecn_mrce(axil_rx_mrecn_mrce),
            .axil_mrecn_res_id(axil_rx_mrecn_res_id),
            .axil_mrecn_cong_sev(axil_rx_mrecn_cong_sev),
            .axil_ps_out(axil_rx_ps_out),
            .axil_pkt_drop_cnt(axil_rx_pkt_drop_cnt)
        );
    end

    if (IF2_ENABLE) begin : direction_1

        top_scheduler #(        
            .PORT_COUNT_S(PORT_COUNT),
            .PORT_COUNT_M(PORT_COUNT),

            .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
            .AXIS_KEEP_WIDTH(AXIS_KEEP_WIDTH),
            .AXIS_ID_ENABLE(METADATA_TRANSFER_EN),
            .AXIS_ID_WIDTH(AXIS_TX_USER_WIDTH),

            .TCAM_ADDR_WIDTH(TCAM_ADDR_WIDTH),
            .TCAM_KEY_WIDTH(TCAM_KEY_WIDTH),
            .TCAM_DATA_WIDTH(TCAM_DATA_WIDTH),
            .TCAM_MASK_DISABLE(TCAM_MASK_DISABLE),
            .TCAM_RAM_STYLE_DATA(TCAM_RAM_STYLE_DATA),

            .TCAM_RULE_WIDTH(TCAM_RULE_WIDTH),
            
            .PRIO_WIDTH(PRIO_WIDTH),
            .N_FIFO_PER_PORT(N_FIFO_PER_PORT),
            .SHARED_MEM_EN(SHARED_MEM_EN),
            .SHARED_MEM_UPSCALE_FACTOR(SHARED_MEM_UPSCALE_FACTOR),
            .TDEST_WIDTH($clog2(N_FIFO_PER_PORT)),
            .FIFO_DEPTH(FIFO_DEPTH),
            .IDLE_TIME_CNT_WDTH(IDLE_TIME_CNT_WDTH)
        )
        top_scheduler_1 (
            .clk(clk),
            .rst(local_rst3),

            .m_axis_top_scheduler_tdata     (m_axis_1_tdata),
            .m_axis_top_scheduler_tkeep     (m_axis_1_tkeep),
            .m_axis_top_scheduler_tvalid    (m_axis_1_tvalid),
            .m_axis_top_scheduler_tready    (m_axis_1_tready),
            .m_axis_top_scheduler_tlast     (m_axis_1_tlast),
            .m_axis_top_scheduler_tid       (m_axis_1_tuser),

            .s_axis_top_scheduler_tdata     (s_axis_1_tdata),
            .s_axis_top_scheduler_tkeep     (s_axis_1_tkeep),
            .s_axis_top_scheduler_tvalid    (s_axis_1_tvalid),
            .s_axis_top_scheduler_tready    (s_axis_1_tready),
            .s_axis_top_scheduler_tlast     (s_axis_1_tlast),
            .s_axis_top_scheduler_tid       (s_axis_1_tuser),

            .axil_pkt_rx_cnt(axil_tx_pkt_rx_cnt),
            .axil_pkt_parsed_cnt(axil_tx_pkt_parsed_cnt),
            .axil_pkt_tx_cnt(axil_tx_pkt_tx_cnt),
            .axil_pkt_cnt_rst(reg_axil_pkt_cnt_rst),

            .sched_max_rate(sched_max_rate_1),

            .load_enable(   reg_tcam_tx_load_enable),
            .def_enable(    reg_tcam_tx_def_enable),
            .rt_enable(     reg_tcam_tx_rt_enable),
            .rd_enable(     reg_tcam_tx_rd_enable),
            
            .axil_tcam_rd_key(reg_tcam_tx_rd_key),
            .s_axis_tcam_fifo_tdata(reg_tcam_tx_s_axis_fifo_tdata),
            .axil_tcam_rd_rule(w_tcam_tx_rd_rule),

            .axil_ps_write_enable(reg_ps_tx_write_enable),
            .axil_ps_param_select(reg_ps_tx_param_select),
            .axil_ps_fifo_select(reg_ps_tx_fifo_select),
            .axil_ps_wr_data(reg_ps_tx_wr_data),
            .axil_mrecn_react_mode(reg_mrecn_react_mode),
            .axil_mrecn_mrce(axil_tx_mrecn_mrce),
            .axil_mrecn_res_id(axil_tx_mrecn_res_id),
            .axil_mrecn_cong_sev(axil_tx_mrecn_cong_sev),
            .axil_ps_out(axil_tx_ps_out),
            .axil_pkt_drop_cnt(axil_tx_pkt_drop_cnt)
        );
    end
endgenerate

endmodule
`resetall