# 02_sim: testbenches

Self-checking testbenches for the final design. Each one prints `PASS` / `FAIL` lines and a summary.

| File | What it checks |
|---|---|
| `tb_dme_system.v` | The whole loop: `dme_aircraft` plus the professor's `groundStation` RTL, driven over AXI-Lite like the C program. Checks the ID register, zero delay, static distance at 1.234 / 10 / 50 km (±6 m), 2500 pps squitter, 60 % efficiency, and no GS width/spacing errors |
| `tb_rx_phase.v` | Checks that the receiver's pulse-start time does not move with the carrier phase. The GS's carrier is 0.009 Hz off 10 MHz, so its phase drifts slowly |
| `gs_ip_models.v` | Plain-Verilog stand-ins for the Xilinx FIFO, divider and DDS IPs inside the ground station, so nothing has to be generated before simulating |

Last run (Nov 2026): both pass. `tb_dme_system` reports `ALL PASS`, D0 = 5153 cycles.

## Run with Vivado's xsim

Run these from an empty working folder, with Vivado's `bin` folder on the PATH. `<repo>` stands
for this repository:

```
:: tb_dme_system  (the pulse table must be in the working folder)
copy <repo>\01_rtl\half_sine_1024.mem .
xvlog <repo>/01_rtl/dme_aircraft.v <repo>/01_rtl/dme_tx.v <repo>/01_rtl/dme_rx.v
      <repo>/02_sim/gs_ip_models.v <repo>/02_sim/tb_dme_system.v
      <repo>/04_ground_station_ip/project_1.srcs/sources_1/new/*.v   (all except squitter.v, mem_init.v)
xelab tb_dme_system -s sys
xsim sys -R

:: tb_rx_phase
xvlog <repo>/01_rtl/dme_rx.v <repo>/02_sim/tb_rx_phase.v
xelab tb_rx_phase -s rx
xsim rx -R
```

(The `xvlog` file list is one command, split over lines here for readability.)

By default `tb_dme_system` feeds the GS square pulses (`MOD = 1`). For the modulated input, set
`MOD = 0` at the top of the file.

Older testbenches for Milestones 1–3 are in `08_legacy/sim/`.
