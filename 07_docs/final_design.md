# Final design: aircraft DME + the professor's ground station

After the 2 Nov class update the pulses are 7 µs, spaced 12 µs apart, on a 10 MHz carrier, and the
ground station (GS) is the professor's `groundStation` IP. Our Milestone 3 ground station is no
longer in the design (its files stay in the repo).

The block design follows the professor's example (`gs_example_1.png`, kept locally, not in the repository): the GS sits in an
**ATC** hierarchy with a **VIO** that sets every one of its inputs. The aircraft is connected to the
GS only by the radio link: its interrogation goes out, the GS's `o_gs_out` comes back. The aircraft
cannot see or set anything in the GS.

```
              Zynq PS (05_sw/main.c)
                 │ AXI-Lite (0x43C00000)          ▲ IRQ_F2P[0] = 61, once per listening window
                 ▼                                │
   ┌──────────── dme_aircraft (01_rtl/dme_aircraft.v, module reference, "DME") ────────────┐
   │ dme_tx: pair every 1/rate s + random jitter ──────────────── tx_pulse / tx_data ──►│──┐
   │ dme_rx: envelope ─► pulse ─► pair check ─► window: timestamp every pair ─► irq     │  │
   └──────────────────────────────────────────────────────────────────── rxin ◄─────────┘  │
                                                                             ▲             │
   ┌──────────── ATC ───────────────────────────────────────────────────────┼─────────────▼┐
   │  vio ──(distance, speed, direction, fly, efficiency, squitter...)──► groundStation   │
   │  vio ◄──(o_distance, width / delay error)─────────────────────────── o_gs_out ──────►│
   └──────────────────────────────────────────────────────────────────────────────────────┘
   ila watches tx, the reply, our envelope / pulse / pair, o_distance and the GS errors
```

Everything runs on FCLK0 = 100 MHz. 1 cycle = 10 ns.

## Build

Nothing is edited by hand in Vivado: the scripts create the project, the block design, the
bitstream, the Vitis workspace and the program.

```
cd <path-to>\Aircraft-DME
vivado -mode batch -source 06_scripts/build.tcl -tclargs zybo     (or zed; 2nd arg 0 = modulated GS input)
xsct 06_scripts/vitis.tcl zybo
xsct 06_scripts/run.tcl zybo                                      (programs the board and starts the program)
```

Outputs go to `build/<board>/` (ignored by git). The professor's GS IP is in `04_ground_station_ip`
and is part of the repository, so a fresh clone builds as it is.

## Setting the ground station: the VIO

In Vivado: Open Hardware Manager → Auto Connect → `hw_vio_1`. Add all probes. The outputs (start
values in brackets) drive the GS inputs; the inputs show what the GS is doing.

| VIO probe | GS input | Start | |
|---|---|---|---|
| `set_pulse_en` | `i_pulse_en` | 1 | keep 1 |
| `set_distance_m` | `i_distance` | 0 | metres, 0–389,000 |
| `set_ident` | `i_ident` | 0 | keep 0 |
| `set_away` | `i_direction` | 0 | 0 towards, 1 away |
| `set_efficiency` | `i_efficiency` | 100 | % |
| `set_fly` | `i_var_distance` | 0 | 1 = fly |
| `set_squitter_on` | `i_squitter_en` | 0 | |
| `set_jitter` | `i_jitter_en` | 0 | keep 0 |
| `set_squitter_pps` | `i_pulse_rate` | 2500 | pairs/s |
| `set_speed_mps` | `i_speed` | 200 | m/s, 24–200 |
| `gs_distance_now` (input) | `o_distance` | | where the GS is now |
| `gs_width_error`, `gs_delay_error` (inputs) | error outputs | | 1 = our pulse was rejected |

The widths and order of the ten outputs are the professor's. The three inputs are ours, so that
the GS's live distance can be read next to what the aircraft prints. The GS loads `i_distance`
only when the value changes.

## Files

| File | What it is |
|---|---|
| `01_rtl/dme_aircraft.v` | The aircraft: AXI-Lite registers, transmitter, receiver, ILA helpers. Ports: `tx_pulse`, `tx_data`, `rxin`, `irq` |
| `01_rtl/dme_tx.v` | Interrogator: half-sine pulse pair, PRF jitter, 10 MHz carrier (10-entry table) |
| `01_rtl/dme_rx.v` | Receiver: 10-sample sum-of-squares envelope, hysteresis, pair check, listening window, 32 timestamps |
| `01_rtl/half_sine_1024.mem` | Pulse shape, made by `06_scripts/half_sine_lut.py` |
| `02_sim/tb_dme_system.v` | dme_aircraft + groundStation, GS set by testbench "VIO" registers, self-checking |
| `02_sim/gs_ip_models.v` | Simulation stand-ins for the GS's FIFO, dividers and DDS |
| `03_constraints/gs_timing.xdc` | Two 2-cycle timing exceptions around the GS IP (see Timing) |
| `06_scripts/build.tcl`, `vitis.tcl`, `run.tcl` | Build and run |
| `06_scripts/dme_viz.py` | Live plots of the report, and a command box |
| `05_sw/main.c`, `05_sw/dme.h`, `05_sw/intc.c/.h` | The program |

