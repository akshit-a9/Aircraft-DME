`timescale 1ns / 1ps
// dme_rx.v - aircraft receiver with a listening window.
//
// 1. Envelope : rx_data^2 summed over the last 10 samples (one 10 MHz carrier period).
//               Or, with src_pulse = 1, the ground station's square o_gs_pulse is used directly.
// 2. Pulse    : env > th_hi starts a pulse, env < th_lo ends it (hysteresis).
// 3. Pair     : a pulse that starts expected +- tol cycles after the previous one completes a
//               valid pair. Otherwise it becomes the new P1.
// 4. Window   : tx_p1 opens a window of `window` cycles and empties the list. Every valid pair
//               inside it stores its P1 time (cycles since tx_p1) in ts[0..31]. When the window
//               closes, `done` goes high (the interrupt) until software clears it.
//
// Software reads count and ts[0 .. count-1] after `done`, before the next tx_p1.

module dme_rx (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               enable,
    input  wire               src_pulse,     // 1: use rx_pulse_in instead of the envelope
    input  wire signed [11:0] rx_data,       // GS o_gs_out
    input  wire               rx_pulse_in,   // GS o_gs_pulse
    input  wire [15:0]        th_hi,
    input  wire [15:0]        th_lo,
    input  wire [15:0]        expected,      // P1 -> P2 spacing of a reply, cycles (1202)
    input  wire [15:0]        tol,
    input  wire [31:0]        window,        // listening time after tx_p1, cycles
    input  wire               tx_p1,         // from dme_tx
    input  wire               clear_done,    // software write-1-to-clear
    input  wire [4:0]         ts_raddr,
    output wire [31:0]        ts_rdata,
    output reg  [15:0]        env,           // debug: envelope
    output reg                pulse,         // debug: inside a pulse
    output reg                pair_valid,    // 1-cycle strobe per valid pair (at P2)
    output reg                win_open,
    output reg                done,
    output reg  [5:0]         count,         // valid pairs in the last window, saturates at 63
    output reg  [31:0]        pair_total     // valid pairs since reset
);
    // ---- 1. envelope ----
    //    Sum of x^2 over the last 10 samples. For 10 samples per carrier period,
    //    sum cos^2 = 5 whatever the phase, so the envelope does not depend on the carrier phase.
    //    (A sum of |x| changes by +-5 % with the phase. The GS's DDS is 0.009 Hz off 10 MHz, so
    //    its phase turns slowly and the distance wandered 1..10 m with a 10.7 s period.)
    //    Peak at amplitude 2047: 5 * 2047^2 / 1024 = 20,460.
    //    A plain sum (not a running sum), so one bad sample can never stick in the envelope.
    reg  signed [12:0] x;
    wire signed [25:0] x2 = x * x;             // 0 .. 2^22
    reg         [12:0] sq;                     // x^2 / 1024, 0 .. 4096
    reg         [12:0] sr [0:9];
    reg         [15:0] half_a, half_b;
    integer i;
    always @(posedge clk) begin
        x  <= rx_data;
        sq <= x2[22:10];
        if (!rst_n || !enable) begin
            for (i = 0; i < 10; i = i + 1) sr[i] <= 13'd0;
            half_a <= 16'd0;
            half_b <= 16'd0;
            env    <= 16'd0;
        end else begin
            sr[0] <= sq;
            for (i = 1; i < 10; i = i + 1) sr[i] <= sr[i-1];
            half_a <= sr[0] + sr[1] + sr[2] + sr[3] + sr[4];
            half_b <= sr[5] + sr[6] + sr[7] + sr[8] + sr[9];
            env    <= half_a + half_b;
        end
    end

    // ---- 2. pulse with hysteresis ----
    reg pulse_in_q, pulse_d;
    always @(posedge clk) begin
        pulse_in_q <= rx_pulse_in;
        if (!rst_n || !enable)
            pulse <= 1'b0;
        else if (src_pulse)
            pulse <= pulse_in_q;
        else if (env > th_hi)
            pulse <= 1'b1;
        else if (env < th_lo)
            pulse <= 1'b0;
        pulse_d <= pulse;
    end
    wire rise = pulse && !pulse_d;

    // ---- 3. pair check, 4. window and timestamps ----
    reg [31:0] t_tx;        // cycles since tx_p1
    reg [15:0] t_p1;        // cycles since the last pulse started
    reg        have_p1;
    reg [31:0] p1_time;     // t_tx when the stored P1 started
    reg [31:0] win_cnt;
    reg [31:0] ts [0:31];

    wire in_gate = ({1'b0, t_p1} + tol >= {1'b0, expected}) &&
                   ({1'b0, t_p1} <= {1'b0, expected} + tol);
    wire push    = rise && have_p1 && in_gate;

    always @(posedge clk) begin
        pair_valid <= 1'b0;
        if (!rst_n) begin
            t_tx <= 32'hFFFFFFFF;  t_p1 <= 16'hFFFF;  have_p1 <= 1'b0;
            win_open <= 1'b0;  win_cnt <= 32'd0;  done <= 1'b0;
            count <= 6'd0;  pair_total <= 32'd0;
        end else begin
            t_tx <= tx_p1 ? 32'd0 : (t_tx == 32'hFFFFFFFF ? t_tx : t_tx + 32'd1);
            t_p1 <= rise  ? 16'd0 : (t_p1 == 16'hFFFF     ? t_p1 : t_p1 + 16'd1);

            if (!enable)
                have_p1 <= 1'b0;
            else if (rise) begin
                if (push) begin
                    have_p1    <= 1'b0;
                    pair_valid <= 1'b1;
                    pair_total <= pair_total + 32'd1;
                end else begin
                    have_p1 <= 1'b1;
                    p1_time <= t_tx;
                end
            end

            if (push && win_open) begin
                if (count < 6'd32) ts[count[4:0]] <= p1_time;
                if (count != 6'd63) count <= count + 6'd1;
            end

            if (tx_p1 && enable) begin
                win_open <= 1'b1;
                win_cnt  <= window;
                count    <= 6'd0;
            end else if (win_open) begin
                if (win_cnt <= 32'd1) win_open <= 1'b0;
                win_cnt <= win_cnt - 32'd1;
            end

            if (win_open && win_cnt <= 32'd1 && !(tx_p1 && enable))
                done <= 1'b1;
            else if (clear_done)
                done <= 1'b0;
        end
    end

    assign ts_rdata = ts[ts_raddr];
endmodule
