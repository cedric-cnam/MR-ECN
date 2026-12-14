module init_rst_tcam #(
    // tcam
    parameter TCAM_ADDR_WIDTH = 4,
    parameter TCAM_KEY_WIDTH = 4,
    parameter TCAM_DATA_WIDTH = 4,
    parameter TCAM_MASK_DISABLE = 0,
    parameter TCAM_RAM_STYLE_DATA = "block",

    //FSM_TM_STATE
    parameter TM_N_STATE = 5,
    parameter TM_STATE_WIDTH = $clog2(TM_N_STATE),

    parameter TM_IDLE        = 0,
    parameter TM_RT          = 1,
    parameter TM_DEF         = 2,
    parameter TM_FIFO_LOAD   = 3,
    parameter TM_CLEAR       = 4,

    //BRAM default parameter
    parameter TCAM_RULE_WIDTH = TCAM_ADDR_WIDTH+TCAM_KEY_WIDTH*2+TCAM_DATA_WIDTH,
    parameter TCAM_N_RULE_INIT = 3,
    parameter TCAM_RULE_INIT_DEPTH = $clog2(TCAM_N_RULE_INIT)
)
(
    input wire clk,
    input wire rst,

    output reg [TCAM_ADDR_WIDTH-1:0] init_set_addr=0,
    output reg [TCAM_DATA_WIDTH-1:0] init_set_data=0,
    output reg [TCAM_KEY_WIDTH-1:0] init_set_key=0,
    output reg [TCAM_KEY_WIDTH-1:0] init_set_xmask=0,
    output reg init_set_clear=0,
    output reg init_set_valid=0,

    output reg end_init_tcam=0,

    input wire [TM_STATE_WIDTH-1:0] tm_state
);

    reg [TCAM_RULE_WIDTH-1:0] mem [0:TCAM_N_RULE_INIT-1];

    reg [TCAM_RULE_INIT_DEPTH:0] count = 0;
    reg [TCAM_RULE_INIT_DEPTH:0] next_count = 0;

    initial begin
        $readmemb("../mqnic_core/simulation_rules/default_rule_down.mem", mem);
    end

    // Synchrone block
    always @(posedge clk) begin
        if (rst == 1'b1) begin
            count <= 0;
        end else begin
            count <= next_count;
        end
    end

    // Combinational block
    always @(*) begin
        if (tm_state==TM_DEF)begin            
            if (count == TCAM_N_RULE_INIT) begin
                end_init_tcam <= 1'b1;
                next_count <= count;

                init_set_valid <= 1'b0;

                init_set_addr <= 0;
                init_set_data <= 0;
                init_set_key <= 0;
                init_set_xmask <= 0;
                init_set_clear <= 0;
            end else begin
                next_count <= count + 1;
                end_init_tcam <= 1'b0;

                init_set_valid <= 1'b1;

                init_set_addr  <= mem[count][TCAM_RULE_WIDTH-1                                                  -:TCAM_ADDR_WIDTH];
                init_set_data  <= mem[count][TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-1                                  -:TCAM_DATA_WIDTH];
                init_set_key   <= mem[count][TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-1                  -:TCAM_KEY_WIDTH];
                init_set_xmask <= mem[count][TCAM_RULE_WIDTH-TCAM_ADDR_WIDTH-TCAM_DATA_WIDTH-TCAM_KEY_WIDTH-1   -:TCAM_KEY_WIDTH];
            end
        end
        else begin
            end_init_tcam <= 1'b0;
            next_count <= 0;

            init_set_valid <= 1'b0;

            init_set_addr <= 0;
            init_set_data <= 0;
            init_set_key <= 0;
            init_set_xmask <= 0;
            init_set_clear <= 0;
        end
    end
endmodule
