`timescale 1ns / 1ps
// tb_reply_scheduler.v - reply efficiency, self-checking
//   Feeds N interrogation strobes (irregular spacing, never while busy) at several EFFICIENCY
//   settings and checks the fraction answered is within +-3 percentage points.
module tb_reply_scheduler;
    localparam N = 4000;

    reg         clk = 0, rst_n = 0, clear = 0, pair_valid_in = 0;
    reg  [31:0] efficiency = 32'd100;
    wire        reply_start, waiting;
    wire [31:0] reply_count, busy_drops;
    always #5 clk = ~clk;

    reply_scheduler u_dut (
        .clk(clk), .rst_n(rst_n), .enable(1'b1), .clear(clear),
        .pair_valid_in(pair_valid_in), .fixed_delay(32'd20), .range_delay(32'd0),
        .efficiency(efficiency), .playing(1'b0),
        .reply_start(reply_start), .waiting(waiting),
        .reply_count(reply_count), .busy_drops(busy_drops)
    );

    integer errors = 0, i, pct;

    task run(input integer eff);
        begin
            efficiency = eff;
            @(negedge clk) clear = 1;
            @(negedge clk) clear = 0;
            for (i = 0; i < N; i = i + 1) begin
                repeat (40 + (i * 7919) % 97) @(negedge clk);   // irregular, longer than the 20-cycle wait
                pair_valid_in = 1;
                @(negedge clk) pair_valid_in = 0;
            end
            repeat (40) @(negedge clk);
            pct = reply_count * 100 / N;
            $display("efficiency %0d%%: %0d of %0d answered (%0d%%), busy drops %0d",
                     eff, reply_count, N, pct, busy_drops);
            if (pct < eff - 3 || pct > eff + 3 || (eff >= 100 && reply_count != N) || busy_drops != 0) begin
                $display("ERROR: efficiency %0d%%", eff);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        #100 rst_n = 1;
        run(100);
        run(75);
        run(50);
        run(40);
        run(0);
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d error(s)", errors);
        $finish;
    end
endmodule
