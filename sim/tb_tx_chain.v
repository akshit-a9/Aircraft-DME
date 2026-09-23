`timescale 1ns / 1ps
module tb_tx_chain;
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

    dds_1mhz u_dds (                        // the DDS Compiler you generated in step 5
        .aclk(clk),
        .m_axis_data_tvalid(dds_tvalid),
        .m_axis_data_tdata(dds_tdata)
    );

    modulator u_mod (
        .aclk(clk), .envelope(envelope),
        .s_axis_carrier_tdata(dds_tdata), .s_axis_carrier_tvalid(dds_tvalid),
        .mod_out(mod_out)
    );

    initial begin
        #100       rst_n  = 1;
        #100       enable = 1;
        #2_500_000 $finish;                 // 2.5 ms -> 3 pulse pairs
    end
endmodule