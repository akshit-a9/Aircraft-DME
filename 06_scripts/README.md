# 06_scripts

Run every script from the repository root. Outputs go to `build/<board>/`, which is git-ignored.
`<board>` is `zybo` (Zybo Z7-20) or `zed` (ZedBoard).

| Script | Command | What it does |
|---|---|---|
| `build.tcl` | `vivado -mode batch -source 06_scripts/build.tcl -tclargs zybo` | Creates the Vivado project and block design from scratch: PS, `dme_aircraft`, ground station + VIO, ILA. Builds the bitstream and exports `dme_<board>.xsa`. Takes about 15 min. An optional 2nd argument `0` selects the modulated GS input |
| `vitis.tcl` | `xsct 06_scripts/vitis.tcl zybo` | Makes a Vitis workspace with a platform from the `.xsa` and builds the app from `05_sw/` |
| `run.tcl` | `xsct 06_scripts/run.tcl zybo` | Programs the FPGA over JTAG, initialises the PS, then downloads and starts the program |
| `dme_viz.py` | `python 06_scripts/dme_viz.py [COMx] [--log run.csv] [--replay saved.txt]` | Live plots of the once-a-second report (distance, error, speed, replies), plus a command box. Needs `pyserial` and `matplotlib` |
| `half_sine_lut.py` | `python 06_scripts/half_sine_lut.py` | Regenerates `01_rtl/half_sine_1024.mem` |

`build.tcl` looks for board files in Vivado's install and in the Vivado Store folder in AppData.
If it says no board files were found, install the board in Vivado: *Tools → Vivado Store → Boards*.
