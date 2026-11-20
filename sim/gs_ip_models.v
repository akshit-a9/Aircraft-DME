`timescale 1ns / 1ps
// Behavioural stand-ins for the four Xilinx IPs inside the professor's groundStation, so
// tb_dme_system.v runs in plain xsim without generating IP. Simulation only.
// Configurations copied from docs/groundStationexample/src/*.xci.

// fifo_generator_0: common clock, standard FIFO (1-cycle read latency), 131072 x 1, sync reset
module fifo_generator_0 (
    input  wire       clk,
    input  wire       srst,
    input  wire [0:0] din,
    input  wire       wr_en,
    input  wire       rd_en,
    output reg  [0:0] dout,
    output wire       full,
    output wire       empty
);
    localparam DEPTH = 131072;
    reg [0:0] mem [0:DEPTH-1];
    reg [16:0] wp = 0, rp = 0;
    reg [17:0] n = 0;
    initial dout = 1'b0;
    assign full  = (n == DEPTH);
    assign empty = (n == 0);
    wire do_wr = wr_en && !full;
    wire do_rd = rd_en && !empty;
    always @(posedge clk) begin
        if (srst) begin
            wp <= 0; rp <= 0; n <= 0; dout <= 1'b0;
        end else begin
            if (do_wr) begin mem[wp] <= din; wp <= wp + 1'b1; end
            if (do_rd) begin dout <= mem[rp]; rp <= rp + 1'b1; end
            n <= n + do_wr - do_rd;
        end
    end
endmodule

// div_gen_0: 28-bit dividend / 12-bit divisor, remainder mode.
// dout = {pad4, quotient[27:0], pad4, remainder[11:0]}; the GS uses [43:16].
module div_gen_0 (
    input  wire        aclk,
    input  wire        s_axis_divisor_tvalid,
    input  wire [15:0] s_axis_divisor_tdata,
    input  wire        s_axis_dividend_tvalid,
    input  wire [31:0] s_axis_dividend_tdata,
    output reg         m_axis_dout_tvalid,
    output reg  [47:0] m_axis_dout_tdata
);
    wire [27:0] a = s_axis_dividend_tdata[27:0];
    wire [11:0] b = s_axis_divisor_tdata[11:0];
    wire [27:0] q = (b == 0) ? 28'd0 : a / b;
    wire [27:0] r = (b == 0) ? 28'd0 : a % b;
    initial begin m_axis_dout_tvalid = 1'b0; m_axis_dout_tdata = 48'd0; end
    always @(posedge aclk) begin
        m_axis_dout_tvalid <= 1'b1;
        m_axis_dout_tdata  <= {4'd0, q[27:0], 4'd0, r[11:0]};
    end
endmodule

// div_gen_1: 12-bit dividend / 8-bit divisor, remainder mode.
// dout = {pad4, quotient[11:0], remainder[7:0]}; the GS uses [19:8].
module div_gen_1 (
    input  wire        aclk,
    input  wire        s_axis_divisor_tvalid,
    input  wire [7:0]  s_axis_divisor_tdata,
    input  wire        s_axis_dividend_tvalid,
    input  wire [15:0] s_axis_dividend_tdata,
    output reg         m_axis_dout_tvalid,
    output reg  [23:0] m_axis_dout_tdata
);
    wire [11:0] a = s_axis_dividend_tdata[11:0];
    wire [7:0]  b = s_axis_divisor_tdata;
    wire [11:0] q = (b == 0) ? 12'd0 : a / b;
    wire [11:0] r = (b == 0) ? 12'd0 : a % b;
    initial begin m_axis_dout_tvalid = 1'b0; m_axis_dout_tdata = 24'd0; end
    always @(posedge aclk) begin
        m_axis_dout_tvalid <= 1'b1;
        m_axis_dout_tdata  <= {4'd0, q[11:0], r[7:0]};
    end
endmodule

// dds_compiler_0: 10 MHz cosine at 100 MHz, 12-bit, sign-extended to 16
module dds_compiler_0 (
    input  wire        aclk,
    output reg         m_axis_data_tvalid,
    output reg  [15:0] m_axis_data_tdata
);
    reg [3:0] k = 0;
    reg signed [11:0] c;
    initial begin m_axis_data_tvalid = 1'b0; m_axis_data_tdata = 16'd0; end
    always @(*) case (k)
        4'd0: c =  12'sd2047;  4'd1: c =  12'sd1656;  4'd2: c =  12'sd633;
        4'd3: c = -12'sd633;   4'd4: c = -12'sd1656;  4'd5: c = -12'sd2047;
        4'd6: c = -12'sd1656;  4'd7: c = -12'sd633;   4'd8: c =  12'sd633;
        default: c = 12'sd1656;
    endcase
    always @(posedge aclk) begin
        k <= (k == 4'd9) ? 4'd0 : k + 4'd1;
        m_axis_data_tvalid <= 1'b1;
        m_axis_data_tdata  <= {{4{c[11]}}, c};
    end
endmodule
