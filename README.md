# Aircraft DME – Hardware/Software Co-Design

This is the repo for the course project for the course - EEE G626 : Hardware Software Codesign.

Link for the Project Log : [Click Here](https://1drv.ms/w/c/06f09f519dbeff77/IQCykgljnG60RaGp86mgqrDcAasBfqD8U_PZJCh41xIaxtE?e=S0UaEu)

## About the Project

A **DME (Distance Measuring Equipment)** is an aircraft navigation aid. The airborne unit sends pairs of shaped RF pulses to a ground station, which replies after a fixed delay. The round-trip time gives the slant distance to the station.

This project implements a DME interrogator transmit chain on a **Zynq-7000 (ZedBoard, xc7z020clg484-1)** using Vivado/Vitis 2022.2. The work is split between:

- **PL (FPGA fabric):** pulse-pair envelope generation, 1 MHz carrier (DDS) and modulation.
- **PS (ARM Cortex-A9):** configures the pulse-pair rate over AXI-Lite and checks it by counting generated pairs.

## Work Done So Far

- [x] Python script to generate the raised-cosine (sin²) pulse-shape LUT (`.mem` file).
- [x] `pulse_pair_core` – generates the pulse-pair envelope from the ROM (50 µs pulse width, 350 µs gap from the end of pulse 1 to the start of pulse 2, at 100 MHz.), with a software-set pair period.
- [x] 1 MHz DDS carrier (Xilinx DDS Compiler IP).
- [x] `modulator` – multiplies the envelope with the carrier.
- [x] Testbenches for the pulse-pair core and the complete transmit chain.
- [x] Pulse generator packaged as an AXI-Lite custom IP (`dme_pulse_gen`) with a C driver.
- [x] Block design (Zynq PS + pulse gen + DDS + modulator + ILA), HDL wrapper, bitstream generated and hardware exported.
- [x] Vitis platform and bare-metal application: sets the rate (default 27 pps, range 1–2222) over UART and reports the measured pairs per second.

## Folder Structure

```
Aircraft-DME/
├── Project_Details.pptx   # Project description / parameters
├── rtl/                   # Standalone Verilog sources
│   ├── pulse_pair_core.v  #   Pulse-pair envelope generator
│   ├── modulator.v        #   Envelope x carrier multiplier
│   └── raised_cosine_5000.mem
├── sim/                   # Testbenches
│   ├── tb_pulse_pair_core.v
│   └── tb_tx_chain.v      #   Full transmit chain (envelope + DDS + modulator)
├── scripts/               # Python LUT generators (raised cosine, sine)
├── ip_repo/
│   └── dme_pulse_gen_1_0/ # Packaged AXI-Lite pulse generator IP (HDL + drivers)
├── sw/                    # Reference copy of the driver and main application
├── vivado/
│   └── dme_m1/            # Vivado project and block design (dme_m1_bd)
└── vitis/
    ├── dme_m1_bd_wrapper/ # Vitis hardware platform (from exported XSA)
    ├── dme_m1_app/        # Bare-metal application
    └── dme_m1_app_system/ # Vitis system project
```

## Setting Up on Another Machine

The repo tracks sources only. The bitstream, the exported hardware (`.xsa`), the ILA probes file (`.ltx`) and the Vitis build output are not in git, so each machine builds them once using the steps below.

### Requirements

- **Vivado and Vitis 2022.2** (the Vitis installer includes Vivado). Use exactly 2022.2; other versions ask to upgrade every IP in the block design.
- **Cable drivers**, so the PC can see the board over JTAG. Tick *Install Cable Drivers* in the installer, or run `C:\Xilinx\Vivado\2022.2\data\xicom\cable_drivers\nt64\install_drivers_wrapper.bat` as administrator afterwards.
- **ZedBoard board files** (`avnet.com:zedboard:part0:1.4`). If Vivado says the board part is missing when you open the project, install it from *Tools → Vivado Store → Boards → Avnet ZedBoard*.
- **ZedBoard**, with two micro-USB cables: one for JTAG (the **PROG** port, J17) and one for the UART (the **UART** port, J14).
- Python 3, only if you want to regenerate the `.mem` LUTs in `scripts/`.

### 1. Clone the repo

```
git clone https://github.com/akshit-a9/Aircraft-DME.git D:\Source_Codes\01_Ongoing\Aircraft-DME
```

Cloning to this exact path is the easiest option: the Vitis project files store absolute paths, and with the same path they work as they are. Avoid paths with spaces. If you clone somewhere else, follow step 4.1 before opening Vitis.

### 2. Build the hardware in Vivado

1. Open Vivado 2022.2 → *File → Project → Open…* → `vivado/dme_m1/dme_m1.xpr`. The custom IP repository is referenced by a relative path (`ip_repo/`), so `dme_pulse_gen` is found automatically.
2. If a banner reports IPs as locked or out of date, run *Tools → Report → Report IP Status* → *Upgrade Selected*. With 2022.2 this shouldn't happen.
3. In the Flow Navigator, click *PROGRAM AND DEBUG → Generate Bitstream* → *Yes* → *OK*. This runs synthesis and implementation first.
4. *File → Export → Export Hardware…* → *Include bitstream* → file name `dme_m1_bd_wrapper`, folder `<repo>/sw` → *Finish*. This creates `sw/dme_m1_bd_wrapper.xsa`, which the Vitis platform reads.

### 3. Run the simulations (optional)

1. In *Sources → Simulation Sources → sim_1*, right-click a testbench → *Set as Top*:
   - `tb_pulse_pair_core` checks the pulse width (5,000 cycles) and gap (35,000 cycles), and prints `ERROR:` lines if either is wrong.
   - `tb_tx_chain` runs the full envelope → DDS → modulator chain. Vivado generates the `dds_1mhz` IP the first time.
2. *SIMULATION → Run Simulation → Run Behavioral Simulation*, then *Run All* (F3).

### 4. Build the software in Vitis

**4.1 Only if you cloned to a different path.** Point the Vitis project files at your clone. In PowerShell, from the repo root:

```powershell
$old = 'D:/Source_Codes/01_Ongoing/Aircraft-DME'
$new = (Get-Location).Path -replace '\\', '/'
'vitis/dme_m1_bd_wrapper/platform.spr', 'vitis/dme_m1_app/dme_m1_app.prj', 'vitis/dme_m1_app_system/dme_m1_app_system.sprj' | ForEach-Object {
    $p = Join-Path (Get-Location) $_
    [IO.File]::WriteAllText($p, [IO.File]::ReadAllText($p).Replace($old, $new))
}
```

These three files then show as modified in git. Don't commit them.

**4.2 Import and build:**

1. Start Vitis 2022.2 and choose `<repo>/vitis` as the workspace.
2. *File → Import… → Eclipse workspace or zip file* → *Next* → *Select root directory*: `<repo>/vitis`. Tick `dme_m1_bd_wrapper`, `dme_m1_app` and `dme_m1_app_system`. Leave *Copy projects into workspace* unticked → *Finish*.
3. Right-click `dme_m1_bd_wrapper` → *Update Hardware Specification* → select `<repo>/sw/dme_m1_bd_wrapper.xsa` → *OK*. Then right-click it again → *Build Project*.
4. Right-click `dme_m1_app_system` → *Build Project*.

### 5. Run on the ZedBoard

1. Set the boot-mode jumpers (JP7–JP11) to **JTAG**, with all five on the GND side. Connect both USB cables and power the board on.
2. Open a serial terminal on the board's UART COM port at **115200 baud, 8N1**: *Window → Show View → Vitis Serial Terminal*, or PuTTY.
3. Right-click `dme_m1_app` → *Run As → Run Configurations…*. On *Target Setup*, tick *Reset entire system* and *Program FPGA* → *Run*.
4. The terminal prints `DME pulse-pair generator running at 27 pps`. Type a rate from 1 to 2222 pairs/s. The app replies with the number of pairs it measured in one second.

### 6. Look at the signals in the ILA (optional)

1. With the app running, open Vivado → *PROGRAM AND DEBUG → Open Hardware Manager → Open Target → Auto Connect*. Don't click *Program Device*: it resets the PL registers, and the generator stops until you set a rate again over UART.
2. Select `xc7z020_1`. In *Hardware Device Properties*, set *Probes file* to `vivado/dme_m1/dme_m1.runs/impl_1/dme_m1_bd_wrapper.ltx`, then right-click the device → *Refresh Device*.
3. *Settings*: set *Capture mode* to `BASIC` first, and *Trigger position* to `0`. *Trigger Setup*: `pair_start == 1`. *Capture Setup*: `pulse_active == 1`.
4. Click *Run Trigger*. Only samples inside pulses are stored, so read times from `tstamp`: one count = 10 ns.
