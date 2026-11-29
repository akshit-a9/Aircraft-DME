`timescale 1ns / 1ps
// pair_detector.v - finds pulses in the envelope and checks that they form a pair
//   Pulse    : env rises above th_hi, ends when it falls below th_lo (hysteresis)
//   Valid pair: second pulse starts expected +- tol cycles after the first
//   pair_delay: cycles from tx_p1 (transmitted pair start) to the received first pulse
//   All times are in clock cycles (10 ns @ 100 MHz).


module pair_detector #(
    parameter ENV_BITS = 23
)(
    input  wire                clk,
    input  wire                rst_n,
    input  wire                enable,
    input  wire                clear,          // reset the counters
    input  wire [ENV_BITS-1:0] env,
    input  wire [ENV_BITS-1:0] th_hi,
    input  wire [ENV_BITS-1:0] th_lo,
    input  wire [31:0]         expected,
    input  wire [31:0]         tol,
    input  wire                tx_p1,          // 1-cycle strobe when a pair is transmitted
    output reg                 pulse,          // high while inside a pulse
    output reg                 pair_valid,     // 1-cycle strobe per valid pair
    output reg  [31:0]         pair_count,
    output reg  [31:0]         reject_count,   // pulses that did not form a pair
    output reg  [31:0]         pair_delay,
    output reg  [31:0]         last_spacing
);
    // 1) Threshold with hysteresis
    always @(posedge clk) begin
        if (!rst_n || !enable)          pulse <= 1'b0;
        else if (!pulse && env > th_hi) pulse <= 1'b1;
        else if ( pulse && env < th_lo) pulse <= 1'b0;
    end

    reg  pulse_d;
    always @(posedge clk) pulse_d <= pulse;
    wire rise = pulse && !pulse_d;               // start of a pulse

    // 2) Cycles since the last transmitted pair, and since the last first pulse
    reg [31:0] t_tx = 32'd0, t_p1 = 32'd0;
    always @(posedge clk) begin
        if (tx_p1)                   t_tx <= 32'd1;
        else if (t_tx != {32{1'b1}}) t_tx <= t_tx + 1'b1;

        if (rise)                    t_p1 <= 32'd1;
        else if (t_p1 != {32{1'b1}}) t_p1 <= t_p1 + 1'b1;
    end

    // 3) On each pulse: is it the second pulse of a pair, or a new first pulse?
    reg        have_p1;
    reg [31:0] p1_delay;
    wire       spacing_ok = (t_p1 >= expected - tol) && (t_p1 <= expected + tol);

    always @(posedge clk) begin
        pair_valid <= 1'b0;
        if (!rst_n) begin
            have_p1      <= 1'b0;
            pair_delay   <= 32'd0;
            last_spacing <= 32'd0;
        end else if (!enable) begin
            have_p1 <= 1'b0;
        end else if (rise) begin
            if (have_p1 && spacing_ok) begin     // second pulse of a valid pair
                pair_valid   <= 1'b1;
                pair_delay   <= p1_delay;
                last_spacing <= t_p1;
                have_p1      <= 1'b0;
            end else begin                       // treat it as a new first pulse
                have_p1      <= 1'b1;
                p1_delay     <= t_tx;
            end
        end
    end

    // 4) Counters
    always @(posedge clk) begin
        if (!rst_n || clear) begin
            pair_count   <= 32'd0;
            reject_count <= 32'd0;
        end else if (enable && rise) begin
            if (have_p1 && spacing_ok) pair_count   <= pair_count + 1'b1;
            else if (have_p1)          reject_count <= reject_count + 1'b1;  // earlier pulse had no partner
        end
    end
endmodule