## Registers (`05_sw/dme.h`)

| Offset | Name | Reset | Meaning |
|---|---|---|---|
| 0x00 | CTRL | 0x3 | bit0 TX, bit1 RX, bit2 IRQ |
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
| 0x5C | ID | 0x444D4503 | Version 3 (no GS registers). Checked by the program at start-up |
| 0x80–0xFC | TS[0..31] | | P1 time of each pair in the last window, cycles after our P1 |

There are no ground-station registers: offsets 0x40–0x58 read 0.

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
2. **Fixed delay D0.** Built into the program as 5153 cycles (51.53 µs: the GS's 50 µs plus the
   detection delay), measured on both boards with the GS at 0 m. To re-measure: set the GS to 0 m on
   the VIO, wait for TRACK, type `c`. Whatever the aircraft measures then is fixed delay, and is added
   to D0. The operator tells the aircraft "this is 0 m"; the aircraft reads nothing from the GS.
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
     into the gate does not move it, and it follows a 1 km step within about 0.2 s.
   - A new distance set on the VIO is outside the gate: after 15 empty windows (0.5 s) the aircraft
     searches again and locks on the new distance, under 1 s in all. Nobody tells it.
5. **Speed.** The GS moves in 1 km steps every ⌊1000 / v⌋ s. The program times the steps:
   speed = 1000 m × steps / time, over up to the last 4 steps. 150 m/s therefore reads 166 m/s,
   which is what the GS really does.
   - The GS's step timer keeps running through a speed or direction change, so the first step after
     a new speed still comes after the old period. When a step period differs from the previous one by
     more than 12%, the older steps are dropped, and the new speed shows at the first new-length period.
     A direction change keeps the history: the period across it is still a full one.
   - Fly off freezes the GS's timer. No step for 1.5 × the last period + 1 s shows `speed ---`. A step
     after a longer gap than that starts the history again, so the pause is never taken for a slow speed.

## Simulation

`02_sim/tb_dme_system.v` (xsim; sources listed in its header) checks, for GS input modes 1 and 0:
the ID, that no GS registers are left in the aircraft, the zero delay, static distance at
1.234 / 10 / 50 km within ±6 m, squitter at 2500 pps, efficiency 60 %, and zero GS width/spacing
errors. The GS settings are testbench registers, as the VIO on the board. Last result: all pass in
both modes; D0 = 5153 cycles (mod 1) and 5183 (mod 0).

The simulated DDS is exactly 10 MHz, so that test cannot see the carrier-phase drift. `02_sim/tb_rx_phase.v`
feeds `dme_rx` one GS-style pulse at 20 carrier phases between 0° and 36°. The point where the receiver
sees the pulse start moved by 7 cycles (≈ 10 m) with the old |x| envelope and does not move with x².

## Timing

ZedBoard build with the VIO: worst setup slack **+1.211 ns**, hold +0.032 ns at 100 MHz.
Utilisation: 10.6 % LUTs, 34 % block RAM (mostly the ILA), 7 DSPs.

Two paths have two clock cycles by design, and `03_constraints/gs_timing.xdc` says so:

1. Inside the GS, `delayModel.v` computes `i_dist_m*334*33/32768` in one cycle, but only loads it into
   `delayCounter` at least 3 clocks after the distance changes.
2. The GS settings come from the VIO and only change when someone types a new value.

Our own transmitter originally failed too (pulse position → table-address multiply → table read in
one cycle). It is now two pipeline stages, so no exception covers it.

## Limits

- GS range is 0–389 km (its 32-bit maths wraps above 389,672 m), not the 750 km in the notes.
- Speeds below 24 m/s overflow inside the GS's distance model.
- Each 1 km step resets the GS's delay FIFO, so the reply in flight is lost (one miss per step).
- 32 timestamps per window. At 2500 pps there are about 10.
- With squitter on, distances read about 3 m higher (2 cycles). The GS's output mux stays on the last
  source, usually the squitter, and takes 1–2 clocks to switch to the reply.
- D0 is built in for square-pulse GS input (mod = 1). With mod = 0 it is 30 cycles longer: zero with `c`.
