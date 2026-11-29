# Ground station: `dme_ground_station` (Milestone 3)

The ground station listens for the aircraft's interrogation, waits as long as the radio signal would
take to travel to a station R NM away and back, and answers with its own pulse pair. The aircraft
receiver measures that delay and turns it into a distance.

Everything runs on the 100 MHz PL clock. All times are in clock cycles (1 cycle = 10 ns).

```
dme_gs hierarchy (block design)

  rx_in ──► dme_gs_rx ──pair_valid──► dme_ground_station_0 ──envelope──► modulator_0 ──► mod_out
            (decoder:                 ┌─────────────────────────────┐        ▲
             2nd copy of the          │ reply_scheduler             │        │ 1 MHz
             M2 receiver IP)          │   efficiency (LFSR)         │   dds_compiler_0
                                      │   wait FIXED + 2R/c         │
                                      │ range_model  ◄ RANGE, RATE  │
                                      │ pulse_pair_core (one-shot)  │
                                      └─────────────────────────────┘
```

The decoder in front is a second copy of the Milestone 2 receiver IP (see [receiver.md](receiver.md)),
with no interrupt and `tx_p1` unused. The modulator and DDS are the same blocks the aircraft
transmitter uses; they sit outside the IP, next to it in the `dme_gs` hierarchy.

## Timing of one reply

```
aircraft P1 sent (pair_start)                                  t = 0
ground station decodes P2 (pair_valid at dme_gs_rx)            ~413.8 us   (400 us spacing + 13.8 us edge/filter)
reply envelope starts                                          + FIXED_DELAY (50 us) + 2R/c
aircraft sees reply P1 cross TH_HI (PAIR_DELAY)                + 13.8 us again
                                                               = PAIR_DELAY_0 + 12.356 us per NM
```

