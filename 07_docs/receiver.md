# Receiver: `dme_pulse_pair_detector` (Milestone 2)

The receiver takes the modulated signal, recovers the pulse envelope, finds pulses, checks that two
pulses form a valid pair, and tells the processor with an interrupt. It also measures how long after
the transmitted pair the received pair arrived, which is what the distance calculation needs.

Everything runs on the 100 MHz PL clock, one sample per clock. All times below are in clock cycles
(1 cycle = 10 ns).

```
              dme_pulse_pair_detector (AXI-Lite IP)
             ┌───────────────────────────────────────────────────────────────────────┐
rx_in[11:0] ─┤► envelope_demod ──env──► pair_detector ──► counters ──► AXI registers  ├─► irq
 (signed)    │  x - OFFSET              TH_HI/TH_LO       PAIR_COUNT     STATUS        │
             │  |x|                     hysteresis        PAIR_DELAY     (pair_ready)  │
tx_p1 ───────┤► moving sum over AVG_N   P1 -> P2 check    LAST_SPACING                 │
             │                          vs EXPECTED±TOL   REJECT_COUNT                 │
             └───────────┬──────────────────┬──────────────────┬───────────────────────┘
                     env (debug)       pulse (debug)     pair_valid (debug)
```

## Files

| File | What it is |
|---|---|
| `08_legacy/rtl/envelope_demod.v` | Offset removal, rectifier and moving sum |
| `08_legacy/rtl/pair_detector.v` | Threshold detector, pair check, delay and counters |
| `08_legacy/ip_repo/dme_pulse_pair_detector_1_0/` | Packaged IP. `src/` holds copies of the two `08_legacy/rtl/` files; keep them identical |
| `08_legacy/ip_repo/.../hdl/dme_pulse_pair_detector_v1_0_S00_AXI.v` | AXI-Lite registers, STATUS, irq, and the two module instances |
| `08_legacy/sim/tb_rx_chain.v` | Testbench: pulse generator → modulator → demodulator → detector |
| `08_legacy/vitis/dme_m1_app/src/dme_rx.c/.h` | Driver (a copy also lived in `sw/` at the time) |
| `08_legacy/vitis/dme_m1_app/src/intc.c/.h` | Interrupt controller setup (a copy also lived in `sw/` at the time) |
| `08_legacy/vitis/dme_m1_app/src/main.c` | Starts the generator and receiver, prints a check every rate change |

## IP ports

| Port | Dir | Width | Meaning |
|---|---|---|---|
| `rx_in` | in | 12 | Received samples, signed. Aircraft: the ground station's `mod_out`. Ground station: the aircraft's `mod_out` |
| `tx_p1` | in | 1 | 1-cycle strobe when a pair is transmitted (`dme_ac/dme_ac_tx/dme_pulse_gen_0/pair_start`). Unused in the ground station |
| `irq` | out | 1 | High while a valid pair is waiting to be read (`pair_ready & IRQ_EN`). Level, active high |
| `env` | out | 23 | Debug: the moving sum (envelope) |
| `pulse` | out | 1 | Debug: high while inside a pulse |
| `pair_valid` | out | 1 | 1-cycle strobe per valid pair, at P2's rising edge. Also usable as a trigger by other blocks |
| `s00_axi` | | | AXI-Lite slave, 64-byte address space (16 registers) |

## Module: `envelope_demod`

```verilog
envelope_demod #(.IN_BITS(12), .MAX_N(2048)) (
    input  clk, enable,
    input  signed [11:0] rx_in,
    input         [11:0] offset,
    input         [10:0] avg_n,
    output reg    [22:0] env);
```

| Parameter | Default | Meaning |
|---|---|---|
| `IN_BITS` | 12 | Sample width |
| `MAX_N` | 2048 | Circular buffer depth. `avg_n` can be 1 to `MAX_N - 1` (2047) |
| `AW` | `$clog2(MAX_N)` = 11 | Buffer address width |
| `SUM_BITS` | `IN_BITS + AW` = 23 | Width of `env` |

What it does, one stage per clock:

1. **Remove DC offset:** `x = rx_in - offset`, 12-bit wrap-around. That works for signed samples
   (offset 0) and for unsigned ADC codes (offset about 2048).
2. **Rectify:** `mag = |x|`, unsigned, so `|-2048| = 2048` still fits.
3. **Moving sum:** a circular buffer (block RAM) holds the last `avg_n` values of `mag`. Every clock,
   `env <= env + newest - oldest`.
4. **Refill after enable:** for the first `avg_n` samples after `enable` goes high, the buffer still holds
   old data, so the oldest sample is treated as 0. `env` is held at 0 while `enable` is low.

