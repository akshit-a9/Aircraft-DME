`timescale 1ns / 1ps
// envelope_demod.v - recovers the pulse envelope from the modulated signal
//   1) subtract DC offset   2) rectify |x|   3) moving average over avg_n samples
//   avg_n = one carrier period in clocks (100 for 1 MHz @ 100 MHz) cancels the
//   carrier ripple. env is the moving SUM (not divided by avg_n), so thresholds
//   must be set in the same units: peak ~ avg_n x 1300 for a full-scale mod_out.
//   Change avg_n only while enable is low.


module envelope_demod #(
    parameter IN_BITS  = 12,
    parameter MAX_N    = 2048,                    // buffer depth, avg_n up to MAX_N-1
    parameter AW       = $clog2(MAX_N),           // 11
    parameter SUM_BITS = IN_BITS + AW             // 23
)(
    input  wire                       clk,
    input  wire                       enable,
    input  wire signed [IN_BITS-1:0]  rx_in,
    input  wire        [IN_BITS-1:0]  offset,     // 0 for mod_out, ADC mid-scale code for an ADC
    input  wire        [AW-1:0]       avg_n,
    output reg         [SUM_BITS-1:0] env
);
    // 1) Remove DC offset. 12-bit wrap-around, so it works for signed samples
    //    (offset ~ 0) and for unsigned ADC codes (offset ~ 2048) alike.
    reg signed [IN_BITS-1:0] x;
    always @(posedge clk) x <= rx_in - offset;

    // 2) Rectify. Unsigned result, so |-2048| = 2048 still fits.
    reg [IN_BITS-1:0] mag;
    always @(posedge clk) mag <= x[IN_BITS-1] ? (~x + 1'b1) : x;

    // 3) Circular buffer holding the last avg_n samples (maps to Block RAM)
    reg [IN_BITS-1:0] buffer [0:MAX_N-1];
    reg [AW-1:0]      wr = 0;
    reg [IN_BITS-1:0] oldest, mag_d;
    always @(posedge clk) begin
        buffer[wr] <= mag;
        oldest     <= buffer[wr - avg_n];         // sample written avg_n clocks ago
        mag_d      <= mag;                        // delayed to line up with oldest
        wr         <= wr + 1'b1;
    end

    // 4) Until avg_n samples have gone in after enable, the buffer still holds
    //    old data, so treat the oldest sample as 0
    reg [AW-1:0] fill = 0;
    reg          full, enable_d;
    always @(posedge clk) begin
        if (!enable)            fill <= 0;
        else if (fill != avg_n) fill <= fill + 1'b1;
        full     <= enable && (fill == avg_n);    // lines up with oldest
        enable_d <= enable;                       // lines up with mag_d
    end

    // 5) Running sum: add the newest sample, drop the oldest
    always @(posedge clk) begin
        if (!enable_d) env <= 0;
        else           env <= env + mag_d - (full ? oldest : 0);
    end
endmodule
