module wrapper_sim_only #(

    parameter IF_COUNT = 4,

    parameter AXIS_DATA_WIDTH = 128,
    parameter AXIS_KEEP_WIDTH = AXIS_DATA_WIDTH/8,
        
    parameter N_FIFO_PER_PORT=2**2,

    // AXI lite interface (application control from host)
    parameter AXIL_APP_CTRL_DATA_WIDTH = 32,
    parameter AXIL_APP_CTRL_ADDR_WIDTH = 16,
    parameter AXIL_APP_CTRL_STRB_WIDTH = (AXIL_APP_CTRL_DATA_WIDTH/8),

    // AXI lite interface (control to NIC)
    parameter AXIL_CTRL_DATA_WIDTH = 32,
    parameter AXIL_CTRL_ADDR_WIDTH = 16,
    parameter AXIL_CTRL_STRB_WIDTH = (AXIL_CTRL_DATA_WIDTH/8)

    )(
    
    input wire clk,
    input wire rst,
    
    /*
     * Ethernet (internal at interface module)
     */

    //port1
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port1_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port1_tkeep,
    output wire                                 m_axis_port1_tvalid,
    input  wire                                 m_axis_port1_tready,
    output wire                                 m_axis_port1_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port1_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port1_tkeep,
    input  wire                                 s_axis_port1_tvalid,
    output wire                                 s_axis_port1_tready,
    input  wire                                 s_axis_port1_tlast,

    //Port2
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port2_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port2_tkeep,
    output wire                                 m_axis_port2_tvalid,
    input  wire                                 m_axis_port2_tready,
    output wire                                 m_axis_port2_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port2_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port2_tkeep,
    input  wire                                 s_axis_port2_tvalid,
    output wire                                 s_axis_port2_tready,
    input  wire                                 s_axis_port2_tlast,

    //port3
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port3_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port3_tkeep,
    output wire                                 m_axis_port3_tvalid,
    input  wire                                 m_axis_port3_tready,
    output wire                                 m_axis_port3_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port3_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port3_tkeep,
    input  wire                                 s_axis_port3_tvalid,
    output wire                                 s_axis_port3_tready,
    input  wire                                 s_axis_port3_tlast,

    //port4
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port4_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port4_tkeep,
    output wire                                 m_axis_port4_tvalid,
    input  wire                                 m_axis_port4_tready,
    output wire                                 m_axis_port4_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port4_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port4_tkeep,
    input  wire                                 s_axis_port4_tvalid,
    output wire                                 s_axis_port4_tready,
    input  wire                                 s_axis_port4_tlast,

    //port5
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port5_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port5_tkeep,
    output wire                                 m_axis_port5_tvalid,
    input  wire                                 m_axis_port5_tready,
    output wire                                 m_axis_port5_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port5_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port5_tkeep,
    input  wire                                 s_axis_port5_tvalid,
    output wire                                 s_axis_port5_tready,
    input  wire                                 s_axis_port5_tlast,

    //port6
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port6_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port6_tkeep,
    output wire                                 m_axis_port6_tvalid,
    input  wire                                 m_axis_port6_tready,
    output wire                                 m_axis_port6_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port6_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port6_tkeep,
    input  wire                                 s_axis_port6_tvalid,
    output wire                                 s_axis_port6_tready,
    input  wire                                 s_axis_port6_tlast,

    //port7
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port7_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port7_tkeep,
    output wire                                 m_axis_port7_tvalid,
    input  wire                                 m_axis_port7_tready,
    output wire                                 m_axis_port7_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port7_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port7_tkeep,
    input  wire                                 s_axis_port7_tvalid,
    output wire                                 s_axis_port7_tready,
    input  wire                                 s_axis_port7_tlast,

    //port8
    output wire [AXIS_DATA_WIDTH-1:0]           m_axis_port8_tdata,
    output wire [AXIS_KEEP_WIDTH-1:0]           m_axis_port8_tkeep,
    output wire                                 m_axis_port8_tvalid,
    input  wire                                 m_axis_port8_tready,
    output wire                                 m_axis_port8_tlast,

    input  wire [AXIS_DATA_WIDTH-1:0]           s_axis_port8_tdata,
    input  wire [AXIS_KEEP_WIDTH-1:0]           s_axis_port8_tkeep,
    input  wire                                 s_axis_port8_tvalid,
    output wire                                 s_axis_port8_tready,
    input  wire                                 s_axis_port8_tlast,

    /*
     * AXI-Lite slave interface (control from host)
     */
    input  wire [AXIL_APP_CTRL_ADDR_WIDTH-1:0]            s_axil_app_ctrl_awaddr,
    input  wire [2:0]                                     s_axil_app_ctrl_awprot,
    input  wire                                           s_axil_app_ctrl_awvalid,
    output wire                                           s_axil_app_ctrl_awready,
    input  wire [AXIL_APP_CTRL_DATA_WIDTH-1:0]            s_axil_app_ctrl_wdata,
    input  wire [AXIL_APP_CTRL_STRB_WIDTH-1:0]            s_axil_app_ctrl_wstrb,
    input  wire                                           s_axil_app_ctrl_wvalid,
    output wire                                           s_axil_app_ctrl_wready,
    output wire [1:0]                                     s_axil_app_ctrl_bresp,
    output wire                                           s_axil_app_ctrl_bvalid,
    input  wire                                           s_axil_app_ctrl_bready,
    input  wire [AXIL_APP_CTRL_ADDR_WIDTH-1:0]            s_axil_app_ctrl_araddr,
    input  wire [2:0]                                     s_axil_app_ctrl_arprot,
    input  wire                                           s_axil_app_ctrl_arvalid,
    output wire                                           s_axil_app_ctrl_arready,
    output wire [AXIL_APP_CTRL_DATA_WIDTH-1:0]            s_axil_app_ctrl_rdata,
    output wire [1:0]                                     s_axil_app_ctrl_rresp,
    output wire                                           s_axil_app_ctrl_rvalid,
    input  wire                                           s_axil_app_ctrl_rready,

    /*
     * AXI-Lite master interface (control to NIC)
     */
    output wire [AXIL_CTRL_ADDR_WIDTH-1:0]                m_axil_ctrl_awaddr,
    output wire [2:0]                                     m_axil_ctrl_awprot,
    output wire                                           m_axil_ctrl_awvalid,
    input  wire                                           m_axil_ctrl_awready,
    output wire [AXIL_CTRL_DATA_WIDTH-1:0]                m_axil_ctrl_wdata,
    output wire [AXIL_CTRL_STRB_WIDTH-1:0]                m_axil_ctrl_wstrb,
    output wire                                           m_axil_ctrl_wvalid,
    input  wire                                           m_axil_ctrl_wready,
    input  wire [1:0]                                     m_axil_ctrl_bresp,
    input  wire                                           m_axil_ctrl_bvalid,
    output wire                                           m_axil_ctrl_bready,
    output wire [AXIL_CTRL_ADDR_WIDTH-1:0]                m_axil_ctrl_araddr,
    output wire [2:0]                                     m_axil_ctrl_arprot,
    output wire                                           m_axil_ctrl_arvalid,
    input  wire                                           m_axil_ctrl_arready,
    input  wire [AXIL_CTRL_DATA_WIDTH-1:0]                m_axil_ctrl_rdata,
    input  wire [1:0]                                     m_axil_ctrl_rresp,
    input  wire                                           m_axil_ctrl_rvalid,
    output wire                                           m_axil_ctrl_rready

    );

    //s_axis
    wire [AXIS_DATA_WIDTH*IF_COUNT-1:0] s_axis_tdata = {s_axis_port8_tdata,s_axis_port7_tdata,s_axis_port6_tdata,s_axis_port5_tdata,s_axis_port4_tdata,s_axis_port3_tdata,s_axis_port2_tdata,s_axis_port1_tdata};
    wire [AXIS_KEEP_WIDTH*IF_COUNT-1:0] s_axis_tkeep = {s_axis_port8_tkeep,s_axis_port7_tkeep,s_axis_port6_tkeep,s_axis_port5_tkeep,s_axis_port4_tkeep,s_axis_port3_tkeep,s_axis_port2_tkeep,s_axis_port1_tkeep};
    wire [IF_COUNT-1:0] s_axis_tvalid = {s_axis_port8_tvalid,s_axis_port7_tvalid,s_axis_port6_tvalid,s_axis_port5_tvalid,s_axis_port4_tvalid,s_axis_port3_tvalid,s_axis_port2_tvalid,s_axis_port1_tvalid};
    wire [IF_COUNT-1:0] s_axis_tlast = {s_axis_port8_tlast,s_axis_port7_tlast,s_axis_port6_tlast,s_axis_port5_tlast,s_axis_port4_tlast,s_axis_port3_tlast,s_axis_port2_tlast,s_axis_port1_tlast};

    wire [IF_COUNT-1:0] s_axis_tready;
    assign s_axis_port1_tready = s_axis_tready[0];
    assign s_axis_port2_tready = s_axis_tready[1];
    assign s_axis_port3_tready = s_axis_tready[2];
    assign s_axis_port4_tready = s_axis_tready[3];
    assign s_axis_port5_tready = s_axis_tready[4];
    assign s_axis_port6_tready = s_axis_tready[5];
    assign s_axis_port7_tready = s_axis_tready[6];
    assign s_axis_port8_tready = s_axis_tready[7];

    //m_axis
    wire [AXIS_DATA_WIDTH*IF_COUNT-1:0] m_axis_tdata;
    assign m_axis_port1_tdata = m_axis_tdata[AXIS_DATA_WIDTH-1:0];
    assign m_axis_port2_tdata = m_axis_tdata[AXIS_DATA_WIDTH*2-1-:AXIS_DATA_WIDTH];
    assign m_axis_port3_tdata = m_axis_tdata[AXIS_DATA_WIDTH*3-1-:AXIS_DATA_WIDTH];
    assign m_axis_port4_tdata = m_axis_tdata[AXIS_DATA_WIDTH*4-1-:AXIS_DATA_WIDTH];
    assign m_axis_port5_tdata = m_axis_tdata[AXIS_DATA_WIDTH*5-1-:AXIS_DATA_WIDTH];
    assign m_axis_port6_tdata = m_axis_tdata[AXIS_DATA_WIDTH*6-1-:AXIS_DATA_WIDTH];
    assign m_axis_port7_tdata = m_axis_tdata[AXIS_DATA_WIDTH*7-1-:AXIS_DATA_WIDTH];
    assign m_axis_port8_tdata = m_axis_tdata[AXIS_DATA_WIDTH*8-1-:AXIS_DATA_WIDTH];
    wire [AXIS_KEEP_WIDTH*IF_COUNT-1:0] m_axis_tkeep;
    assign m_axis_port1_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH-1:0];
    assign m_axis_port2_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*2-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port3_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*3-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port4_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*4-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port5_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*5-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port6_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*6-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port7_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*7-1-:AXIS_KEEP_WIDTH];
    assign m_axis_port8_tkeep = m_axis_tkeep[AXIS_KEEP_WIDTH*8-1-:AXIS_KEEP_WIDTH];
    wire [IF_COUNT-1:0] m_axis_tvalid;
    assign m_axis_port1_tvalid = m_axis_tvalid[0];
    assign m_axis_port2_tvalid = m_axis_tvalid[1];
    assign m_axis_port3_tvalid = m_axis_tvalid[2];
    assign m_axis_port4_tvalid = m_axis_tvalid[3];
    assign m_axis_port5_tvalid = m_axis_tvalid[4];
    assign m_axis_port6_tvalid = m_axis_tvalid[5];
    assign m_axis_port7_tvalid = m_axis_tvalid[6];
    assign m_axis_port8_tvalid = m_axis_tvalid[7];
    wire [IF_COUNT-1:0] m_axis_tlast;
    assign m_axis_port1_tlast = m_axis_tlast[0];
    assign m_axis_port2_tlast = m_axis_tlast[1];
    assign m_axis_port3_tlast = m_axis_tlast[2];
    assign m_axis_port4_tlast = m_axis_tlast[3];
    assign m_axis_port5_tlast = m_axis_tlast[4];
    assign m_axis_port6_tlast = m_axis_tlast[5];
    assign m_axis_port7_tlast = m_axis_tlast[6];
    assign m_axis_port8_tlast = m_axis_tlast[7];

    wire [IF_COUNT-1:0] m_axis_tready = {m_axis_port8_tready,m_axis_port7_tready,m_axis_port6_tready,m_axis_port5_tready,m_axis_port4_tready,m_axis_port3_tready,m_axis_port2_tready,m_axis_port1_tready};
    //wire [IF_COUNT-1:0] m_axis_tready = {IF_COUNT{1'b1}};

    mqnic_app_block#(
    .IF_COUNT(IF_COUNT),

    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
    .AXIS_KEEP_WIDTH(AXIS_KEEP_WIDTH),

    .AXIL_APP_CTRL_DATA_WIDTH(AXIL_APP_CTRL_DATA_WIDTH),
    .AXIL_APP_CTRL_ADDR_WIDTH(AXIL_APP_CTRL_ADDR_WIDTH),
    .AXIL_APP_CTRL_STRB_WIDTH(AXIL_APP_CTRL_STRB_WIDTH)

    ) mqnic_app_block_scheduler_inst (
    .clk(clk),
    .rst(rst),

    .m_axis_sync_tx_tdata     (m_axis_tdata),
    .m_axis_sync_tx_tkeep     (m_axis_tkeep),
    .m_axis_sync_tx_tvalid    (m_axis_tvalid),
    .m_axis_sync_tx_tready    (m_axis_tready),
    .m_axis_sync_tx_tlast     (m_axis_tlast),

    .s_axis_sync_rx_tdata     (s_axis_tdata),
    .s_axis_sync_rx_tkeep     (s_axis_tkeep),
    .s_axis_sync_rx_tvalid    (s_axis_tvalid),
    .s_axis_sync_rx_tready    (s_axis_tready),
    .s_axis_sync_rx_tlast     (s_axis_tlast),

    /*
    .s_axis_0_tdata		    (s_axis_sync_rx_tdata),
            .s_axis_0_tkeep		    (s_axis_sync_rx_tkeep),
            .s_axis_0_tvalid	    (s_axis_sync_rx_tvalid),
            .s_axis_0_tready	    (s_axis_sync_rx_tready),
            .s_axis_0_tlast		    (s_axis_sync_rx_tlast),
            .s_axis_0_tuser		    (METADATA_TRANSFER_EN ? s_axis_sync_rx_tuser : 0),

            .m_axis_0_tdata		    (m_axis_sync_tx_tdata),
            .m_axis_0_tkeep		    (m_axis_sync_tx_tkeep),
            .m_axis_0_tvalid	    (m_axis_sync_tx_tvalid),
            .m_axis_0_tready	    (m_axis_sync_tx_tready),
            .m_axis_0_tlast		    (m_axis_sync_tx_tlast),
            .m_axis_0_tuser		    (m_axis_sync_tx_tuser),
    */

    /*
    .m_axis_if_rx_tdata     (m_axis_tdata),
    .m_axis_if_rx_tkeep     (m_axis_tkeep),
    .m_axis_if_rx_tvalid    (m_axis_tvalid),
    .m_axis_if_rx_tready    (m_axis_tready),
    .m_axis_if_rx_tlast     (m_axis_tlast),

    .s_axis_if_rx_tdata     (s_axis_tdata),
    .s_axis_if_rx_tkeep     (s_axis_tkeep),
    .s_axis_if_rx_tvalid    (s_axis_tvalid),
    .s_axis_if_rx_tready    (s_axis_tready),
    .s_axis_if_rx_tlast     (s_axis_tlast),
    */

    .s_axil_app_ctrl_awaddr (s_axil_app_ctrl_awaddr),
    .s_axil_app_ctrl_awprot (s_axil_app_ctrl_awprot),
    .s_axil_app_ctrl_awvalid(s_axil_app_ctrl_awvalid),
    .s_axil_app_ctrl_awready(s_axil_app_ctrl_awready),
    .s_axil_app_ctrl_wdata(s_axil_app_ctrl_wdata),
    .s_axil_app_ctrl_wstrb(s_axil_app_ctrl_wstrb),
    .s_axil_app_ctrl_wvalid(s_axil_app_ctrl_wvalid),
    .s_axil_app_ctrl_wready(s_axil_app_ctrl_wready),
    .s_axil_app_ctrl_bresp(s_axil_app_ctrl_bresp),
    .s_axil_app_ctrl_bvalid(s_axil_app_ctrl_bvalid),
    .s_axil_app_ctrl_bready(s_axil_app_ctrl_bready),
    .s_axil_app_ctrl_araddr(s_axil_app_ctrl_araddr),
    .s_axil_app_ctrl_arprot(s_axil_app_ctrl_arprot),
    .s_axil_app_ctrl_arvalid(s_axil_app_ctrl_arvalid),
    .s_axil_app_ctrl_arready(s_axil_app_ctrl_arready),
    .s_axil_app_ctrl_rdata(s_axil_app_ctrl_rdata),
    .s_axil_app_ctrl_rresp(s_axil_app_ctrl_rresp),
    .s_axil_app_ctrl_rvalid(s_axil_app_ctrl_rvalid),
    .s_axil_app_ctrl_rready(s_axil_app_ctrl_rready),

    /*
     * AXI-Lite master interface (control to NIC)
     */
    .m_axil_ctrl_awaddr(m_axil_ctrl_awaddr),
    .m_axil_ctrl_awprot(m_axil_ctrl_awprot),
    .m_axil_ctrl_awvalid(m_axil_ctrl_awvalid),
    .m_axil_ctrl_awready(m_axil_ctrl_awready),
    .m_axil_ctrl_wdata(m_axil_ctrl_wdata),
    .m_axil_ctrl_wstrb(m_axil_ctrl_wstrb),
    .m_axil_ctrl_wvalid(m_axil_ctrl_wvalid),
    .m_axil_ctrl_wready(m_axil_ctrl_wready),
    .m_axil_ctrl_bresp(m_axil_ctrl_bresp),
    .m_axil_ctrl_bvalid(m_axil_ctrl_bvalid),
    .m_axil_ctrl_bready(m_axil_ctrl_bready),
    .m_axil_ctrl_araddr(m_axil_ctrl_araddr),
    .m_axil_ctrl_arprot(m_axil_ctrl_arprot),
    .m_axil_ctrl_arvalid(m_axil_ctrl_arvalid),
    .m_axil_ctrl_arready(m_axil_ctrl_arready),
    .m_axil_ctrl_rdata(m_axil_ctrl_rdata),
    .m_axil_ctrl_rresp(m_axil_ctrl_rresp),
    .m_axil_ctrl_rvalid(m_axil_ctrl_rvalid),
    .m_axil_ctrl_rready(m_axil_ctrl_rready)
    );
    endmodule