How it demodulates: rectifying turns "amplitude of the carrier" into "average level". The moving sum is
a low-pass filter that removes the carrier ripple. With `avg_n` = exactly one carrier period
(100 cycles at 1 MHz), the window always holds a whole number of ripple cycles, so the ripple cancels.

- `env` is the **sum**, not divided by `avg_n`. Thresholds are in the same units.
- Delay: 4 clocks of pipeline plus about `avg_n / 2` from the averaging. Both pulses get the same
  delay, so pulse spacing is not affected.
- Change `avg_n` only while `enable` is low.

## Module: `pair_detector`

```verilog
pair_detector #(.ENV_BITS(23)) (
    input  clk, rst_n, enable, clear,
    input  [22:0] env, th_hi, th_lo,
    input  [31:0] expected, tol,
    input  tx_p1,
    output reg pulse, pair_valid,
    output reg [31:0] pair_count, reject_count, pair_delay, last_spacing);
```

1. **Threshold with hysteresis:** `pulse` goes high when `env > th_hi` and low when `env < th_lo`.
   `rise` is a 1-cycle strobe at the start of each pulse.
2. **Two counters, both saturating at 0xFFFFFFFF:**
   - `t_tx`: cycles since the last `tx_p1`.
   - `t_p1`: cycles since the last `rise`.
3. **On each `rise`:**
   - If a P1 is stored and `expected - tol <= t_p1 <= expected + tol`: valid pair. `pair_valid` pulses
     for one cycle, `pair_delay` gets the stored P1's `t_tx`, and `last_spacing` gets `t_p1`. The stored
     P1 is cleared, so the next pulse starts a new pair.
   - Otherwise this pulse becomes the stored P1, and its `t_tx` is saved.
4. **Counters:** `pair_count` counts valid pairs. `reject_count` counts stored P1s that were replaced
   without getting a valid P2. Both reset on `clear` or reset, not on `enable`.

While `enable` is low, `pulse` and the stored P1 are cleared. `pair_delay` and `last_spacing` hold their
last values until the next valid pair.

`tx_p1` is only used for `pair_delay`. Pairing works without it, so a second instance can be used as a
plain pair decoder with `tx_p1` tied to 0 (planned for the ground station in Milestone 3).

## Registers

Base addresses: aircraft `XPAR_DME_AC_DME_AC_RX_S00_AXI_BASEADDR` (0x43C10000), ground-station decoder
`XPAR_DME_GS_DME_GS_RX_S00_AXI_BASEADDR` (0x43C20000).

| Offset | Name | Access | Reset | Bits used | Meaning |
|---|---|---|---|---|---|
| 0x00 | CTRL | RW | 0 | [2:0] | bit 0 `ENABLE`, bit 1 `CLEAR`, bit 2 `IRQ_EN` |
| 0x04 | STATUS | R / W1C | 0 | [0] | bit 0 `PAIR_READY`: set on each valid pair, write 1 to clear |
| 0x08 | OFFSET | RW | 0 | [11:0] | Subtracted from `rx_in` |
| 0x0C | AVG_N | RW | 100 | [10:0] | Moving-sum length = carrier period in cycles, 1–2047 |
| 0x10 | TH_HI | RW | 71,600 | [22:0] | Pulse starts when `env > TH_HI` |
| 0x14 | TH_LO | RW | 58,600 | [22:0] | Pulse ends when `env < TH_LO` |
| 0x18 | EXPECTED | RW | 40,000 | [31:0] | P1 → P2 spacing of a valid pair (400 µs) |
| 0x1C | TOL | RW | 100 | [31:0] | Allowed spacing error (±1 µs) |
| 0x20 | PAIR_COUNT | RO | 0 | [31:0] | Valid pairs since reset or `CLEAR` |
| 0x24 | PAIR_DELAY | RO | 0 | [31:0] | `tx_p1` → received P1 of the last valid pair |
| 0x28 | LAST_SPACING | RO | 0 | [31:0] | P1 → P2 of the last valid pair |
| 0x2C | REJECT_COUNT | RO | 0 | [31:0] | Stored P1s that never got a valid P2 |
| 0x30–0x3C | spare | RW | 0 | | Unused |

Details:

- The reset values are the Milestone 2 settings. Software only needs to write `CTRL = 0x5`
  (enable + irq enable).
- `CLEAR` acts on the write itself: writing CTRL with bit 1 set gives a 1-cycle clear of `PAIR_COUNT`
  and `REJECT_COUNT`. The bit is stored but has no further effect, so later writes do not clear again
  unless they set it again.
