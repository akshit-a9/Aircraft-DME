`timescale 1ns / 1ps
// dme_tx.v - aircraft interrogator: one pulse pair every PERIOD + random jitter cycles.
//
//   Pulse   : half-sine, WIDTH cycles (700 = 7 us at 100 MHz)
//   Spacing : P1 start -> P2 start, SPACING cycles (1200 = 12 us)
//   Jitter  : each gap gets (lfsr & jitter_mask) extra cycles, so the ground station's
//             periodic squitters land at random delays and can be told apart from our reply.
//   Carrier : 10 MHz = exactly 10 samples per cycle at 100 MHz, so a 10-entry table, no DDS.
//
// Outputs: tx_pulse (square, for the GS in mod = 1) and tx_data (modulated, for mod = 0).

module dme_tx #(
    parameter LUT_FILE = "half_sine_1024.mem"   // 1024 samples of one half-sine, unsigned 12-bit
)(
    input  wire               clk,
    input  wire               rst_n,
    input  wire               enable,
    input  wire [31:0]        period,       // cycles between pairs, before jitter
    input  wire [31:0]        jitter_mask,  // extra delay per pair = lfsr & jitter_mask
    input  wire [15:0]        width,        // pulse width, cycles
    input  wire [15:0]        spacing,      // P1 start -> P2 start, cycles
    input  wire [31:0]        step,         // table step per cycle, 16.16: (1024 << 16) / width
    output reg                tx_p1,        // 1-cycle strobe when P1 starts
    output reg                tx_pulse,     // high during each pulse
    output reg  signed [11:0] tx_data,      // modulated pulse pair, -2046 .. 2046
    output reg  [31:0]        tx_count      // pairs sent since reset
);
    // ---- random jitter: 32-bit Galois LFSR, x^32 + x^22 + x^2 + x + 1 ----
    reg [31:0] lfsr = 32'h1;
    always @(posedge clk)
        lfsr <= {1'b0, lfsr[31:1]} ^ (lfsr[0] ? 32'h80200003 : 32'h0);

    // ---- pair timing ----
    reg [31:0] wait_cnt;   // cycles until the next pair
    reg [15:0] t;          // position inside the pair
    reg        busy;       // a pair is playing

    always @(posedge clk) begin
        tx_p1 <= 1'b0;
        if (!rst_n) begin
            wait_cnt <= 32'd0;
            busy     <= 1'b0;
            t        <= 16'd0;
            tx_count <= 32'd0;
        end else if (!enable) begin
            wait_cnt <= 32'd0;
            busy     <= 1'b0;
            t        <= 16'd0;
        end else if (wait_cnt == 32'd0) begin
            wait_cnt <= period - 32'd1 + (lfsr & jitter_mask);
            busy     <= 1'b1;
            t        <= 16'd0;
            tx_p1    <= 1'b1;
            tx_count <= tx_count + 32'd1;
        end else begin
            wait_cnt <= wait_cnt - 32'd1;
            if (busy) begin
                if (t >= spacing + width - 16'd1)
                    busy <= 1'b0;
                t <= t + 16'd1;
            end
        end
    end

    wire        in_p1 = busy && (t < width);
    wire        in_p2 = busy && (t >= spacing) && (t < spacing + width);

    // stage A: where in the pulse are we; stage B: table address (one DSP: 11 x 18 bits,
    // enough for WIDTH 500..2047)
    reg  [10:0] off_a;
    reg         gate_a, gate_b;
    reg  [28:0] pos_b;                         // 16.16 table position
    always @(posedge clk) begin
        off_a  <= in_p1 ? t[10:0] : (t[10:0] - spacing[10:0]);
        gate_a <= in_p1 || in_p2;
        pos_b  <= off_a * step[17:0];
        gate_b <= gate_a;
    end
    wire [9:0] addr = pos_b[25:16];

    // ---- shape table (block RAM) ----
    reg [11:0] lut [0:1023];
    initial $readmemh(LUT_FILE, lut);

    // ---- 10 MHz carrier: round(2047 * sin(2*pi*k/10)) ----
    reg [3:0] ph = 4'd0;
    reg signed [11:0] carrier;
    always @(posedge clk) begin
        ph <= (ph == 4'd9) ? 4'd0 : ph + 4'd1;
        case (ph)
            4'd0: carrier <=  12'sd0;
            4'd1: carrier <=  12'sd1203;
            4'd2: carrier <=  12'sd1947;
            4'd3: carrier <=  12'sd1947;
            4'd4: carrier <=  12'sd1203;
            4'd5: carrier <=  12'sd0;
            4'd6: carrier <= -12'sd1203;
            4'd7: carrier <= -12'sd1947;
            4'd8: carrier <= -12'sd1947;
            default: carrier <= -12'sd1203;
        endcase
    end

    // ---- pipeline: table read -> gate -> multiply -> scale ----
    reg [11:0]        lut_q;
    reg               gate1;
    reg signed [12:0] env;     // 0 .. 4095, one sign bit for the multiply
    reg signed [24:0] prod;
    always @(posedge clk) begin
        lut_q    <= lut[addr];
        gate1    <= gate_b;
        tx_pulse <= in_p1 || in_p2;
        env      <= gate1 ? {1'b0, lut_q} : 13'sd0;
        prod     <= env * carrier;
        tx_data  <= prod[23:12];               // 4095 * 2047 / 4096 = 2046 peak
    end
endmodule
