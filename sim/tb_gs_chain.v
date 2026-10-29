`timescale 1ns / 1ps
// tb_gs_chain.v - full Milestone 3 loop, self-checking
//   TX:     pulse_pair_core -> dds_1mhz -> modulator                      (mod_out, 1 MHz)
//   Ground: envelope_demod + pair_detector (decoder, AVG_N 100)
//           -> gs_reply_core (wait FIXED + RANGE, one-shot pair) -> modulator x 1 MHz (gs_out)
//   Air:    envelope_demod + pair_detector (aircraft receiver, AVG_N 100, tx_p1 = pair_start)
//
//   Phase 1 (range 0)     : records PAIR_DELAY_0 (47,763 in simulation)
//   Phase 2 (12,356 cyc)  : 10 NM. pair_delay - PAIR_DELAY_0 must be 12,356 +- TOL_CYC
//   Phase 3 (24,700 cyc)  : ~20 NM, a multiple of the 100-cycle reply carrier period, so the
//                           reply starts at the same carrier phase as in phase 1: expect exact
//   Phase 4 (moving)      : RANGE_RATE ~ +1000 cycles per interrogation. Each reply must match
//                           the range at the moment its interrogation was decoded
//   Phase 5 (limits)      : range model stops at 0 and at MAX_RANGE_CYC (reply checks off)
//   The +-TOL_CYC allowance covers the carrier phase at the reply start moving the
//   threshold crossing by a few cycles (same effect as the 1380..1391 spread seen on the board).
//   Reply efficiency is checked separately in tb_reply_scheduler.
//   Reply carrier: sine_source at 1 MHz (stands in for the reply DDS, a copy of the TX DDS).
//   Needs dds_1mhz (DDS Compiler IP), sine_source.v and raised_cosine_5000.mem in the sim sources.
module tb_gs_chain;
    localparam [31:0] PERIOD_CYC = 32'd150_000;   // 1.5 ms between interrogations
    localparam [31:0] FIXED_CYC  = 32'd5000;      // 50 us reply delay
    localparam [31:0] RANGE_10NM = 32'd12_356;    // round(10 x 1235.6)
    localparam [31:0] RANGE_EXCT = 32'd24_700;    // 247 x 100
    localparam [31:0] RATE_1000  = 32'd28_633_115; // 1000 cycles per 150,000: 1000/150000 x 2^32
    localparam [31:0] MAX_CYC    = 32'd247_120;    // 200 NM
    localparam        TOL_CYC    = 20;            // 0.016 NM

    reg         clk = 0, rst_n = 0, enable = 0;
    reg         range_load = 0;
    reg  [31:0] range_init = 32'd0, range_rate = 32'd0;
    wire [31:0] range_delay;                      // current range from the model
    always #5 clk = ~clk;                         // 100 MHz

    task set_range(input [31:0] cyc);
        begin
            @(negedge clk) begin range_init = cyc; range_load = 1; end
            @(negedge clk) range_load = 0;
        end
    endtask

    // --- Aircraft transmitter --------------------------------------------------------------
    wire [11:0]        tx_env;
    wire               pair_start;
    wire [15:0]        tx_car;
    wire               tx_car_v;
    wire signed [11:0] mod_out;

    pulse_pair_core u_tx (
        .clk(clk), .rst_n(rst_n), .enable(enable), .period_cyc(PERIOD_CYC), .trigger(1'b0),
        .envelope(tx_env), .pair_start(pair_start), .busy()
    );
    dds_1mhz u_dds (.aclk(clk), .m_axis_data_tvalid(tx_car_v), .m_axis_data_tdata(tx_car));
    modulator u_mod (
        .aclk(clk), .envelope(tx_env),
        .s_axis_carrier_tdata(tx_car), .s_axis_carrier_tvalid(tx_car_v), .mod_out(mod_out)
    );

    // --- Ground station: decoder ----------------------------------------------------------
    wire [22:0] gs_envsum;
    wire        gs_pulse, gs_valid;
    wire [31:0] gs_pairs, gs_rejects, gs_delay_unused, gs_spacing;

    envelope_demod u_gs_demod (
        .clk(clk), .enable(enable), .rx_in(mod_out), .offset(12'd0), .avg_n(11'd100), .env(gs_envsum)
    );
    pair_detector u_gs_det (
        .clk(clk), .rst_n(rst_n), .enable(enable), .clear(1'b0),
        .env(gs_envsum), .th_hi(23'd71600), .th_lo(23'd58600),
        .expected(32'd40000), .tol(32'd100), .tx_p1(1'b0),
        .pulse(gs_pulse), .pair_valid(gs_valid),
        .pair_count(gs_pairs), .reject_count(gs_rejects),
        .pair_delay(gs_delay_unused), .last_spacing(gs_spacing)
    );

    // --- Ground station: reply (envelope from the IP core, modulator outside it) ----------
    wire [11:0]        rp_env;
    wire [15:0]        rp_car;
    wire               rp_car_v;
    wire signed [11:0] gs_out;
    wire               reply_start, gs_busy;
    wire [31:0]        replies, busy_drops;

    gs_reply_core u_gs (
        .clk(clk), .rst_n(rst_n), .enable(enable), .clear(1'b0),
        .pair_valid_in(gs_valid), .fixed_delay(FIXED_CYC),
        .range_load(range_load), .range_init(range_init), .range_rate(range_rate),
        .efficiency(32'd100), .range_delay(range_delay),
        .envelope(rp_env), .reply_start(reply_start), .busy(gs_busy),
        .reply_count(replies), .busy_drops(busy_drops)
    );
    sine_source #(.FREQ_HZ(1.0e6))  u_rp_dds (.clk(clk), .tdata(rp_car), .tvalid(rp_car_v));
    modulator u_rp_mod (
        .aclk(clk), .envelope(rp_env),
        .s_axis_carrier_tdata(rp_car), .s_axis_carrier_tvalid(rp_car_v), .mod_out(gs_out)
    );

    // --- Aircraft receiver ----------------------------------------------------------------
    wire [22:0] ac_envsum;
    wire        ac_pulse, ac_valid;
    wire [31:0] ac_pairs, ac_rejects, ac_delay, ac_spacing;

    envelope_demod u_ac_demod (
        .clk(clk), .enable(enable), .rx_in(gs_out), .offset(12'd0), .avg_n(11'd100), .env(ac_envsum)
    );
    pair_detector u_ac_det (
        .clk(clk), .rst_n(rst_n), .enable(enable), .clear(1'b0),
        .env(ac_envsum), .th_hi(23'd71600), .th_lo(23'd58600),
        .expected(32'd40000), .tol(32'd100), .tx_p1(pair_start),
        .pulse(ac_pulse), .pair_valid(ac_valid),
        .pair_count(ac_pairs), .reject_count(ac_rejects),
        .pair_delay(ac_delay), .last_spacing(ac_spacing)
    );

    // --- Checks ---------------------------------------------------------------------------
    integer tx_pairs = 0, errors = 0;
    reg     have_base = 0, checking = 1;
    reg [31:0] base = 0, used_range = 0;          // range the scheduler took for the reply
    reg [22:0] ac_peak = 0;
    integer diff;

    always @(posedge clk) begin
        if (pair_start) tx_pairs = tx_pairs + 1;
        if (ac_envsum > ac_peak) ac_peak <= ac_envsum;
    end

    always @(posedge clk) if (gs_valid) begin
        used_range <= range_delay;
        $display("%t  gs decoded interrogation, spacing=%0d, range_delay=%0d", $time, gs_spacing, range_delay);
    end

    always @(posedge clk) if (reply_start)
        $display("%t  reply_start", $time);

    always @(posedge clk) if (ac_valid && checking) begin
        if (used_range == 0) begin
            base      = ac_delay;
            have_base = 1;
            $display("%t  aircraft pair: delay=%0d (PAIR_DELAY_0), spacing=%0d", $time, ac_delay, ac_spacing);
        end else if (!have_base) begin
            $display("ERROR: no range-0 measurement before range_delay was set");
            errors = errors + 1;
        end else begin
            diff = ac_delay - base;
            $display("%t  aircraft pair: delay=%0d, delay - PAIR_DELAY_0 = %0d (expect %0d), %0.3f NM",
                     $time, ac_delay, diff, used_range, diff / 1235.6);
            if ((used_range == RANGE_EXCT && diff != RANGE_EXCT) ||
                (diff > used_range + TOL_CYC) || (diff < used_range - TOL_CYC)) begin
                $display("ERROR: delay difference %0d, expected %0d", diff, used_range);
                errors = errors + 1;
            end
        end
    end

    reg [31:0] r0;
    initial begin
        $timeformat(-9, 0, " ns", 0);
        #100        rst_n  = 1;
        #100        enable = 1;
        #4_400_000  set_range(RANGE_10NM);        // between pairs 3 and 4
        #4_500_000  set_range(RANGE_EXCT);        // between pairs 6 and 7
        #3_000_000  range_rate = RATE_1000;       // t = 11.9 ms: start moving away
        r0 = range_delay;
        #4_500_000;                               // 3 more pairs, ~ +3000 cycles
        $display("range moved %0d cycles in 450,000 (expect ~3000)", range_delay - r0);
        if (range_delay - r0 < 2990 || range_delay - r0 > 3010) begin
            $display("ERROR: range rate");
            errors = errors + 1;
        end

        $display("--- summary ---");
        $display("tx pairs %0d, gs decoded %0d (rejects %0d), replies %0d (busy drops %0d), aircraft pairs %0d (rejects %0d), aircraft env peak %0d",
                 tx_pairs, gs_pairs, gs_rejects, replies, busy_drops, ac_pairs, ac_rejects, ac_peak);
        if (gs_pairs != tx_pairs || replies != tx_pairs || ac_pairs != tx_pairs) begin
            $display("ERROR: every transmitted pair should be decoded, answered and received");
            errors = errors + 1;
        end
        if (gs_rejects != 0 || busy_drops != 0 || ac_rejects != 0) begin
            $display("ERROR: expected no rejects and no busy drops");
            errors = errors + 1;
        end

        // Range model limits (replies at 200 NM would not fit the 1.5 ms test period)
        checking   = 0;
        range_rate = -RATE_1000;
        set_range(32'd300);
        #500_000;                                 // -333 cycles: must stop at 0
        if (range_delay != 0) begin
            $display("ERROR: range should stop at 0, is %0d", range_delay);
            errors = errors + 1;
        end
        range_rate = RATE_1000;
        set_range(MAX_CYC - 32'd200);
        #500_000;                                 // +333 cycles: must stop at MAX_CYC
        if (range_delay != MAX_CYC) begin
            $display("ERROR: range should stop at %0d, is %0d", MAX_CYC, range_delay);
            errors = errors + 1;
        end

        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end
endmodule