`PAIR_DELAY_0` is everything that is not distance (400 + 50 µs plus both detectors' edge delay):
47,767 cycles in simulation, 47,774–47,776 on the board. Software measures it at start-up (`calibrate()`)
with the ground station at 0 NM, so the threshold settings never need to be worked out by hand.

## Files

| File | What it is |
|---|---|
| `08_legacy/rtl/gs_reply_core.v` | Top of the reply logic: range_model + reply_scheduler + pulse_pair_core |
| `08_legacy/rtl/reply_scheduler.v` | Reply efficiency, the reply countdown, reply and busy counters |
| `08_legacy/rtl/range_model.v` | Distance model: range in cycles, moving at a signed rate, clamped to 0..200 NM |
| `08_legacy/rtl/pulse_pair_core.v` | The Milestone 1 pulse generator, with a new `ONESHOT` mode for replies |
| `08_legacy/rtl/ila_timestamp.v` | Debug only: µs since the last transmitted P1, as an ILA probe |
| `08_legacy/ip_repo/dme_ground_station_1_0/` | Packaged IP. `src/` holds copies of the `08_legacy/rtl/` files above; keep them identical |
| `08_legacy/ip_repo/.../hdl/dme_ground_station_v1_0_S00_AXI.v` | AXI-Lite registers and the `gs_reply_core` instance |
| `08_legacy/sim/tb_gs_chain.v` | Whole loop: aircraft TX → GS decoder → GS reply → aircraft RX, fixed and moving range |
| `08_legacy/sim/tb_reply_scheduler.v` | Reply efficiency at 100 / 75 / 50 / 40 / 0 % |
| `08_legacy/vitis/dme_m1_app/src/dme_gs.c/.h` | Driver (a copy also lived in `sw/` at the time) |
| `08_legacy/vitis/dme_m1_app/src/main.c` | UART commands, calibration and the once-a-second report |

## IP ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `pair_valid_in` | in | 1 | Decoded interrogation, from `dme_gs_rx/pair_valid` |
| `envelope` | out | 12 | Reply envelope, unsigned 0..4095, same format as `dme_pulse_gen` → `modulator_0` |
| `reply_start` | out | 1 | 1-cycle strobe when a reply pair starts |
| `busy` | out | 1 | Waiting for or playing a reply |
| `s00_axi` | | | AXI-Lite slave, 32-byte address space (8 registers) |

## Registers

Base address `XPAR_DME_GS_DME_GROUND_STATION_0_S00_AXI_BASEADDR` (0x43C30000).

| Offset | Name | Access | Reset | Meaning |
|---|---|---|---|---|
| 0x00 | CTRL | RW | 1 | bit 0 `ENABLE`, bit 1 `CLEAR` (clears REPLIES and BUSY_DROPS on the write itself) |
| 0x04 | FIXED_DELAY | RW | 5000 | Reply delay after the decoded P2, cycles (50 µs) |
| 0x08 | RANGE_DELAY | RW | 0 | 2R/c in cycles, 1235.6 per NM. **Write**: jump to this range. **Read**: the current range, which moves at RANGE_RATE |
| 0x0C | REPLIES | RO | 0 | Replies started |
| 0x10 | BUSY_DROPS | RO | 0 | Interrogations ignored because a reply was still waiting or playing |
| 0x14 | EFFICIENCY | RW | 100 | Percent of interrogations answered, 0..100 |
| 0x18 | SQUITTER | RW | 0 | Reserved for random squitter replies (not built yet) |
| 0x1C | RANGE_RATE | RW | 0 | Signed, 2^-32 cycles per cycle. + flying away, − towards. 1 knot = 14.74 |

- The ground station replies straight after reset (CTRL = 1, FIXED_DELAY = 50 µs, range 0). Software only
  sets the range, speed and efficiency.
- A write to RANGE_DELAY takes effect one cycle later and clears the fraction. Speed keeps running.
- Skipped replies (efficiency) are not counted anywhere: `decoded − REPLIES − BUSY_DROPS` is the number skipped.

## Module: `range_model`

```verilog
range_model #(.MAX_CYC(247120)) (
    input clk, rst_n, load,
    input  [31:0] init, rate,          // init: cycles; rate: signed, 2^-32 cycles per cycle
    output [31:0] range_delay);        // current 2R/c, cycles
```

- Position is 64 bits: `{cycles, 32-bit fraction}`. Every clock it adds the sign-extended `rate`.
- 1 knot = 1235.6 cycles/NM ÷ 3600 s ÷ 10^8 cycles/s × 2^32 = **14.74 LSB**. A 32-bit rate covers
  ±145,000 kt; software limits it to ±3000 kt.
- It stops at 0 (flying towards) and at `MAX_CYC` = 200 NM (flying away), and stays there until the
  rate changes sign or software loads a new range.
- The scheduler samples `range_delay` when it decodes each interrogation, so every reply uses the range at
  that moment. Even at 3000 kt the range only moves 0.002 NM during one round trip.

## Module: `reply_scheduler`

```verilog
reply_scheduler (
    input clk, rst_n, enable, clear, pair_valid_in, playing,
    input  [31:0] fixed_delay, range_delay, efficiency,
    output reg reply_start, waiting,
    output reg [31:0] reply_count, busy_drops);
```

1. **Efficiency:** a 16-bit LFSR (x^16 + x^14 + x^13 + x^11 + 1) runs every clock. `lfsr × 100 / 65536` is
   a uniform 0..99; the interrogation is answered if that is below `efficiency`. The comparison is
   registered (the multiply failed timing at 100 MHz when it was not).
2. **Countdown:** an accepted interrogation loads `fixed_delay + range_delay − 1`; `reply_start` fires
   exactly `fixed_delay + range_delay` cycles after `pair_valid_in`.
3. **Busy:** while waiting or while the reply pair plays (450 µs), new interrogations are dropped and
   counted in `busy_drops`. This limits the rate: at 200 NM a reply takes 50 + 2471 + 450 µs ≈ 3 ms, so
   above ~330 pairs/s some interrogations are dropped.

## Module: `pulse_pair_core` (`ONESHOT = 1`)

The Milestone 1 pulse generator, reused. With `ONESHOT = 1` it waits for `trigger`, plays one pair (same
raised-cosine 50 µs pulses, 350 µs gap, from `raised_cosine_5000.mem`) and goes idle. `period_cyc` is
unused. `busy` is high while it plays. The aircraft transmitter still uses `ONESHOT = 0`.

## Module: `ila_timestamp` (debug)

A block-design module reference (not inside any IP), connected to `pair_start` and ILA `probe7`.
`time_us` counts microseconds since the last transmitted P1: 0 on the `pair_start` cycle, then +1 every
100 cycles, stopping at 65535. It does not depend on the ILA trigger, so it works when triggering on
`pair_start` or `pair_valid`, and it works with any decimation.

Reading the ILA with it:

| Event | `time_us` |
|---|---|
| Aircraft P1 starts | 0 |
| Aircraft P2 starts | 400 |
| Reply P1 crosses TH_HI at the aircraft | ≈ 478 + 12.36 × NM |
| `pair_valid` at the aircraft (reply P2) | ≈ 878 + 12.36 × NM |

## Driver: `dme_gs.c`

| Function | What it does |
|---|---|
| `void gs_init(UINTPTR base)` | Off, speed 0, range 0, efficiency 100 |
| `void gs_enable(int on)` | CTRL = 1 or 0 |
| `int gs_set_range_cnm(u32 cnm)` | Range in 0.01 NM, 0..20000. Writes `round(cnm × 12356 / 1000)` cycles. −1 if out of range |
| `u32 gs_range_cnm(void)` | Reads the current range back (moves while speed ≠ 0) |
| `int gs_set_speed_kt(s32 kt)` | ±3000 kt. Writes `round(kt × 12356 × 2^32 / 3.6e12)` to RANGE_RATE |
| `s32 gs_speed_kt(void)` | The last speed set |
| `int gs_set_efficiency(u32 pct)` / `u32 gs_efficiency(void)` | 0..100 |
| `u32 gs_replies(void)` / `u32 gs_busy_drops(void)` | Counters |

`GS_CYC_PER_10NM` = 12356 (2 × 18,520 m ÷ c × 100 MHz for 10 NM) is used everywhere, so the 0.01 NM steps
are exact integers.

## UART commands (`main.c`)

115200 baud. Any other key prints the help.

| Command | Example | What it does |
|---|---|---|
| `r <NM>` | `r 50`, `r 12.5` | Range 0–200 NM, 0.01 NM steps. Waits one period and flushes old replies |
| `v <kt>` | `v -450`, `v 0` | Speed ±3000 kt, + away, − towards. Stops at 0 and 200 NM |
| `e <%>` | `e 40` | Reply efficiency 0–100 % |
| `p <pps>` | `p 27` | Interrogation rate 1–2222 pairs/s, and prints the ILA sample spacing |
| `c` | | Recalibrate `PAIR_DELAY_0` at 0 NM (puts range, speed and efficiency back afterwards) |
| `s` | | Pause / resume the report. Counters keep running |

Report, once a second, counts per second:

```
GS  range   126.36 NM  -2000 kt | rx  27  tx  27 100% (set 100%)  busy 0  bad 0
AC  meas    126.63 NM  27 pairs | tx  27  rx  27  bad 0  missed 0  gate 0  spread 126.36..126.91
```

| Field | Meaning |
|---|---|
| GS range, kt | The model's range now, and the speed set |
| GS rx / tx | Interrogations decoded / replies sent, with the actual and set efficiency |
| GS busy | Interrogations ignored because a reply was still in progress |
| GS bad, AC bad | Pulses that did not form a valid pair (`REJECT_COUNT` of that decoder) |
| AC meas, pairs | Average distance from this second's replies, and how many |
| AC tx / rx | Interrogations sent / replies decoded |
| AC missed | Replies decoded but not read by the interrupt handler in time |
| AC gate | Replies outside −1..201 NM, which cannot belong to the last interrogation |
| AC spread | Lowest..highest single distance this second. About one second of travel when moving |

While moving, `meas` trails `range` by half a second of travel (the average sits in the middle of the
second): 0.28 NM at 2000 kt.

## Simulation

Both are self-checking and print `PASS`.

- **`tb_gs_chain.v`**: aircraft transmitter at 1000 pairs/s → GS decoder → `gs_reply_core` → modulator →
  aircraft receiver. Checks the reply delay at 0 NM, 20 NM (24,700 cycles), 10 NM, while moving at
  ~1000 cycles per 150,000, and the clamps at 0 and 200 NM. Needs `dds_1mhz` (or `sine_source.v` in its
  place) and `raised_cosine_5000.mem` in the simulation sources. Last result: 11/11 pairs, delays within
  3 cycles, moved 2999 cycles for 3000 expected.
- **`tb_reply_scheduler.v`**: 4000 interrogations at each efficiency. Last result: 100 / 75 / 50 / 40 / 0 %
  exactly, no busy drops.

## Limits

- **No squitters** (random replies with no interrogation) and no other aircraft. The aircraft hears
  only its own replies.
- **Range ambiguity above ~330 pps at 200 NM.** The reply arrives after the next interrogation, so the
  aircraft times it from the wrong one; the gate rejects it.
- **Efficiency streaks.** The LFSR is sampled at the interrogation period, so over a few seconds the
  answered share can run a few points high or low. It averages out over minutes.
- **Interrupt queue of 32.** Above ~32 replies/s the oldest are overwritten before the report reads them
  (not counted as missed). Fine at 25–30 pps.
