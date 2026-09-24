`timescale 1ns / 1ps
// pulse_pair_core.v - DME pulse-pair envelope generator
//   Pulse width : WIDTH_CYC cycles (50 us  @ 100 MHz)
//   Gap         : GAP_CYC   cycles (350 us @ 100 MHz, end of pulse 1 -> start of pulse 2)
//   Pair period : period_cyc from software -> sets pulse pairs per second (min 2*WIDTH_CYC + GAP_CYC)


module pulse_pair_core #(
    parameter WIDTH_CYC   = 5000,
    parameter GAP_CYC     = 35000,
    parameter ENV_BITS    = 12,
    parameter ROM_FILE    = "raised_cosine_5000.mem"
)(
    input  wire                clk,
    input  wire                rst_n,
    input  wire                enable,
    input  wire [31:0]         period_cyc,
    output wire [ENV_BITS-1:0] envelope,
    output reg                 pair_start,
    output wire                pulse_active     // high while pulse 1 or pulse 2 is on (for the ILA)
);
    localparam AW       = $clog2(WIDTH_CYC);    // 13 address bits for 5000 samples
    localparam P2_START = WIDTH_CYC + GAP_CYC;  // 40000: pulse 2 starts 350 us after pulse 1 ends

    // 1) Pulse-shape ROM, filled from the Python-generated .mem file
    reg [ENV_BITS-1:0] rom [0:WIDTH_CYC-1];
    initial $readmemh(ROM_FILE, rom);

    // 2) Where are we inside the current period? 0 .. period_cyc-1, then wrap
    reg [31:0] t;
    always @(posedge clk) begin
        if (!rst_n || !enable)        t <= 32'd0;
        else if (t >= period_cyc - 1) t <= 32'd0;
        else                          t <= t + 1'b1;
    end

    // 3) Are we inside pulse 1 or pulse 2? Which ROM sample do we need?
    wire          in_p1  = (t < WIDTH_CYC);
    wire          in_p2  = (t >= P2_START) && (t < P2_START + WIDTH_CYC);
    wire [31:0]   offset = in_p1 ? t : (t - P2_START);
    wire [AW-1:0] addr   = offset[AW-1:0];

    // 4) Registered ROM read (so it maps to Block RAM) + flags delayed to match
    reg [ENV_BITS-1:0] rom_q;
    reg                active;
    always @(posedge clk) begin
        rom_q      <= rom[addr];
        active     <= enable && (in_p1 || in_p2);
        pair_start <= enable && (t == 32'd0);
    end

    assign envelope     = active ? rom_q : {ENV_BITS{1'b0}};
    assign pulse_active = active;
endmodule