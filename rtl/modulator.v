`timescale 1ns / 1ps
// modulator.v - multiplies the pulse envelope with the 1 MHz carrier
module modulator (
    input  wire               aclk,
    input  wire [11:0]        envelope,               // unsigned, 0 .. 4095
    input  wire [15:0]        s_axis_carrier_tdata,   // DDS sine: 12-bit signed, sign-extended to 16
    input  wire               s_axis_carrier_tvalid,
    output reg  signed [11:0] mod_out                 // signed, -2047 .. +2047
);
    wire signed [11:0] carrier = s_axis_carrier_tdata[11:0];
    wire signed [12:0] env_s   = {1'b0, envelope};    // extra 0 bit -> always positive
    wire signed [24:0] product = env_s * carrier;     // 13 bit x 12 bit = 25 bit

    always @(posedge aclk)
        mod_out <= s_axis_carrier_tvalid ? product[23:12] : 12'sd0;
endmodule