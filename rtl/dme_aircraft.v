`timescale 1ns / 1ps
// dme_aircraft.v - the whole aircraft DME behind one AXI-Lite slave, plus the control lines
// of the professor's groundStation IP. Used in the block design as a module reference.
//
// Register map (byte offsets). Reset values let the loop run with no software at all.
//   0x00 CTRL        RW 0x3      bit0 TX_EN, bit1 RX_EN, bit2 IRQ_EN, bit3 RX_SRC (1 = o_gs_pulse)
//   0x04 STATUS      R/W1C       bit0 DONE: a listening window closed
//   0x08 PERIOD      RW 1000000  cycles between interrogations before jitter (100 pps)
//   0x0C JITTER      RW 0x1FFFF  random extra delay per interrogation = lfsr & JITTER (<= 1.31 ms)
//   0x10 WIDTH       RW 700      pulse width, cycles (7 us)
//   0x14 SPACING     RW 1200     P1 start -> P2 start, cycles (12 us)
//   0x18 STEP        RW 95870    shape-table step, (1024 << 16) / WIDTH
//   0x1C WINDOW      RW 380000   listening window after each interrogation, cycles (3.8 ms)
//   0x20 TH_HI       RW 6000     envelope threshold, pulse starts
//   0x24 TH_LO       RW 4000     envelope threshold, pulse ends
//   0x28 EXPECTED    RW 1202     reply P1 -> P2 spacing, cycles
//   0x2C TOL         RW 60       allowed spacing error, cycles
//   0x30 COUNT       RO          valid pairs in the last window (only the first 32 are stored)
//   0x34 TX_COUNT    RO          interrogations sent
//   0x38 RX_PAIRS    RO          valid pairs received
//   0x3C ILA_DECIM   RW 4        ila_cap strobes every ILA_DECIM cycles (ILA capture control)
//   0x40 GS_DISTANCE RW 0        ground station i_distance, metres
//   0x44 GS_SPEED    RW 200      i_speed, m/s
//   0x48 GS_FLAGS    RW 0        bit0 i_var_distance (fly), bit1 i_direction (1 = away), bit2 i_squitter_en
//   0x4C GS_EFF      RW 100      i_efficiency, %
//   0x50 GS_SQ_RATE  RW 2500     i_pulse_rate, squitter pairs/s
//   0x54 GS_DIST_NOW RO          o_distance, metres
//   0x58 GS_ERRORS   RO          [15:0] o_pulse_width_error rises, [31:16] o_pulse_delay_error rises
//   0x5C ID          RO 0x444D4502
//   0x80..0xFC TS[0..31] RO      P1 time of each valid pair in the last window, cycles after tx P1

module dme_aircraft (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 s_axi_aclk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET s_axi_aresetn" *)
    input  wire        s_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 s_axi_aresetn RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        s_axi_aresetn,
    input  wire [7:0]  s_axi_awaddr,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output reg         s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output reg         s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [7:0]  s_axi_araddr,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,
    output reg  [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready,

    (* X_INTERFACE_INFO = "xilinx.com:signal:interrupt:1.0 irq INTERRUPT" *)
    (* X_INTERFACE_PARAMETER = "SENSITIVITY LEVEL_HIGH" *)
    output wire        irq,

    // to the ground station
    output wire               tx_pulse,      // -> i_dme_pulse (mod = 1)
    output wire signed [11:0] tx_data,       // -> i_dme_data  (mod = 0)
    output wire [19:0] gs_distance,          // -> i_distance
    output wire [7:0]  gs_speed,             // -> i_speed
    output wire        gs_direction,         // -> i_direction
    output wire        gs_fly,               // -> i_var_distance
    output wire [6:0]  gs_efficiency,        // -> i_efficiency
    output wire        gs_squitter_en,       // -> i_squitter_en
    output wire [19:0] gs_pulse_rate,        // -> i_pulse_rate
    output wire        gs_pulse_en,          // -> i_pulse_en (always 1)
    output wire        gs_ident,             // -> i_ident    (always 0)
    output wire        gs_jitter_en,         // -> i_jitter_en (always 0)

    // from the ground station
    input  wire signed [11:0] gs_out,        // o_gs_out
    input  wire        gs_pulse,             // o_gs_pulse
    input  wire [19:0] gs_distance_now,      // o_distance
    input  wire        gs_width_err,         // o_pulse_width_error
    input  wire        gs_delay_err,         // o_pulse_delay_error

    // debug, for the ILA
    output wire        dbg_tx_p1,
    output wire [15:0] dbg_env,
    output wire        dbg_pulse,
    output wire        dbg_pair_valid,
    output wire        dbg_win_open,
    output reg  [15:0] dbg_time_us,          // microseconds since the last interrogation
    output reg         dbg_ila_cap           // ILA capture qualifier
);
    wire clk   = s_axi_aclk;
    wire rst_n = s_axi_aresetn;

    // ---------------- registers ----------------
    reg [31:0] ctrl, period, jitter, window, step, ila_decim;
    reg [15:0] width, spacing, th_hi, th_lo, expected, tol;
    reg [19:0] gs_dist_r, gs_rate_r;
    reg [7:0]  gs_speed_r;
    reg [2:0]  gs_flags;
    reg [6:0]  gs_eff_r;
    reg        clear_done;
    reg [15:0] werr_cnt, derr_cnt;

    assign gs_distance    = gs_dist_r;
    assign gs_speed       = gs_speed_r;
    assign gs_fly         = gs_flags[0];
    assign gs_direction   = gs_flags[1];
    assign gs_squitter_en = gs_flags[2];
    assign gs_efficiency  = gs_eff_r;
    assign gs_pulse_rate  = gs_rate_r;
    assign gs_pulse_en    = 1'b1;
    assign gs_ident       = 1'b0;
    assign gs_jitter_en   = 1'b0;

    // ---------------- datapath ----------------
    wire        tx_p1;
    wire [31:0] tx_count, pair_total, ts_rdata;
    wire [5:0]  count;
    wire        done;
    reg  [4:0]  ts_raddr;

    dme_tx u_tx (
        .clk(clk), .rst_n(rst_n), .enable(ctrl[0]),
        .period(period), .jitter_mask(jitter), .width(width), .spacing(spacing), .step(step),
        .tx_p1(tx_p1), .tx_pulse(tx_pulse), .tx_data(tx_data), .tx_count(tx_count));

    dme_rx u_rx (
        .clk(clk), .rst_n(rst_n), .enable(ctrl[1]), .src_pulse(ctrl[3]),
        .rx_data(gs_out), .rx_pulse_in(gs_pulse),
        .th_hi(th_hi), .th_lo(th_lo), .expected(expected), .tol(tol), .window(window),
        .tx_p1(tx_p1), .clear_done(clear_done), .ts_raddr(ts_raddr), .ts_rdata(ts_rdata),
        .env(dbg_env), .pulse(dbg_pulse), .pair_valid(dbg_pair_valid), .win_open(dbg_win_open),
        .done(done), .count(count), .pair_total(pair_total));

    assign irq       = done & ctrl[2];
    assign dbg_tx_p1 = tx_p1;

    // ground-station error counters (rising edges)
    reg werr_d, derr_d;
    always @(posedge clk) begin
        werr_d <= gs_width_err;
        derr_d <= gs_delay_err;
        if (!rst_n) begin
            werr_cnt <= 16'd0;
            derr_cnt <= 16'd0;
        end else begin
            if (gs_width_err && !werr_d) werr_cnt <= werr_cnt + 16'd1;
            if (gs_delay_err && !derr_d) derr_cnt <= derr_cnt + 16'd1;
        end
    end

    // ILA helpers: microseconds since tx P1, and a capture strobe
    reg [6:0]  us_div;
    reg [31:0] decim_cnt;
    initial begin
        us_div = 7'd0;  decim_cnt = 32'd0;  dbg_time_us = 16'd0;  dbg_ila_cap = 1'b0;
    end
    always @(posedge clk) begin
        if (tx_p1) begin
            us_div      <= 7'd0;
            dbg_time_us <= 16'd0;
        end else if (us_div == 7'd99) begin
            us_div <= 7'd0;
            if (dbg_time_us != 16'hFFFF) dbg_time_us <= dbg_time_us + 16'd1;
        end else
            us_div <= us_div + 7'd1;

        decim_cnt   <= (decim_cnt + 32'd1 >= ila_decim) ? 32'd0 : decim_cnt + 32'd1;
        dbg_ila_cap <= (decim_cnt == 32'd0) || tx_p1 || dbg_pair_valid;
    end

    // ---------------- AXI-Lite slave ----------------
    assign s_axi_bresp = 2'b00;
    assign s_axi_rresp = 2'b00;

    // write: accept address and data together, one transfer at a time
    always @(posedge clk) begin
        clear_done <= 1'b0;
        if (!rst_n) begin
            s_axi_awready <= 1'b0;  s_axi_wready <= 1'b0;  s_axi_bvalid <= 1'b0;
            ctrl <= 32'h3;  period <= 32'd1000000;  jitter <= 32'h1FFFF;
            width <= 16'd700;  spacing <= 16'd1200;  step <= 32'd95870;  window <= 32'd380000;
            th_hi <= 16'd6000;  th_lo <= 16'd4000;  expected <= 16'd1202;  tol <= 16'd60;
            ila_decim <= 32'd4;
            gs_dist_r <= 20'd0;  gs_speed_r <= 8'd200;  gs_flags <= 3'd0;  gs_eff_r <= 7'd100;
            gs_rate_r <= 20'd2500;
        end else begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            if (s_axi_awvalid && s_axi_wvalid && !s_axi_awready && !s_axi_bvalid) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;
            end
            if (s_axi_awvalid && s_axi_awready && s_axi_wvalid && s_axi_wready) begin
                s_axi_bvalid <= 1'b1;
                case (s_axi_awaddr[7:2])
                    6'h00: ctrl       <= s_axi_wdata;
                    6'h01: clear_done <= s_axi_wdata[0];
                    6'h02: period     <= s_axi_wdata;
                    6'h03: jitter     <= s_axi_wdata;
                    6'h04: width      <= s_axi_wdata[15:0];
                    6'h05: spacing    <= s_axi_wdata[15:0];
                    6'h06: step       <= s_axi_wdata;
                    6'h07: window     <= s_axi_wdata;
                    6'h08: th_hi      <= s_axi_wdata[15:0];
                    6'h09: th_lo      <= s_axi_wdata[15:0];
                    6'h0A: expected   <= s_axi_wdata[15:0];
                    6'h0B: tol        <= s_axi_wdata[15:0];
                    6'h0F: ila_decim  <= s_axi_wdata;
                    6'h10: gs_dist_r  <= s_axi_wdata[19:0];
                    6'h11: gs_speed_r <= s_axi_wdata[7:0];
                    6'h12: gs_flags   <= s_axi_wdata[2:0];
                    6'h13: gs_eff_r   <= s_axi_wdata[6:0];
                    6'h14: gs_rate_r  <= s_axi_wdata[19:0];
                    default: ;
                endcase
            end else if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // read
    always @(*) ts_raddr = s_axi_araddr[6:2];

    always @(posedge clk) begin
        if (!rst_n) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'd0;
        end else begin
            s_axi_arready <= 1'b0;
            if (s_axi_arvalid && !s_axi_arready && !s_axi_rvalid)
                s_axi_arready <= 1'b1;
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                if (s_axi_araddr[7])
                    s_axi_rdata <= ts_rdata;
                else case (s_axi_araddr[6:2])
                    5'h00: s_axi_rdata <= ctrl;
                    5'h01: s_axi_rdata <= {31'd0, done};
                    5'h02: s_axi_rdata <= period;
                    5'h03: s_axi_rdata <= jitter;
                    5'h04: s_axi_rdata <= width;
                    5'h05: s_axi_rdata <= spacing;
                    5'h06: s_axi_rdata <= step;
                    5'h07: s_axi_rdata <= window;
                    5'h08: s_axi_rdata <= th_hi;
                    5'h09: s_axi_rdata <= th_lo;
                    5'h0A: s_axi_rdata <= expected;
                    5'h0B: s_axi_rdata <= tol;
                    5'h0C: s_axi_rdata <= count;
                    5'h0D: s_axi_rdata <= tx_count;
                    5'h0E: s_axi_rdata <= pair_total;
                    5'h0F: s_axi_rdata <= ila_decim;
                    5'h10: s_axi_rdata <= gs_dist_r;
                    5'h11: s_axi_rdata <= gs_speed_r;
                    5'h12: s_axi_rdata <= gs_flags;
                    5'h13: s_axi_rdata <= gs_eff_r;
                    5'h14: s_axi_rdata <= gs_rate_r;
                    5'h15: s_axi_rdata <= gs_distance_now;
                    5'h16: s_axi_rdata <= {derr_cnt, werr_cnt};
                    5'h17: s_axi_rdata <= 32'h444D4502;
                    default: s_axi_rdata <= 32'd0;
                endcase
            end else if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end
endmodule