- `STATUS`: if a new pair and a write-1-to-clear land in the same cycle, the new pair wins.
- `irq = PAIR_READY & IRQ_EN`. It stays high until software writes 1 to `STATUS`.
- Writes to the read-only offsets are accepted but ignored.
- OFFSET, AVG_N, TH_HI and TH_LO only use the bits listed; higher bits are ignored.

## Default thresholds

```
mod_out peak       = 4095 × 2047 / 4096       ≈ 2046
rectified average  = 2/π × 2046               ≈ 1303   (average of |sine| at the pulse top)
env peak           = AVG_N × 1303             ≈ 130,300 at AVG_N = 100   (simulation: ≈ 130,100)
TH_HI              = 0.55 × 130,300           ≈ 71,600
TH_LO              = 0.45 × 130,300           ≈ 58,600
```

If `AVG_N` changes, scale both thresholds by the same factor.

## What is measured where

| Value | From | To |
|---|---|---|
| `LAST_SPACING` | P1 crossing TH_HI | P2 crossing TH_HI. The two pulses are the same, so this equals start-to-start: 40,000 |
| `PAIR_DELAY` | `tx_p1` (start of the transmitted P1 envelope) | received P1 crossing TH_HI |
| `pair_valid`, irq | | P2 crossing TH_HI (the pair is only known to be valid then) |

`PAIR_DELAY` includes a fixed offset, `t_cal`: the sin² edge reaches 55% about 13.3 µs after the pulse
starts, plus about 0.5 µs of filter delay. With `rx_in` wired straight to `mod_out`,
**`PAIR_DELAY` = `t_cal` = 1,380 cycles** (simulation 1,380–1,381; board 1,380–1,391). The few-cycle
spread on the board comes from the carrier phase at the start of each pulse. Changing `TH_HI` or `AVG_N`
changes `t_cal`.

The falling crossing of TH_LO only ends `pulse`. Pulse width is not checked.

## Block design

Two instances. The aircraft one, `dme_ac/dme_ac_rx`:

| IP pin | Connected to |
|---|---|
| `rx_in` | `dme_gs/mod_out` (the ground station's reply) |
| `tx_p1` | `dme_ac/dme_ac_tx/dme_pulse_gen_0/pair_start` |
| `irq` | `processing_system7_0/IRQ_F2P[0]` (GIC interrupt ID 61) |
| `env`, `pulse`, `pair_valid` | `ila_0` probes |
| `s00_axi` | `ps7_0_axi_periph` |

The ground-station decoder, `dme_gs/dme_gs_rx`, takes `dme_ac/mod_out` and drives
`dme_ground_station_0/pair_valid_in`. It is built with `HAS_IRQ`, `HAS_TX_P1` and `HAS_DEBUG` off.

`dme_ac/dme_ac_tx` is a block-design hierarchy holding the DDS, `dme_pulse_gen_0` and `modulator_0`.

## Driver: `dme_rx.c`

Every register function takes the base address of one detector instance, so the same driver serves the
aircraft receiver (`dme_ac_rx`) and the ground-station decoder (`dme_gs_rx`). Only one instance (the
aircraft) uses the interrupt and the delay queue.

| Function | What it does |
|---|---|
| `void dme_rx_init(UINTPTR base)` | Writes CTRL = 0 (off) and STATUS = 1 (drops a stale pair) |
| `void dme_rx_enable(UINTPTR base, int on, int irq_on)` | Writes CTRL = `ENABLE`, plus `IRQ_EN` if `irq_on` (0x5 or 0x1), or 0. Overwrites the whole register. With `irq_on`, also empties the queue and resets the missed-pair count |
| `void dme_rx_isr(void *ref)` | Interrupt handler. `ref` is the interrupting instance's base address. Reads `PAIR_DELAY` and `PAIR_COUNT`, writes 1 to STATUS (irq drops), queues the delay, and counts a `PAIR_COUNT` jump of more than 1 as missed pairs |
| `int dme_rx_pop(u32 *delay)` | Takes the oldest queued delay. Returns 1 if there was one, 0 if the queue is empty |
| `void dme_rx_flush(void)` | Drops everything queued, e.g. after a range change |
| `u32 dme_rx_missed(void)` | Valid pairs whose delay was overwritten before the handler read it |
| `u32 dme_rx_pair_count(UINTPTR base)` | Reads `PAIR_COUNT` |
| `u32 dme_rx_last_spacing(UINTPTR base)` | Reads `LAST_SPACING` |
| `u32 dme_rx_reject_count(UINTPTR base)` | Reads `REJECT_COUNT` |

- The queue holds 32 delays, about 1 s at 27 pairs/s. The handler writes, the main loop reads. If the
  main loop falls behind, `dme_rx_pop` skips the entries that were overwritten.
- `missed` should stay 0. A pair is only lost if the handler runs more than ~425 µs late, the shortest
  time between two valid pairs.
- The handler must clear STATUS. The interrupt is level-sensitive, so otherwise it fires again
  immediately, forever.
- There are no setter functions for OFFSET, AVG_N, the thresholds, EXPECTED or TOL; the defaults are
  used. To change one, write it with `Xil_Out32(base + offset, value)` while `ENABLE` is 0.

**Platform build fix.** The IP packager generates a driver Makefile
(`08_legacy/ip_repo/.../drivers/dme_pulse_pair_detector_v1_0/src/Makefile`) that passes a bare `*.c` to the
compiler. Windows does not expand it, and the Vitis platform build fails with
`cc1.exe: fatal error: *.c: Invalid argument`. The committed Makefile uses `$(wildcard *.c)` and
`$(wildcard *.o)` instead. Re-packaging the IP can bring the bare `*.c` back; re-apply the fix if so,
and clean and rebuild the platform.

## Interrupt setup: `intc.c`

| Function | What it does |
|---|---|
| `int intc_init(void)` | Sets up the GIC (`XPAR_SCUGIC_SINGLE_DEVICE_ID`) and enables CPU interrupts. Returns 0, or -1 on failure |
| `int intc_connect(u32 irq_id, Xil_InterruptHandler handler, void *ref)` | Sets priority 0xA0 and level-high triggering, attaches the handler and enables the interrupt. Returns 0, or -1 on failure |

For the aircraft receiver: `intc_connect(XPAR_FABRIC_DME_AC_DME_AC_RX_IRQ_INTR, dme_rx_isr, (void *)base)`
(ID 61).

## Main program: `main.c`

Since Milestone 3 the main program runs the whole loop (transmitter, ground station, aircraft receiver)
and prints the measured distance; see the ground-station documentation for the commands and output.
The receiver-related parts:

1. Initialise both detectors (off), connect `dme_ac_rx`'s interrupt, then enable `dme_gs_rx` (no
   interrupt) and `dme_ac_rx` (with interrupt) before the transmitter starts, which avoids a startup reject.
