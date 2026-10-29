`timescale 1ns / 1ps
// range_model.v - ground-station distance model: aircraft flying towards or away
//   range_delay = 2R/c in cycles (1235.6 per NM), with a 32-bit fraction underneath.
//   Every cycle the position moves by rate / 2^32 cycles (signed: + away, - towards),
//   so 1 knot = 1235.6 / 3600 / 1e8 * 2^32 = 14.74 LSB. It stops at 0 and at MAX_CYC.
//   load sets the position (fraction cleared); software writes it, then lets it fly.


module range_model #(
    parameter MAX_CYC = 247120              // 200 NM
)(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        load,                // 1-cycle strobe: position <= init
    input  wire [31:0] init,                // cycles
    input  wire [31:0] rate,                // signed, 2^-32 cycles per cycle
    output wire [31:0] range_delay          // current 2R/c, cycles
);
    reg  [63:0] pos;                        // {cycles, fraction}
    wire [63:0] step = {{32{rate[31]}}, rate};
    wire [63:0] next = pos + step;
    wire        under = rate[31] && (next > pos);                 // wrapped below 0
    wire        over  = !rate[31] && (next[63:32] >= MAX_CYC);

    always @(posedge clk) begin
        if (!rst_n)     pos <= 64'd0;
        else if (load)  pos <= {init, 32'd0};
        else if (under) pos <= 64'd0;
        else if (over)  pos <= {MAX_CYC[31:0], 32'd0};
        else            pos <= next;
    end

    assign range_delay = pos[63:32];
endmodule
