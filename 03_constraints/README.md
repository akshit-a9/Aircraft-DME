# 03_constraints

| File | What it does |
|---|---|
| `gs_timing.xdc` | Two multicycle (2-cycle) timing exceptions inside the professor's ground station. One covers its distance-to-delay multiply, whose result is only loaded 3 clocks after the distance changes. The other covers its VIO settings, which only change when someone types a value |

The file is applied after synthesis only (`used_in_synthesis false`), once the GS cells exist.

There are no pin constraints. Every signal stays inside the FPGA, and the board preset sets up
the Zynq PS (DDR, UART, clocks).

Why the exceptions are safe: see *Timing* in [07_docs/final_design.md](../07_docs/final_design.md).
