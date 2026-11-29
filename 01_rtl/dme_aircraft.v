`timescale 1ns / 1ps
// dme_aircraft.v - the whole aircraft DME behind one AXI-Lite slave. Used in the block design
// as a module reference ("DME" in the professor's example).
//
// The aircraft only sends pulses (tx_pulse, tx_data) and listens to the reply signal (rxin =
// the GS's o_gs_out). It has no connection to the ground station's settings or status: those
// are set from a VIO in the "ATC" hierarchy, as in 07_docs/gs_example_1.png.
//
// Register map (byte offsets). Reset values let the loop run with no software at all.
//   0x00 CTRL        RW 0x3      bit0 TX_EN, bit1 RX_EN, bit2 IRQ_EN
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
//   0x5C ID          RO 0x444D4503 ("DME", version 3: no ground-station registers)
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

    // the radio link: our interrogation out, the received signal in
    output wire               tx_pulse,      // -> GS i_dme_pulse (mod = 1)
    output wire signed [11:0] tx_data,       // -> GS i_dme_data  (mod = 0)
    input  wire signed [11:0] rxin,          // <- GS o_gs_out: replies and squitters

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
    reg        clear_done;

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
        .clk(clk), .rst_n(rst_n), .enable(ctrl[1]), .src_pulse(1'b0),
        .rx_data(rxin), .rx_pulse_in(1'b0),
        .th_hi(th_hi), .th_lo(th_lo), .expected(expected), .tol(tol), .window(window),
        .tx_p1(tx_p1), .clear_done(clear_done), .ts_raddr(ts_raddr), .ts_rdata(ts_rdata),
        .env(dbg_env), .pulse(dbg_pulse), .pair_valid(dbg_pair_valid), .win_open(dbg_win_open),
        .done(done), .count(count), .pair_total(pair_total));

    assign irq       = done & ctrl[2];
    assign dbg_tx_p1 = tx_p1;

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
                    5'h17: s_axi_rdata <= 32'h444D4503;
                    default: s_axi_rdata <= 32'd0;
                endcase
            end else if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end
endmodule
