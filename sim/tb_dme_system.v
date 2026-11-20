`timescale 1ns / 1ps
// tb_dme_system.v - dme_aircraft + the professor's groundStation, driven over AXI-Lite the way
// the C program does. Self-checking: prints PASS/FAIL per test and a summary.
//
// Sources: rtl/dme_aircraft.v, rtl/dme_tx.v, rtl/dme_rx.v, rtl/half_sine_1024.mem,
//          docs/groundStationexample/project_1.srcs/sources_1/new/*.v (except squitter.v),
//          sim/gs_ip_models.v
// GS input mode: MOD = 1 square pulses (default), MOD = 0 modulated (-generic_top MOD=0).
//
// Times are shortened to keep the run short: 1 ms + jitter between interrogations,
// 0.6 ms listening window (enough for 80 km).

module tb_dme_system;
    parameter MOD = 1;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // AXI-Lite master
    reg  [7:0]  awaddr = 0, araddr = 0;
    reg         awvalid = 0, wvalid = 0, bready = 1, arvalid = 0, rready = 1;
    reg  [31:0] wdata = 0;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [31:0] rdata;
    wire [1:0]  bresp, rresp;

    wire        irq, tx_pulse, gs_pulse, gs_dir, gs_fly, gs_sq, gs_pen, gs_id, gs_jit, werr, derr;
    wire signed [11:0] tx_data, gs_out;
    wire [19:0] gs_dist, gs_rate, gs_dist_now;
    wire [7:0]  gs_speed;
    wire [6:0]  gs_eff;

    dme_aircraft dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rst_n),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'd0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'd0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .irq(irq), .tx_pulse(tx_pulse), .tx_data(tx_data),
        .gs_distance(gs_dist), .gs_speed(gs_speed), .gs_direction(gs_dir), .gs_fly(gs_fly),
        .gs_efficiency(gs_eff), .gs_squitter_en(gs_sq), .gs_pulse_rate(gs_rate),
        .gs_pulse_en(gs_pen), .gs_ident(gs_id), .gs_jitter_en(gs_jit),
        .gs_out(gs_out), .gs_pulse(gs_pulse), .gs_distance_now(gs_dist_now),
        .gs_width_err(werr), .gs_delay_err(derr),
        .dbg_tx_p1(), .dbg_env(), .dbg_pulse(), .dbg_pair_valid(), .dbg_win_open(),
        .dbg_time_us(), .dbg_ila_cap());

    groundStation #(.mod(MOD)) gs (
        .i_clk_100(clk), .i_dme_data(tx_data), .i_pulse_en(gs_pen), .i_efficiency(gs_eff),
        .i_ident(gs_id), .i_distance(gs_dist), .o_distance(gs_dist_now), .i_speed(gs_speed),
        .i_pulse_rate(gs_rate), .i_direction(gs_dir), .i_var_distance(gs_fly),
        .i_squitter_en(gs_sq), .i_jitter_en(gs_jit), .i_dme_pulse(tx_pulse),
        .o_gs_pulse(gs_pulse), .o_gs_out(gs_out),
        .o_pulse_width_error(werr), .o_pulse_delay_error(derr));

    // ---- AXI tasks: drive and sample on the falling edge ----
    task axi_write(input [7:0] a, input [31:0] d);
        begin
            @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1;
            @(negedge clk); while (!awready) @(negedge clk);
            @(negedge clk); awvalid = 0; wvalid = 0;
            while (bvalid) @(negedge clk);
        end
    endtask

    task axi_read(input [7:0] a, output [31:0] d);
        begin
            @(negedge clk); araddr = a; arvalid = 1;
            @(negedge clk); while (!arready) @(negedge clk);
            @(negedge clk); arvalid = 0;
            while (!rvalid) @(negedge clk);
            d = rdata;
            @(negedge clk);
        end
    endtask

    // ---- one listening window: wait for irq, read the list, clear ----
    reg [31:0] ts [0:31];
    reg [31:0] n_ts;
    task get_window;
        integer k;
        reg [31:0] v;
        begin
            wait (irq == 1'b1);
            axi_read(8'h30, n_ts);
            for (k = 0; k < 32; k = k + 1)
                if (k < n_ts) begin axi_read(8'h80 + 4 * k, v); ts[k] = v; end
            axi_write(8'h04, 32'h1);
            @(negedge clk); while (irq) @(negedge clk);
        end
    endtask

    // round trip -> metres with the GS's own scale: 2 * 334 * 33 / 32768 cycles per metre,
    // +1 cycle for the two floors (0.5 each way on average)
    function integer to_m(input integer r);
        to_m = ((r + 1) * 32768 + 11022) / 22044;
    endfunction

    integer fails = 0, d0, i, w, hits, best, err_m, replies;
    integer env_max = 0;
    always @(posedge clk) if (dut.dbg_env > env_max) env_max = dut.dbg_env;
    reg [31:0] v, id, errs;

    task check(input cond, input [8*48-1:0] what);
        begin
            if (cond) $display("PASS  %0s", what);
            else begin $display("FAIL  %0s", what); fails = fails + 1; end
        end
    endtask

    // measure a static distance: skip 2 windows after the change, then expect one reply per window
    task measure(input integer metres);
        integer ok, k;
        begin
            axi_write(8'h40, metres);
            get_window; get_window;
            ok = 1;
            for (k = 0; k < 4; k = k + 1) begin
                get_window;
                if (n_ts != 1) ok = 0;
                else begin
                    err_m = to_m(ts[0] - d0) - metres;
                    $display("      set %0d m  ts %0d  measured %0d m  (err %0d m)",
                             metres, ts[0], to_m(ts[0] - d0), err_m);
                    if (err_m > 6 || err_m < -6) ok = 0;
                end
            end
            check(ok, "static distance within 6 m");
        end
    endtask

    initial begin
        $display("tb_dme_system: GS mod = %0d (%0s)", MOD, MOD ? "square pulses" : "modulated");
        repeat (20) @(posedge clk);
        rst_n = 1;

        axi_read(8'h5C, id);
        check(id == 32'h444D4502, "ID register");

        axi_write(8'h08, 32'd100000);   // PERIOD 1 ms
        axi_write(8'h0C, 32'h3FFF);     // jitter up to 164 us
        axi_write(8'h1C, 32'd60000);    // window 0.6 ms
        axi_write(8'h00, 32'h7);        // TX, RX, IRQ on

        // calibrate at 0 m
        get_window; get_window;
        d0 = 0;
        for (i = 0; i < 4; i = i + 1) begin
            get_window;
            $display("      cal window: %0d pair(s), ts[0] = %0d", n_ts, ts[0]);
            d0 = d0 + ts[0];
        end
        d0 = (d0 + 2) / 4;
        $display("      D0 = %0d cycles", d0);
        check(d0 > 5000 && d0 < 5400, "calibration: one reply ~50 us after P1");

        measure(10000);
        measure(50000);
        measure(1234);

        // squitter: more pairs per window, ours still at the right delay
        axi_write(8'h40, 32'd30000);
        axi_write(8'h48, 32'h4);         // squitter on
        get_window; get_window;
        hits = 0;
        for (w = 0; w < 8; w = w + 1) begin
            get_window;
            best = 0;
            for (i = 0; i < n_ts && i < 32; i = i + 1) begin
                err_m = to_m(ts[i] - d0) - 30000;
                if (err_m <= 6 && err_m >= -6) best = 1;
            end
            $display("      squitter window %0d: %0d pairs, ours %0s", w, n_ts, best ? "found" : "missing");
            hits = hits + best;
        end
        check(hits >= 6, "squitter on: our reply still in most windows");
        axi_write(8'h48, 32'h0);

        // efficiency 60 %
        axi_write(8'h4C, 32'd60);
        get_window; get_window;
        replies = 0;
        for (w = 0; w < 40; w = w + 1) begin
            get_window;
            replies = replies + (n_ts != 0);
        end
        $display("      efficiency 60%%: %0d of 40 answered", replies);
        check(replies >= 16 && replies <= 32, "efficiency 60% answers about 60%");
        axi_write(8'h4C, 32'd100);

        // receiver fed from o_gs_pulse instead of the demodulated o_gs_out
        axi_write(8'h00, 32'hF);
        get_window; get_window; get_window;
        $display("      RX_SRC=1: %0d pair(s), ts[0] = %0d (demod path was calibrated)", n_ts, ts[0]);
        check(n_ts == 1, "receiver also works on o_gs_pulse");
        axi_write(8'h00, 32'h7);

        axi_read(8'h58, errs);
        $display("      GS errors: width %0d, delay %0d", errs[15:0], errs[31:16]);
        check(errs == 0, "ground station accepted every interrogation");

        axi_read(8'h34, v);
        $display("      interrogations sent: %0d, envelope peak %0d (TH_HI 6000, TH_LO 4000)", v, env_max);
        if (fails == 0) $display("ALL PASS");
        else            $display("%0d FAILED", fails);
        $finish;
    end

    initial begin
        #200_000_000;
        $display("TIMEOUT");
        $finish;
    end
endmodule
