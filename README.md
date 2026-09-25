# Aircraft DME – Hardware/Software Co-Design

Course project for **EEE G626: Hardware Software Codesign**.

Project log: [Click Here](https://1drv.ms/w/c/06f09f519dbeff77/IQCykgljnG60RaGp86mgqrDcAasBfqD8U_PZJCh41xIaxtE?e=S0UaEu)

## What this project does

A **DME (Distance Measuring Equipment)** helps an aircraft work out how far it is from a ground station. The aircraft sends out pairs of short radio pulses; the station replies after a fixed delay; the time for the round trip gives the distance.

This repo builds the **transmit side** of that system on a **ZedBoard** (a Zynq-7000 board that has an FPGA and an ARM processor on one chip):

- The **FPGA** makes the pulse pairs. It shapes each pulse, puts it on a 1 MHz carrier wave, and outputs the result.
- The **ARM processor** runs a small C program. You type a pulse-pair rate over the serial port, and it sets the FPGA to that rate and counts the pairs to check it.

## The pulse pair

```
   pulse 1                                         pulse 2
  ┌───────┐                                       ┌───────┐
  │       │                                       │       │
──┘       └───────────────────────────────────────┘       └────────── ... next pair
  |<50 µs>|<──────────────── 350 µs gap ─────────>|<50 µs>|
  |<──────────────────── 450 µs for one pair ────────────>|
```

| | Value |
|---|---|
| Pulse width | 50 µs, with a smooth rounded shape |
| Gap | **350 µs, from the end of pulse 1 to the start of pulse 2** |
| One full pair | 450 µs |
| Carrier | 1 MHz |
| Pair rate | 1 to 2222 pairs per second, set from software (default 27) |

The top rate is 2222 because a pair takes 450 µs, and 1 s ÷ 450 µs ≈ 2222. The software refuses anything higher.

## Recent changes

- **The 350 µs is now the gap between the pulses.** It used to be measured from the start of pulse 1 to the start of pulse 2. Pulse 2 now starts 400 µs after pulse 1 starts, and one pair takes 450 µs instead of 400 µs.
- **The maximum rate is now 2222 pairs per second** (it was 2500), to match the longer pair.
- **The ILA can now show two full pulse pairs at any rate.** The ILA is Vivado's built-in logic analyser for looking at signals inside the FPGA. Before, it could only hold about 0.33 ms, less than one pair. Now it saves one sample every N clock cycles, and the software picks N so that two whole pairs always fit. The time between any two samples is always the same, so the ILA screen shows real time: **time = sample number × N × 10 ns**. The program prints N every time you change the rate.
- **Removed two debug signals** (`tstamp` and `pulse_active`) that the new capture method no longer needs.
- **The testbench now checks the timing itself.** `tb_pulse_pair_core` checks that each pulse is exactly 5,000 clock cycles (50 µs) and each gap exactly 35,000 cycles (350 µs), and prints `ERROR:` if not.
- **Tested on a second board.** The design was also run on a Digilent Zybo Z7-20 (branch `zybo-z7-test`). `main` stays set up for the ZedBoard.

## How the software talks to the FPGA

The C program controls the pulse generator through four registers at address `0x43C0_0000`:

| Offset | What it does |
|---|---|
| `0x00` | Bit 0 turns the generator on (1) or off (0) |
| `0x04` | Time between pairs, in clock cycles (100,000,000 ÷ rate) |
| `0x08` | Number of pairs sent so far (read only) |
| `0x0C` | ILA sampling: save one sample every N clock cycles |

The FPGA clock is 100 MHz, so one clock cycle is 10 ns.

## Folder structure

```
Aircraft-DME/
├── Project_Details.pptx   # Project description and parameters
├── rtl/                   # Verilog source
│   ├── pulse_pair_core.v  #   Makes the pulse pairs
│   ├── modulator.v        #   Puts the pulses on the 1 MHz carrier
│   └── raised_cosine_5000.mem  # Pulse shape table (5,000 points)
├── sim/                   # Simulation testbenches
│   ├── tb_pulse_pair_core.v    # Checks pulse width and gap
│   └── tb_tx_chain.v      #   Whole chain: pulses + carrier + modulator
├── scripts/               # Python scripts that make the pulse and sine tables
├── ip_repo/
│   └── dme_pulse_gen_1_0/ # The pulse generator packaged as a Vivado IP block
├── sw/                    # Copy of the C driver and program
├── vivado/
│   └── dme_m1/            # Vivado project and block design
└── vitis/
    ├── dme_m1_bd_wrapper/ # Vitis hardware platform
    ├── dme_m1_app/        # The C program that runs on the ARM processor
    └── dme_m1_app_system/ # Vitis system project
```

## Setting up on another computer

Git only stores the source files. The FPGA bitstream and the other build outputs are not in git, so each computer builds them once.

### What you need

- **Vivado and Vitis 2022.2**, exactly this version. The Vitis installer includes Vivado. Tick *Install Cable Drivers* during installation so the computer can talk to the board.
- **ZedBoard board files.** If Vivado says the board is missing, install it from *Tools → Vivado Store → Boards → Avnet ZedBoard*.
- **A ZedBoard and two micro-USB cables:** one in the **PROG** port (J17) for programming, one in the **UART** port (J14) for the serial terminal.

### 1. Get the code

```
git clone https://github.com/akshit-a9/Aircraft-DME.git D:\Source_Codes\01_Ongoing\Aircraft-DME
```

Using this exact folder is easiest, because the Vitis project files contain this path. If you use a different folder, do step 4.1.

### 2. Build the FPGA design (Vivado)

1. Open `vivado/dme_m1/dme_m1.xpr` in Vivado 2022.2.
2. If a yellow bar says some IP should be upgraded, click *Report IP Status* → *Upgrade Selected*.
3. Click *Generate Bitstream* in the left panel and wait for it to finish.
4. *File → Export → Export Hardware* → tick *Include bitstream* → name it `dme_m1_bd_wrapper` and save it in the `sw` folder.

### 3. Run the simulation (optional)

In *Sources → Simulation Sources*, right-click `tb_pulse_pair_core` → *Set as Top*. Then *Run Simulation → Run Behavioral Simulation*, and press *Run All* (F3). There should be no `ERROR:` lines in the console.

### 4. Build the program (Vitis)

**4.1 Only if you cloned to a different folder.** Run this in PowerShell from the repo folder, so the Vitis files point to your folder. Don't commit the three files it changes.

```powershell
$old = 'D:/Source_Codes/01_Ongoing/Aircraft-DME'
$new = (Get-Location).Path -replace '\\', '/'
'vitis/dme_m1_bd_wrapper/platform.spr', 'vitis/dme_m1_app/dme_m1_app.prj', 'vitis/dme_m1_app_system/dme_m1_app_system.sprj' | ForEach-Object {
    $p = Join-Path (Get-Location) $_
    [IO.File]::WriteAllText($p, [IO.File]::ReadAllText($p).Replace($old, $new))
}
```

**4.2 Import and build:**

1. Open Vitis 2022.2 and pick the `vitis` folder in the repo as the workspace.
2. *File → Import → Eclipse workspace or zip file* → choose the `vitis` folder → tick all three projects → *Finish*.
3. Right-click `dme_m1_bd_wrapper` → *Update Hardware Specification* → pick `sw/dme_m1_bd_wrapper.xsa`. Then right-click it again → *Build Project*.
4. Right-click `dme_m1_app_system` → *Build Project*.

### 5. Run it on the ZedBoard

1. Set the five boot jumpers (JP7–JP11) to **JTAG**. Plug in both cables and switch the board on.
2. Open a serial terminal on the board's COM port at **115200 baud**. You can use *Window → Show View → Vitis Serial Terminal*, or PuTTY.
3. Right-click `dme_m1_app` → *Run As → Run Configurations*. On the *Target Setup* tab, tick *Reset entire system* and *Program FPGA*, then click *Run*.
4. The terminal shows `DME pulse-pair generator running at 27 pps`. Type a rate between 1 and 2222. The program replies with the number of pairs it counted in one second, and the ILA sampling step N.

### 6. Look at the pulses in the ILA (optional)

1. Leave the program running. In Vivado, open *Hardware Manager → Open Target → Auto Connect*. **Don't** click *Program Device*: it resets the FPGA and stops the pulses.
2. Select the chip, set *Probes file* to `vivado/dme_m1/dme_m1.runs/impl_1/dme_m1_bd_wrapper.ltx`, then right-click the chip → *Refresh Device*.
3. Set up the capture in this order:
   - *Settings*: Capture mode `BASIC`, window depth `65536`, trigger position `0`.
   - *Trigger Setup*: `pair_start == 1`. The capture starts at the beginning of a pair.
   - *Capture Setup*: `sample_en == 1`. This saves one sample every N cycles.
4. Click *Run Trigger*. You'll see two full pulse pairs. To turn a sample number into time, multiply it by N × 10 ns. For example, at 27 pairs per second N = 64, and the next pair starts at about sample 57,871 (37 ms).

**Checking the exact timing:** set Capture mode to `ALWAYS` instead. The ILA then saves every clock cycle (10 ns per sample), and one full pair fits on the screen. With the trigger on `pair_start`, pulse 1 starts at sample 0, pulse 2 starts at sample 40,000, and each pulse lasts 5,000 samples. The pulse shape starts and ends at zero, so the first visible point of each pulse is 18 samples in.
