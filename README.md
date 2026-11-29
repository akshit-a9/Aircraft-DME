# Aircraft DME: Hardware/Software Co-Design on a Zynq FPGA

Course project for **EEE G626: Hardware Software Codesign**.
Status: **finished** (Nov 2026). Project log: [OneDrive](https://1drv.ms/w/c/06f09f519dbeff77/IQCykgljnG60RaGp86mgqrDcAasBfqD8U_PZJCh41xIaxtE?e=S0UaEu)

![Live view of the aircraft measuring its distance while flying towards the ground station at 200 m/s](07_docs/screenshots/04_Squitter_and_flying_at_60.png)

*The live viewer while the aircraft flies towards the ground station at 200 m/s. Orange is the
distance the aircraft measured, blue is the true distance. This holds even though the station
answers only 60 % of the time and also sends 2500 decoy pulse pairs a second.*

## What it is

A **DME (Distance Measuring Equipment)** is the radio system an aircraft uses to find out how far
it is from a ground beacon:

1. The aircraft sends a **pair of radio pulses** (the "interrogation").
2. The ground station hears it, waits a fixed **50 µs**, and sends a pulse pair back (the "reply").
3. The aircraft times the round trip. Distance = (round-trip time − 50 µs) × speed of light ÷ 2.

The ground station also sends random **squitter** pulses for other aircraft and does not answer
every interrogation. The aircraft has to pick its own replies out of that noise.

This project builds the **aircraft side** on a Xilinx Zynq-7020 chip (Zybo Z7-20 or ZedBoard
board). The ground station is a hardware block provided by the course instructor, and it runs on
the same chip. Real radios are replaced by a wire that carries the radio signal as samples. That
wire is the only link between the two, so the aircraft cannot cheat by reading the ground
station's settings.

### Terms used below

| Term | Meaning |
|---|---|
| **Zynq** | A chip with an ARM processor and an FPGA (reprogrammable logic) side by side |
| **PS / PL** | Processing System (the ARM, runs C) / Programmable Logic (the FPGA, runs Verilog) |
| **AXI-Lite** | The bus the ARM uses to read and write registers in the FPGA logic |
| **IP** | A reusable hardware block, like a library in software |
| **Interrogation / reply** | The aircraft's pulse pair / the ground station's answer |
| **Squitter** | Random pulse pairs the ground station sends anyway (for other aircraft); noise to us |
| **Reply efficiency** | The share of interrogations the ground station answers (here down to 60 %) |
| **VIO** | Virtual I/O: knobs inside the FPGA that you turn from Vivado on the PC. Used to set the ground station's distance, speed, etc. |
| **ILA** | Integrated Logic Analyzer: an oscilloscope inside the FPGA, viewed in Vivado |
| **ATC** | The block-design group that holds the ground station and its VIO (named after air traffic control) |

## How it works

The work is split between hardware (the FPGA, **PL**) and software (the ARM, **PS**):

```
          ARM core (05_sw/main.c)                        what the user sees
   search / track logic, distance, speed  ──UART──►  "AC TRACK 100.001 km speed 199 m/s"
          ▲ AXI-Lite registers   ▲ one interrupt per listening window
          │                      │
   ┌──────┴──────────── dme_aircraft (01_rtl) ─────────────────────┐
   │ transmitter: 7 µs half-sine pulses, 12 µs apart, 10 MHz carrier│──► tx ─┐
   │ receiver:    envelope ► pulse ► pair check ► timestamp (10 ns) │◄── rx ─┤
   └────────────────────────────────────────────────────────────────┘        │
                                                                             │
   ┌──────── ATC: instructor's groundStation IP (04_ground_station_ip) ──────┘
   │ distance, speed, efficiency, squitter set from a VIO in Vivado
   └─────────────────────────────────────────────────────────────────
```

- **Hardware does the fast, exact work.** It sends the pulse pairs, demodulates what comes back,
  checks that two pulses really form a pair, and stamps the arrival time of every pair heard in a
  3.8 ms window, accurate to one 10 ns clock.
- **Software does the thinking.** Once per window it reads those timestamps and works out which
  one is the reply to its own interrogation:
  - **Search:** the interrogation time is randomly jittered, so the real reply always lands at the
    same delay while squitters land at random delays. A histogram over 15 windows finds it.
  - **Track:** once locked, it follows the reply inside a narrow gate and prints distance and speed
    once a second. If 15 windows in a row miss, it goes back to search.

Full design notes (registers, maths, timing, limits): [07_docs/final_design.md](07_docs/final_design.md).

## Results

All six requirements were met on the board, with the distance within a few metres of the value
set on the ground station:

| # | Requirement | Result |
|---|---|---|
| 1 | Static distance, 0–389 km | Error ±3 m |
| 2 | Aircraft flying towards / away | Follows every 1 km step, speed shown |
| 3 | Ground station answers only 60 % of the time | Missing replies skipped, stays locked |
| 4–6 | Squitter up to 2500 pulse pairs/s (+ flying, + 60 %) | Squitters rejected, stays locked |

| Static distances (0 → 389 km → 0) | Flying, 60 % efficiency |
|---|---|
| ![Static distances](07_docs/screenshots/01_Static_Distances.png) | ![Efficiency at 60 %](07_docs/screenshots/03_Efficiency_at_60.png) |

Our pulse pair (top) and the ground station's reply 5 km later (middle), captured on the ILA:

![ILA capture of one round trip at 5 km](07_docs/screenshots/05_ILA_at_5KM.png)

More screenshots and what each shows: [07_docs/screenshots/](07_docs/screenshots/).

## How to run it

### You need

- **Vivado + Vitis 2022.2** (other versions may need small Tcl changes)
- Board files for your board: Vivado → *Tools → Vivado Store → Boards* → install Zybo Z7-20 or ZedBoard
- A **Zybo Z7-20** or **ZedBoard**, set to JTAG boot, with the USB PROG/UART cable connected
- Optional, for the live plots: Python 3 with `pip install pyserial matplotlib`

Clone into a short path (e.g. `D:\dme`): Vivado on Windows can fail on paths longer than 260 characters.

### Build and run (three commands, from the repository root)

```
vivado -mode batch -source 06_scripts/build.tcl -tclargs zybo     # or zed; ~15 min, makes the bitstream
xsct 06_scripts/vitis.tcl zybo                                    # builds the C program
xsct 06_scripts/run.tcl zybo                                      # programs the board and starts it
```

Everything is created from the sources by these scripts into `build/<board>/`, which is not in git.
Nothing has to be clicked in the Vivado GUI.

### Watch it

Open a serial terminal at **115200 baud**, or run the live viewer:

```
python 06_scripts/dme_viz.py          # finds the COM port by itself
```

Once a second it prints a line like:

```
AC  TRACK  100.001 km  speed ---   spread 99999..100002 m  | replies 30/30  pairs/window 1.0
```

Reading it: `AC` = aircraft, `TRACK` = locked on (`SEARCH` while still looking), then the measured
distance and speed (`---` = not moving). `spread` = lowest and highest distance measured in the
last second. `replies 30/30` = our replies found / interrogations sent in the last second.
`pairs/window` = pulse pairs heard per listening window (above 1 means squitters are on).

### Move the ground station

Open `build/<board>/vivado/dme_<board>.xpr` in Vivado → *Open Hardware Manager → Auto Connect* →
`hw_vio_1`. Set `set_distance_m`, `set_speed_mps`, `set_away`, `set_fly`, `set_efficiency`,
`set_squitter_on`, `set_squitter_pps`. `gs_distance_now` shows where the ground station really is.

UART commands: `c` zero calibration (set the GS to 0 m first), `r` restart search,
`w 700` pulse width, `i 4` ILA sample step, `s` pause the report, `h` help.

### Simulate without a board

See [02_sim/README.md](02_sim/README.md). The system testbench runs the aircraft against the
ground station's Verilog and prints PASS/FAIL for each requirement.

## Folders

| Folder | What's in it |
|---|---|
| [01_rtl/](01_rtl/) | The aircraft hardware (Verilog): transmitter, receiver, AXI registers |
| [02_sim/](02_sim/) | Self-checking testbenches |
| [03_constraints/](03_constraints/) | Timing constraints |
| [04_ground_station_ip/](04_ground_station_ip/) | The ground-station IP provided by the course instructor (used by the build, unchanged) |
| [05_sw/](05_sw/) | The bare-metal C program for the ARM core |
| [06_scripts/](06_scripts/) | Build / program / run scripts, live viewer, table generator |
| [07_docs/](07_docs/) | Design notes, screenshots, project slides |
| [08_legacy/](08_legacy/) | Milestones 1–3 (older pulse spec, own ground station), kept for reference |
| `build/` | Generated by the scripts (not in git) |

Each folder has its own README.

## Project history

| Stage | What was built |
|---|---|
| Milestone 1 | Pulse-pair transmitter IP (`dme_pulse_gen`) |
| Milestone 2 | Receiver IP: demodulator + pulse-pair detector + interrupt ([07_docs/receiver.md](07_docs/receiver.md)) |
| Milestone 3 | Our own ground station IP: distance model, range rate, reply efficiency ([07_docs/ground_station.md](07_docs/ground_station.md)) |
| Final | New pulse spec (7 µs / 12 µs / 10 MHz), one `dme_aircraft` block, timestamped listening window, squitter rejection, tested against the instructor's ground station set from a VIO |

## Credits

- The ground-station IP in `04_ground_station_ip/` was written by the course instructor and is
  included unchanged so the project builds as cloned. Everything else is our own work.
