# Aircraft DME – Hardware/Software Co-Design

Course project for **EEE G626: Hardware Software Codesign**.
Project log: [Click Here](https://1drv.ms/w/c/06f09f519dbeff77/IQCykgljnG60RaGp86mgqrDcAasBfqD8U_PZJCh41xIaxtE?e=S0UaEu)

## About

A **DME (Distance Measuring Equipment)** tells an aircraft how far it is from a ground station. The aircraft sends pairs of radio pulses; the station replies 50 µs after it hears them; the round-trip time gives the distance.

This project is the aircraft end, tested against the professor's ground-station (GS) IP in the same FPGA, on a **Zybo Z7-20** or a **ZedBoard**:

- **Transmitter:** a pulse pair (two 7 µs half-sine pulses, 12 µs apart, on a 10 MHz carrier) at a random-jittered rate.
- **Receiver:** demodulates the GS's output, checks the pairs, and stores the time of every pair heard in a 3.8 ms window after each interrogation. One interrupt per window.
- **Processor:** finds our reply among the squitters (search, then track), and prints the measured distance and speed.
- **Ground station:** set from a VIO in Vivado, as in the professor's example (`docs/gs_example_1.png`). The aircraft has no connection to it except the radio link, so it cannot see what the GS is set to.

Details: [docs/final_design.md](docs/final_design.md).

## Requirements covered

| # | Requirement | How |
|---|---|---|
| 1 | Static distance | Subtract the fixed delay (built in, re-measured with `c` at 0 m), then distance = round trip with the GS's own scale |
| 2 | Flying towards / away | Track mode follows the GS's 1 km steps; speed from the step times |
| 3 | 60 % reply efficiency | Missing replies are skipped; 15 misses in a row restart the search |
| 4–6 | Squitter up to 2500 pps (+ flying, + 60 %) | Random jitter on the interrogation rate; search by histogram, track by gate |

## Recent changes

- **GS on a VIO** (Nov 2026): the professor asked that the aircraft must not be able to see the ground station's settings. The GS controls moved out of our RTL into a VIO in an ATC hierarchy; the aircraft only sends and listens.
- **Final design** (Nov 2026): new pulse spec (7 µs / 12 µs / 10 MHz), the professor's ground-station IP, a listening window with timestamps, squitter rejection. One RTL block (`rtl/dme_aircraft.v`) replaces the three earlier IPs; Tcl scripts build everything. Simulated with the GS's own RTL (all checks pass).
- **Ground station** (Milestone 3, now retired): our own `dme_ground_station` IP, tested on the ZedBoard to ±0.01 NM. See [docs/ground_station.md](docs/ground_station.md).
- **Receiver** (Milestone 2): the `dme_pulse_pair_detector` IP. See [docs/receiver.md](docs/receiver.md).

## Folders

| Folder | Contents |
|---|---|
| `rtl/` | FPGA code. Final design: `dme_aircraft.v`, `dme_tx.v`, `dme_rx.v`, `half_sine_1024.mem` |
| `sim/` | Simulations. Final design: `tb_dme_system.v` with `gs_ip_models.v` |
| `scripts/` | `build.tcl` (Vivado), `vitis.tcl` (C program), `run.tcl` (program the board), table generators |
| `sw/` | The C program |
| `docs/` | Design documentation, screenshots, and the professor's GS IP (`docs/groundStationexample/`), which the build uses |
| `build/` | Everything the scripts generate (not in git) |
| `ip_repo/`, `vivado/`, `vitis/` | The Milestone 1–3 design (old pulse spec), kept for reference |

## How to run

You need **Vivado and Vitis 2022.2**, the board files for your board, and the GS IP in `docs/groundStationexample/`.

```
cd D:\Source_Codes\01_Ongoing\01_Aircraft_DME
vivado -mode batch -source scripts/build.tcl -tclargs zybo      # or zed; about 15 min
xsct scripts/vitis.tcl zybo
xsct scripts/run.tcl zybo                                       # board in JTAG mode, terminal at 115200
```

The terminal (or `python scripts/dme_viz.py`) prints the measurement once a second:

```
AC  TRACK  100.001 km  speed ---   spread 99999..100002 m  | replies 30/30  pairs/window 1.0
```

Set the ground station in Vivado: Hardware Manager → `hw_vio_1` → `set_distance_m`, `set_speed_mps`, `set_away`, `set_fly`, `set_efficiency`, `set_squitter_on`, `set_squitter_pps`. `gs_distance_now` shows where the GS really is.

UART commands: `c` (zero: GS at 0 m on the VIO, then `c`), `r` (restart search), `w 700` (pulse width), `i 4` (ILA sample step), `s` (pause report), `h` (help).

The step-by-step board test is in the test guide.
