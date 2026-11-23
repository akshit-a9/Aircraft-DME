# Final design: aircraft DME + the professor's ground station

After the 2 Nov class update the pulses are 7 µs, spaced 12 µs apart, on a 10 MHz carrier, and the
ground station (GS) is the professor's `groundStation` IP. Our Milestone 3 ground station is no
longer in the design (its files stay in the repo).

```
              Zynq PS (sw/main.c)
                 │ AXI-Lite (0x43C00000)          ▲ IRQ_F2P[0] = 61, once per listening window
                 ▼                                │
   ┌──────────────── dme_aircraft (rtl/dme_aircraft.v, module reference) ───────────────┐
   │ dme_tx: pair every 1/rate s + random jitter ──tx_pulse / tx_data──►                │
   │ dme_rx: envelope ─► pulse ─► pair check ─► window: timestamp every pair ─► irq     │
   │ GS control registers ─────────────────────────────────────────────────────►        │
   └──────────────┬──────────────────────────────────────▲─────────────────────────────┘
                  ▼                                       │ o_gs_out, o_gs_pulse,
        groundStation (docs/groundStationexample)  ───────┘ o_distance, errors
```

Everything runs on FCLK0 = 100 MHz. 1 cycle = 10 ns.

## Build

Nothing is edited by hand in Vivado: the scripts create the project, the block design, the
bitstream, the Vitis workspace and the program.

```
cd D:\Source_Codes\01_Ongoing\01_Aircraft_DME
vivado -mode batch -source scripts/build.tcl -tclargs zybo     (or zed; 2nd arg 0 = modulated GS input)
xsct scripts/vitis.tcl zybo
xsct scripts/run.tcl zybo                                      (programs the board and starts the program)
```

Outputs go to `build/<board>/` (ignored by git). The professor's GS IP is in `docs/groundStationexample`
and is part of the repository, so a fresh clone builds as it is.

## Files

| File | What it is |
|---|---|
| `rtl/dme_aircraft.v` | Top: AXI-Lite registers, GS control lines, error counters, ILA helpers |
| `rtl/dme_tx.v` | Interrogator: half-sine pulse pair, PRF jitter, 10 MHz carrier (10-entry table) |
| `rtl/dme_rx.v` | Receiver: 10-sample sum-of-squares envelope, hysteresis, pair check, listening window, 32 timestamps |
| `rtl/half_sine_1024.mem` | Pulse shape, made by `scripts/half_sine_lut.py` |
| `sim/tb_dme_system.v` | dme_aircraft + groundStation, self-checking |
| `sim/gs_ip_models.v` | Simulation stand-ins for the GS's FIFO, dividers and DDS |
| `constraints/gs_timing.xdc` | Two 2-cycle timing exceptions around the GS IP (see Timing) |
| `scripts/build.tcl`, `vitis.tcl`, `run.tcl` | Build and run |
| `sw/main.c`, `sw/dme.h`, `sw/intc.c/.h` | The program |

## Registers (`sw/dme.h`)

| Offset | Name | Reset | Meaning |
|---|---|---|---|
| 0x00 | CTRL | 0x3 | bit0 TX, bit1 RX, bit2 IRQ, bit3 RX_SRC (1 = take `o_gs_pulse` instead of demodulating `o_gs_out`) |
| 0x04 | STATUS | 0 | bit0 DONE: a window closed. Write 1 to clear (drops the irq) |
| 0x08 | PERIOD | 1,000,000 | Cycles between interrogations before jitter |
| 0x0C | JITTER | 0x1FFFF | Extra random cycles per interrogation = LFSR & JITTER (up to 1.31 ms) |
| 0x10 | WIDTH | 700 | Pulse width, cycles |
| 0x14 | SPACING | 1200 | P1 start → P2 start, cycles |
| 0x18 | STEP | 95870 | Shape-table step, (1024 << 16) / WIDTH |
| 0x1C | WINDOW | 380,000 | Listening time after each interrogation (3.8 ms) |
| 0x20 / 0x24 | TH_HI / TH_LO | 6000 / 4000 | Envelope thresholds (peak ≈ 20,500) |
| 0x28 / 0x2C | EXPECTED / TOL | 1202 / 60 | Reply P1 → P2 spacing and tolerance |
| 0x30 | COUNT | | Pairs in the last window (only the first 32 are stored) |
| 0x34 / 0x38 | TX_COUNT / RX_PAIRS | | Interrogations sent / valid pairs received |
| 0x3C | ILA_DECIM | 4 | ILA capture strobe period |
| 0x40 | GS_DISTANCE | 0 | GS `i_distance`, metres |
| 0x44 | GS_SPEED | 200 | GS `i_speed`, m/s |
| 0x48 | GS_FLAGS | 0 | bit0 fly, bit1 away, bit2 squitter |
| 0x4C | GS_EFF | 100 | GS `i_efficiency`, % |
| 0x50 | GS_SQ_RATE | 2500 | GS `i_pulse_rate`, squitter pairs/s |
| 0x54 | GS_DIST_NOW | | GS `o_distance` |
| 0x58 | GS_ERRORS | | [15:0] width-error rises, [31:16] spacing-error rises |
| 0x5C | ID | 0x444D4502 | Checked by the program at start-up |
| 0x80–0xFC | TS[0..31] | | P1 time of each pair in the last window, cycles after our P1 |

