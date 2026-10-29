`timescale 1ns / 1ps
// gs_reply_core.v - ground-station reply timing and pulse shape
//   pair_valid_in (decoded interrogation) -> reply_scheduler (efficiency, wait fixed + range delay)
//   -> pulse_pair_core in one-shot mode (same pulse shape and spacing as the interrogation)
//   -> envelope. The modulator (x reply carrier) sits outside, in the block design, the same
//   way dme_pulse_gen's envelope feeds modulator_0 on the transmit side.
//   range_model moves the range at range_rate; the scheduler uses the range at the moment
//   each interrogation is decoded.
//   The decoder in front is a separate dme_pulse_pair_detector instance.


module gs_reply_core #(
    parameter WIDTH_CYC     = 5000,
    parameter GAP_CYC       = 35000,
    parameter ROM_FILE      = "raised_cosine_5000.mem",
    parameter MAX_RANGE_CYC = 247120         // 200 NM
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,
    input  wire        clear,
    input  wire        pair_valid_in,
    input  wire [31:0] fixed_delay,
    input  wire        range_load,     // 1-cycle strobe: range <= range_init
    input  wire [31:0] range_init,
    input  wire [31:0] range_rate,     // signed, 2^-32 cycles per cycle
    input  wire [31:0] efficiency,     // percent
    output wire [31:0] range_delay,    // current 2R/c, cycles
    output wire [11:0] envelope,       // reply envelope, unsigned 0..4095, same format as dme_pulse_gen
    output wire        reply_start,
    output wire        busy,           // waiting for or playing a reply
    output wire [31:0] reply_count,
    output wire [31:0] busy_drops
);
    wire waiting, playing;

    range_model #(.MAX_CYC(MAX_RANGE_CYC)) u_range (
        .clk(clk), .rst_n(rst_n),
        .load(range_load), .init(range_init), .rate(range_rate),
        .range_delay(range_delay)
    );

    reply_scheduler u_sched (
        .clk(clk), .rst_n(rst_n), .enable(enable), .clear(clear),
        .pair_valid_in(pair_valid_in),
        .fixed_delay(fixed_delay), .range_delay(range_delay), .efficiency(efficiency),
        .playing(playing),
        .reply_start(reply_start), .waiting(waiting),
        .reply_count(reply_count), .busy_drops(busy_drops)
    );

    pulse_pair_core #(
        .WIDTH_CYC(WIDTH_CYC), .GAP_CYC(GAP_CYC), .ROM_FILE(ROM_FILE), .ONESHOT(1)
    ) u_pulse (
        .clk(clk), .rst_n(rst_n), .enable(enable),
        .period_cyc(32'd0), .trigger(reply_start),
        .envelope(envelope), .pair_start(), .busy(playing)
    );

    assign busy = waiting || playing;
endmodule
