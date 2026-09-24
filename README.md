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
