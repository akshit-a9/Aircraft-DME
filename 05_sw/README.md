# 05_sw: the C program (ARM core, bare metal)

`06_scripts/vitis.tcl` builds a Vitis app from these files. It links them rather than copying
them, so edits made here are picked up by the next build.

| File | What it does |
|---|---|
| `main.c` | Sets up the hardware. Then, for every listening window, it reads the timestamps and runs one of two modes. **SEARCH** builds a histogram over 15 windows: squitters land at random delays because of the jitter, while our reply always lands at the same one. **TRACK** takes the reply closest to the last one, within ±1.2 km. It prints distance and speed once a second and handles the UART commands |
| `dme.h` | Register map of `dme_aircraft`. The base address `0x43C00000` is fixed in `build.tcl` |
| `intc.c`, `intc.h` | Connects the PL interrupt (IRQ_F2P, ID 61) to the GIC |

The UART runs at 115200 baud. Commands:

| Command | What it does |
|---|---|
| `c` | Zero calibration. Set the GS to 0 m on the VIO first |
| `r` | Restart the search |
| `w <cycles>` | Pulse width |
| `i <n>` | ILA sample step |
| `s` | Pause the report |
| `h` | Help |

How distance and speed are calculated: [07_docs/final_design.md](../07_docs/final_design.md).
