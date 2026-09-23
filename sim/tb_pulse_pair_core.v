`timescale 1ns / 1ps
module tb_pulse_pair_core;
    reg         clk        = 0;
    reg         rst_n      = 0;
    reg         enable     = 0;
    reg  [31:0] period_cyc = 32'd100_000;   // 1 ms -> 1000 pairs/s (short, so the sim is quick)
    wire [11:0] envelope;
    wire        pair_start;

    always #5 clk = ~clk;                   // 10 ns period = 100 MHz

    pulse_pair_core dut (
        .clk(clk), .rst_n(rst_n), .enable(enable), .period_cyc(period_cyc),
        .envelope(envelope), .pair_start(pair_start)
    );

    // Print every pair start and the time since the previous one
    real last_ns = 0.0;
    always @(posedge clk) if (pair_start) begin
        $display("%0.1f us : pair_start (%0.1f us since last)",
                 $realtime/1000.0, ($realtime - last_ns)/1000.0);
        last_ns = $realtime;
    end

    initial begin
        #100       rst_n  = 1;
        #100       enable = 1;
        #3_000_000 period_cyc = 32'd50_000;  // at 3 ms, "software" switches to 2000 pairs/s
        #2_000_000 enable = 0;               // at 5 ms, switch off
        #200_000   $finish;
    end
endmodule