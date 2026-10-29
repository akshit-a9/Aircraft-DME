`timescale 1ns / 1ps
// pulse_pair_core.v - DME pulse-pair envelope generator
//   Pulse width : WIDTH_CYC cycles (50 us  @ 100 MHz)
//   Gap         : GAP_CYC   cycles (350 us @ 100 MHz, end of pulse 1 -> start of pulse 2)
//   ONESHOT = 0 : free-running, one pair every period_cyc (min 2*WIDTH_CYC + GAP_CYC); trigger unused
//   ONESHOT = 1 : idle until trigger, then plays one pair and goes idle again; period_cyc unused
//                 (ground-station reply). Triggers while busy are ignored.


module pulse_pair_core #(
    parameter WIDTH_CYC   = 5000,
    parameter GAP_CYC     = 35000,
    parameter ENV_BITS    = 12,
    parameter ROM_FILE    = "raised_cosine_5000.mem",
    parameter ONESHOT     = 0
)(
    input  wire                clk,
    input  wire                rst_n,
    input  wire                enable,
    input  wire [31:0]         period_cyc,
    input  wire                trigger,        // ONESHOT only: start one pair
    output wire [ENV_BITS-1:0] envelope,
    output reg                 pair_start,
    output wire                busy            // ONESHOT: a pair is playing. Free-running: = enable
);
    localparam AW       = $clog2(WIDTH_CYC);    // 13 address bits for 5000 samples
    localparam P2_START = WIDTH_CYC + GAP_CYC;  // 40000: pulse 2 starts 350 us after pulse 1 ends
    localparam PAIR_END = P2_START + WIDTH_CYC; // 45000: one-shot pair is over

    // 1) Pulse-shape ROM, filled from the Python-generated .mem file
    reg [ENV_BITS-1:0] rom [0:WIDTH_CYC-1];
    initial $readmemh(ROM_FILE, rom);

    // 2) Where are we inside the current pair? Free-running: 0 .. period_cyc-1, then wrap.
    //    One-shot: held at 0 while idle, 0 .. PAIR_END-1 once per trigger.
    reg [31:0] t;
    reg        running;
    always @(posedge clk) begin
        if (!rst_n || !enable) begin
            t       <= 32'd0;
            running <= 1'b0;
        end else if (ONESHOT) begin
            if (!running) begin
                t       <= 32'd0;
                running <= trigger;
            end else if (t >= PAIR_END - 1) begin
                t       <= 32'd0;
                running <= 1'b0;
            end else begin
                t       <= t + 1'b1;
            end
        end else begin
            if (t >= period_cyc - 1) t <= 32'd0;
            else                     t <= t + 1'b1;
        end
    end

    wire run = ONESHOT ? running : 1'b1;
    assign busy = ONESHOT ? running : enable;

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
        active     <= enable && run && (in_p1 || in_p2);
        pair_start <= enable && run && (t == 32'd0);
    end

    assign envelope = active ? rom_q : {ENV_BITS{1'b0}};
endmodule
