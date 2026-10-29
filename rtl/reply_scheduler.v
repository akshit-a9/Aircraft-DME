`timescale 1ns / 1ps
// reply_scheduler.v - ground-station reply timing
//   On each decoded interrogation (pair_valid_in) while idle, wait fixed_delay + range_delay
//   cycles, then pulse reply_start for one cycle.
//     fixed_delay : transponder reply delay (5000 = 50 us after the decoded P2)
//     range_delay : 2R/c, the distance model (1235.6 cycles per NM)
//   An interrogation that arrives while a reply is waiting or playing is dropped and counted.
//   Reply efficiency: an interrogation that arrives while idle is answered with probability
//   efficiency / 100 (100 or more = always), and silently ignored otherwise.
//   reply_start comes exactly fixed_delay + range_delay cycles after pair_valid_in (minimum 1).


module reply_scheduler (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        enable,
    input  wire        clear,          // reset the counters
    input  wire        pair_valid_in,  // 1-cycle strobe from the ground-station decoder
    input  wire [31:0] fixed_delay,
    input  wire [31:0] range_delay,
    input  wire [31:0] efficiency,     // percent
    input  wire        playing,        // reply pulse pair is being played (pulse_pair_core busy)
    output reg         reply_start,    // 1-cycle strobe: start the reply pair
    output reg         waiting,        // counting down to a reply
    output reg  [31:0] reply_count,    // replies started
    output reg  [31:0] busy_drops      // interrogations ignored while busy
);
    wire [31:0] total = fixed_delay + range_delay;
    wire        busy  = waiting || reply_start || playing;   // reply_start: the cycle before playing rises
    reg  [31:0] count;

    // 1) Reply efficiency: free-running 16-bit LFSR (x^16 + x^14 + x^13 + x^11 + 1), scaled to
    //    a uniform 0..99 and compared with the percentage. The decision is registered so the
    //    multiply does not sit in front of the counter load (it failed timing at 100 MHz).
    reg  [15:0] lfsr;
    reg         accept;
    wire [22:0] scaled = lfsr * 7'd100;

    always @(posedge clk) begin
        if (!rst_n) lfsr <= 16'hACE1;
        else        lfsr <= {1'b0, lfsr[15:1]} ^ (lfsr[0] ? 16'hB400 : 16'h0000);
        accept <= (efficiency >= 32'd100) || (scaled[22:16] < efficiency[6:0]);
    end

    // 2) Down-counter: load total - 1 so reply_start lands exactly total cycles later
    always @(posedge clk) begin
        reply_start <= 1'b0;
        if (!rst_n || !enable) begin
            waiting <= 1'b0;
            count   <= 32'd0;
        end else if (pair_valid_in && !busy && accept) begin
            if (total <= 32'd1) reply_start <= 1'b1;
            else begin
                count   <= total - 1'b1;
                waiting <= 1'b1;
            end
        end else if (waiting) begin
            if (count <= 32'd1) begin
                waiting     <= 1'b0;
                reply_start <= 1'b1;
            end else begin
                count <= count - 1'b1;
            end
        end
    end

    // 3) Counters
    always @(posedge clk) begin
        if (!rst_n || clear) begin
            reply_count <= 32'd0;
            busy_drops  <= 32'd0;
        end else begin
            if (reply_start)                                   reply_count <= reply_count + 1'b1;
            if (enable && pair_valid_in && busy)               busy_drops  <= busy_drops + 1'b1;
        end
    end
endmodule
