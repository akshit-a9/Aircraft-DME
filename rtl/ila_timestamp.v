`timescale 1ns / 1ps
// ila_timestamp.v - debug only: time since the last transmitted P1, for the ILA
//   Microseconds since pair_start (0 on the pair_start cycle itself), so the ILA shows the
//   time directly instead of sample number x decimation. Stops at 65535 us (needs >= 16 pps).


module ila_timestamp #(
    parameter TICK_CYC = 100                // cycles per microsecond at 100 MHz
)(
    input  wire        clk,
    input  wire        pair_start,
    output wire [15:0] time_us
);
    reg [15:0] us  = 16'd0;
    reg [7:0]  pre = 8'd0;

    always @(posedge clk) begin
        if (pair_start) begin
            us  <= 16'd0;
            pre <= 8'd1;                    // this cycle is the first of microsecond 0
        end else if (pre == TICK_CYC - 1) begin
            pre <= 8'd0;
            if (us != 16'hFFFF) us <= us + 1'b1;
        end else begin
            pre <= pre + 1'b1;
        end
    end

    assign time_us = pair_start ? 16'd0 : us;
endmodule
