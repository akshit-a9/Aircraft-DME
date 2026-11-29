`timescale 1ns / 1ps
// sine_source.v - behavioural stand-in for a DDS Compiler (simulation only)
//   12-bit signed sine at FREQ_HZ, sign-extended to 16 bits like the DDS m_axis_data_tdata.
//   Used for the 1.25 MHz reply carrier so the testbench needs no second DDS IP.
module sine_source #(
    parameter real FREQ_HZ = 1.25e6,
    parameter real CLK_HZ  = 100.0e6,
    parameter real AMP     = 2047.0
)(
    input  wire        clk,
    output reg  [15:0] tdata,
    output reg         tvalid
);
    localparam real TWO_PI = 6.283185307179586;
    real    phase = 0.0;
    real    v;
    integer s;

    initial begin
        tdata  = 16'd0;
        tvalid = 1'b0;
    end

    always @(posedge clk) begin
        v      = AMP * $sin(phase);
        s      = (v >= 0.0) ? $rtoi(v + 0.5) : $rtoi(v - 0.5);
        tdata  <= {{4{s[11]}}, s[11:0]};
        tvalid <= 1'b1;
        phase  = phase + TWO_PI * FREQ_HZ / CLK_HZ;
        if (phase >= TWO_PI) phase = phase - TWO_PI;
    end
endmodule