2. Calibrate: with the ground station at 0 NM, average 27 `PAIR_DELAY` values into `PAIR_DELAY_0`
   (47,767 cycles in simulation).
3. Once a second, pop the queued delays and turn each into a distance:
   `(PAIR_DELAY - PAIR_DELAY_0) / 1235.6` cycles per NM.

The UART is read without blocking (`XUartPs_IsReceiveData`), so the loop never stops waiting for input.

`rejects` is cumulative since power-on. It may be 1–2 after changing the rate, because a rate change can
cut a pair in half. It should stay constant while the rate is steady.

## Simulation: `tb_rx_chain.v`

Runs the transmit chain at 1000 pairs/s (`period_cyc` = 100,000) into `envelope_demod` and
`pair_detector` with the default register values, for 3.5 ms (3 pairs). It needs the `dds_1mhz` DDS
Compiler IP in the simulation sources. Expected, once per pair:

```
valid pair: spacing=40000 delay=1380 count=N rejects=0 env_peak=~130100
```

## ILA

Probes `env`, `pulse` and `pair_valid`, next to the transmit signals. Use the capture condition
`sample_en == 1 OR pair_valid == 1`: `pair_valid` lasts one clock, so with decimation it is usually not
stored otherwise. The extra condition adds exactly one sample per pair.

Do not OR a long signal such as `pulse` into the capture condition. Every clock where it is high is then
stored, which stretches the pulses on screen and makes the sample axis no longer proportional to time.

## Limits

- **One stored P1.** A noise pulse inside the 350 µs gap replaces the real P1, and the real P2 then fails
  the spacing check. Only matters with noise (Milestone 4).
- **`PAIR_DELAY` is measured from the latest `tx_p1`.** Correct as long as each reply arrives before the
  next transmission: up to about 400 pairs/s with a 200 NM range.
- **Last value only.** `PAIR_DELAY` and `LAST_SPACING` are overwritten by each valid pair. Software reads
  them in the interrupt handler, which is fast enough at 25–30 pairs/s.
- **`EXPECTED - TOL` wraps** if `TOL > EXPECTED`. Keep `TOL` small.
- **Lowest carrier** is 100 MHz / 2047 ≈ 48.9 kHz (`AVG_N` maximum). Raise `MAX_N` for lower carriers;
  `env` and the thresholds then get wider.