## How the distance is found

0. **Envelope.** `dme_rx` adds up x² over the last 10 samples (one 10 MHz carrier period). With 10
   samples per period, Σcos² = 5 whatever the carrier phase, so the threshold point does not move with
   the phase. This matters because the GS's DDS step is `0x1999999A`, slightly more than the exact
   429496729.6 for 10 MHz. Its carrier runs 0.009 Hz fast, so the phase turns slowly against our clock.
   The first version added up |x|, which changes by ±5 % with the phase. On the Zybo the distance at
   0 m then wandered between 1 and 10 m with a 10.7 s period (107 s per carrier turn ÷ 10).
1. **Timing in hardware.** Each interrogation opens a 3.8 ms window. Every valid pair heard in it
   stores the time of its P1, in cycles since our P1. At the end of the window the processor gets one
   interrupt and copies the list.
2. **Calibration.** With the GS at 0 m and no squitter, the program averages 50 replies: this is the
   fixed delay D0 (≈ 5150 cycles: the GS's 50 µs plus the pipelines and the threshold point).
3. **Distance.** `r = t − D0` is the round trip. The GS delays each way by
   `floor(metres × 334 × 33 / 32768)` cycles, so `metres = (r + 1) × 32768 / 22044`
   (the +1 makes up for the two floors). This is the GS's own scale, 0.8 % above the speed of light,
   so the measured distance matches the set one.
4. **Squitter rejection.** The GS's squitters are periodic. The interrogation period gets a random
   0–1.31 ms extra each time, so squitters land at random delays and ours at the same delay every time.
   - SEARCH (100 pps): histogram of the last 15 windows in 1.28 µs bins. Lock when two neighbouring
     bins hold replies from 7 windows (expected ~9 at 60 % efficiency, ~0.1 from squitters).
   - TRACK (30 pps): take the pair closest to the median of the last 5 replies, within ±1.2 km
     (the GS jumps 1 km at a time). 15 windows in a row without one: back to SEARCH.
   - The printed distance is that median of the last 5 replies (about 0.2 s). A squitter that slips
     into the gate does not move it, and it follows a 1 km step within about 0.2 s. A per-second
     median, used at first, lagged a whole kilometre in about half of the seconds with a step.
5. **Speed.** The GS moves in 1 km steps every ⌊1000 / v⌋ s. The program times the steps:
   speed = 1000 m × steps / time, over up to the last 4 steps. 150 m/s therefore reads 166 m/s,
   which is what the GS really does.
   - The GS's step timer keeps running through a speed or direction change, so the first step after
     `v` still comes after the old period. When a step period differs from the previous one by more
     than 12%, the older steps are dropped, and the new speed shows at the first new-length period.
     A direction change keeps the history: the period across it is still a full one.
   - Fly off freezes the GS's timer. No step for 1.5 × the last period + 1 s shows `speed ---`. A step
     after a longer gap than that starts the history again, so the pause is never taken for a slow speed.

## Simulation

`sim/tb_dme_system.v` (xsim; sources listed in its header) checks, for GS input modes 1 and 0:
calibration, static distance at 1.234 / 10 / 50 km within ±6 m, squitter at 2500 pps, efficiency 60 %,
the `o_gs_pulse` path, and zero GS width/spacing errors. Last result: all pass in both modes.
Errors were within ±2 m with square pulses and ±4 m with modulated input.

The simulated DDS is exactly 10 MHz, so that test cannot see the carrier-phase drift. `sim/tb_rx_phase.v`
feeds `dme_rx` one GS-style pulse at 20 carrier phases between 0° and 36°. The point where the receiver
sees the pulse start moved by 7 cycles (≈ 10 m) with the old |x| envelope and does not move with x².

## Timing

Without exceptions the design misses 100 MHz by 0.72 ns. Both failing paths have two cycles by design,
and `constraints/gs_timing.xdc` says so. Zybo build: worst setup slack −0.716 ns without the
exceptions, **+0.943 ns** with them; hold +0.025 ns. Utilisation: 10 % LUTs, 34 % block RAM, 6 DSPs.

1. Inside the GS, `delayModel.v` computes `i_dist_m*334*33/32768` in one cycle, but only loads it into
   `delayCounter` at least 3 clocks after the distance changes.
2. Our GS settings registers (distance, speed, flags, efficiency, squitter rate) only change on a
   software write.

Our own transmitter originally failed too (pulse position → table-address multiply → table read in
one cycle). It is now two pipeline stages, so no exception covers it.

## Limits

- GS range is 0–389 km (its 32-bit maths wraps above 389,672 m), not the 750 km in the notes.
- Speeds below 24 m/s overflow inside the GS's distance model.
- Each 1 km step resets the GS's delay FIFO, so the reply in flight is lost (one miss per step).
- 32 timestamps per window. At 2500 pps there are about 10.
- The GS loads `i_distance` only when the value changes. The `d` command writes the distance ± 1 m
  first, so setting the same value again (after flying away from it) still works.
- With squitter on, distances read about 3 m higher (2 cycles). The GS's output mux stays on the last
  source, usually the squitter, and takes 1–2 clocks to switch to the reply.
