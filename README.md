# Aircraft DME – Hardware/Software Co-Design

Course project for **EEE G626: Hardware Software Codesign**.
Project log: [Click Here](https://1drv.ms/w/c/06f09f519dbeff77/IQCykgljnG60RaGp86mgqrDcAasBfqD8U_PZJCh41xIaxtE?e=S0UaEu)

## About

A **DME (Distance Measuring Equipment)** tells an aircraft how far it is from a ground station. The aircraft sends pairs of radio pulses; the station replies; the round-trip time gives the distance.

This project builds the aircraft's transmitter on a **ZedBoard**:

- The **FPGA** creates the pulse pairs and puts them on a 1 MHz carrier.
- The **processor** runs a C program where you type the pulse rate, and it checks the board is sending that many pairs per second.

## The pulse pair

```
  pulse 1                        pulse 2
 ┌──────┐                       ┌──────┐
─┘      └───────────────────────┘      └───── ... next pair
 |50 µs |<──── 350 µs gap ────> |50 µs |
```

- Each pulse: **50 µs**
- Gap between the pulses: **350 µs**
- One full pair: **450 µs**
- Rate: **1 to 2222 pairs per second** (default 27)

## Recent changes

- The 350 µs is now the **gap between the pulses** (it used to be start-to-start).
- The maximum rate went from 2500 to **2222** pairs per second, since a pair now takes 450 µs.
- The on-chip debugger (ILA) now shows **two full pulse pairs at any rate**, on a real time scale.
- Removed two debug signals that are no longer needed.
- The simulation now checks the pulse and gap lengths automatically.
- Also tested on a Zybo Z7-20 board (branch `zybo-z7-test`).

## Folders

| Folder | Contents |
|---|---|
| `rtl/` | FPGA code: pulse generator and modulator |
| `sim/` | Simulations |
| `scripts/` | Python scripts that make the pulse-shape table |
| `ip_repo/` | The pulse generator packaged for Vivado |
| `sw/` | Copy of the C program |
| `vivado/` | Vivado project |
| `vitis/` | Vitis project (the C program for the board) |

## How to run

You need **Vivado and Vitis 2022.2** and a **ZedBoard** with two USB cables (PROG and UART).

1. **Clone** to `D:\Source_Codes\01_Ongoing\01_Aircraft_DME`. The Vitis project expects this folder.
   ```
   git clone https://github.com/akshit-a9/Aircraft-DME.git D:\Source_Codes\01_Ongoing\01_Aircraft_DME
   ```
2. **Build the FPGA design:** open `vivado/dme_m1/dme_m1.xpr` in Vivado and click *Generate Bitstream*. Then use *File → Export → Export Hardware* (tick *Include bitstream*) and save it in the `sw` folder.
3. **Build the program:** open Vitis with the `vitis` folder as the workspace, and import the three projects (*File → Import → Eclipse workspace*). Right-click `dme_m1_bd_wrapper` → *Update Hardware Specification* → pick the file you exported. Then build `dme_m1_bd_wrapper` and `dme_m1_app_system`.
4. **Run:** set the board's boot jumpers to JTAG and switch it on. Open a serial terminal at **115200 baud**. In Vitis, *Run As* on `dme_m1_app`, with *Program FPGA* ticked.
5. The terminal shows the current rate. Type a new rate (1–2222); the program replies with the number of pairs it counted.

## Viewing the pulses (ILA)

1. With the program running, open Vivado's *Hardware Manager* and connect to the board. Don't click *Program Device*; that stops the pulses.
2. Load the probes file `vivado/dme_m1/dme_m1.runs/impl_1/dme_m1_bd_wrapper.ltx`.
3. Set the capture mode to **BASIC**, trigger on **`pair_start == 1`**, and capture when **`sample_en == 1`**.
4. Run the trigger. Two pulse pairs appear. To convert a sample number to time, multiply by **N × 10 ns**; the program prints N whenever you change the rate.
