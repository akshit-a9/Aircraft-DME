`timescale 1ns / 1ps
// tb_rx_chain.v - pulse generator -> modulator -> envelope_demod -> pair_detector
// Expect one "valid pair" line per transmitted pair with spacing = 40000 cycles.
module tb_rx_chain;
    reg         clk = 0, rst_n = 0, enable = 0;
    reg  [31:0] period_cyc = 32'd100_000;   // 1000 pairs/s for a short sim
    always #5 clk = ~clk;                   // 100 MHz

    wire [11:0]        envelope;
    wire               pair_start;
    wire [15:0]        dds_tdata;
    wire               dds_tvalid;
    wire signed [11:0] mod_out;

    pulse_pair_core u_pulse (
        .clk(clk), .rst_n(rst_n), .enable(enable), .period_cyc(period_cyc),
        .envelope(envelope), .pair_start(pair_start)
    );

    dds_1mhz u_dds (
        .aclk(clk),
        .m_axis_data_tvalid(dds_tvalid),
        .m_axis_data_tdata(dds_tdata)
    );

    modulator u_mod (
        .aclk(clk), .envelope(envelope),
        .s_axis_carrier_tdata(dds_tdata), .s_axis_carrier_tvalid(dds_tvalid),
        .mod_out(mod_out)
    );

    // Receiver, with the same defaults as the IP's registers
    wire [22:0] env;
    wire        pulse, pair_valid;
    wire [31:0] pair_count, reject_count, pair_delay, last_spacing;

    envelope_demod u_demod (
        .clk(clk), .enable(enable), .rx_in(mod_out),
        .offset(12'd0), .avg_n(11'd100), .env(env)
    );

    pair_detector u_detect (
        .clk(clk), .rst_n(rst_n), .enable(enable), .clear(1'b0),
        .env(env), .th_hi(23'd71600), .th_lo(23'd58600),
        .expected(32'd40000), .tol(32'd100), .tx_p1(pair_start),
        .pulse(pulse), .pair_valid(pair_valid),
        .pair_count(pair_count), .reject_count(reject_count),
        .pair_delay(pair_delay), .last_spacing(last_spacing)
    );

    // Peak of env, to check the TH_HI / TH_LO defaults
    reg [22:0] env_peak = 0;
    always @(posedge clk) if (env > env_peak) env_peak <= env;

    always @(posedge clk)
        if (pair_valid)
            $display("%0d ns valid pair: spacing=%0d delay=%0d count=%0d rejects=%0d env_peak=%0d",
                     $time, last_spacing, pair_delay, pair_count, reject_count, env_peak);

    initial begin
        #100       rst_n  = 1;
        #100       enable = 1;
        #3_500_000 $finish;                 // 3.5 ms -> 3 pulse pairs
    end
endmodule
