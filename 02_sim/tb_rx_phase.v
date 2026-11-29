`timescale 1ns / 1ps
// tb_rx_phase.v - does the receiver's pulse start depend on the carrier phase?
//
// The GS's DDS step is 0x1999999A instead of 429496729.6 (exact 10 MHz), so its carrier runs
// 0.009 Hz fast and its phase against our 100 MHz samples turns slowly. Any envelope that depends on
// that phase makes the measured distance wander (on the Zybo: 1..10 m, every ~10.7 s).
//
// This feeds one 7 us half-sine pulse x 10 MHz cosine (amplitude 2047, like o_gs_out) to dme_rx at
// 20 carrier phases between 0 and 36 deg (the effect repeats every 36 deg: 10 samples per period)
// and prints the cycle at which dme_rx sees the pulse start.
// PASS when the start moves by at most 1 cycle over all phases (1 cycle = 1.5 m of distance).
//
// Sources: 01_rtl/dme_rx.v, 02_sim/tb_rx_phase.v

module tb_rx_phase;
    parameter TH_HI = 6000;
    parameter TH_LO = 4000;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  signed [11:0] rx = 0;
    wire        pulse;
    wire [15:0] env;

    dme_rx dut (
        .clk(clk), .rst_n(rst_n), .enable(1'b1), .src_pulse(1'b0),
        .rx_data(rx), .rx_pulse_in(1'b0),
        .th_hi(TH_HI[15:0]), .th_lo(TH_LO[15:0]), .expected(16'd1202), .tol(16'd60),
        .window(32'd1000), .tx_p1(1'b0), .clear_done(1'b0),
        .ts_raddr(5'd0), .ts_rdata(), .env(env), .pulse(pulse), .pair_valid(),
        .win_open(), .done(), .count(), .pair_total()
    );

    integer p, n, t_rise, t_min, t_max, env_max;
    real    phi, v;
    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1;
        t_min = 1 << 30;  t_max = -1;  env_max = 0;
        for (p = 0; p < 20; p = p + 1) begin
            phi    = 6.283185307 * p / 200.0;     // 0 .. 36 deg in 1.8 deg steps
            t_rise = -1;
            for (n = 0; n < 1300; n = n + 1) begin
                @(negedge clk);
                if (n <= 700) begin
                    v  = 2047.0 * $sin(3.141592654 * n / 700.0) * $cos(6.283185307 * n / 10.0 + phi);
                    rx = (v >= 0.0) ? $rtoi(v + 0.5) : $rtoi(v - 0.5);
                end else
                    rx = 0;
                @(posedge clk); #1;
                if (pulse && t_rise < 0) t_rise = n;
                if (env > env_max) env_max = env;
            end
            $display("      phase %4.1f deg: pulse starts at cycle %0d", phi * 57.29578, t_rise);
            if (t_rise < t_min) t_min = t_rise;
            if (t_rise > t_max) t_max = t_rise;
        end
        $display("      envelope peak %0d, thresholds %0d / %0d", env_max, TH_HI, TH_LO);
        if (t_min >= 0 && t_max - t_min <= 1)
            $display("PASS  pulse start moves %0d cycle(s) with carrier phase", t_max - t_min);
        else
            $display("FAIL  pulse start moves %0d cycles with carrier phase (%0d..%0d)",
                     t_max - t_min, t_min, t_max);
        $finish;
    end
endmodule
