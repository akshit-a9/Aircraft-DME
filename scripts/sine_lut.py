#!/usr/bin/env python3
"""
sine_lut.py

One-period sine LUT for the carrier NCO (phase-accumulator + sine ROM).

    sine[k] = sin(2*pi*k / M)      for k = 0 .. M-1

M is the NCO table depth (2^(phase-accumulator MSBs used as ROM address)).
Values are signed, scaled to WIDTH bits (two's complement), written as one
hex word per line in Xilinx $readmemh format (.mem).

Usage:
    python sine_lut.py
    python sine_lut.py --m 1024 --width 12 --out ../ip_repo/pulse_gen_v1_0/hdl/roms/sine_nco_1024.mem
"""

import argparse
import math


def generate_sine(m: int) -> list[float]:
    """sin(2*pi*k/m) for k = 0..m-1, each in [-1, 1]."""
    return [math.sin(2 * math.pi * k / m) for k in range(m)]


def scale_signed(values: list[float], width: int) -> list[int]:
    """Scale [-1,1] float values to signed WIDTH-bit two's-complement ints."""
    max_code = (1 << (width - 1)) - 1
    min_code = -(1 << (width - 1))
    codes = []
    for v in values:
        code = round(v * max_code)
        code = max(min_code, min(max_code, code))  # clamp for FP rounding safety
        codes.append(code)
    return codes


def write_mem(codes: list[int], width: int, out_path: str, m: int) -> None:
    hex_digits = math.ceil(width / 4)
    mask = (1 << width) - 1
    with open(out_path, "w") as f:
        f.write(f"// sine_lut.py: sin(2*pi*k/{m}) one-period NCO table, "
                f"{m} samples, {width}-bit signed (two's complement)\n")
        for code in codes:
            twos = code & mask
            f.write(f"{twos:0{hex_digits}x}\n")


def main():
    ap = argparse.ArgumentParser(description="Generate one-period sine LUT for NCO (.mem)")
    ap.add_argument("--m", type=int, default=1024,
                     help="NCO table depth / samples per period (default: 1024)")
    ap.add_argument("--width", type=int, default=12,
                     help="ROM data width in bits, signed (default: 12)")
    ap.add_argument("--out", type=str, default="sine_nco_1024.mem",
                     help="output .mem file path")
    args = ap.parse_args()

    sine = generate_sine(args.m)
    codes = scale_signed(sine, args.width)
    write_mem(codes, args.width, args.out, args.m)

    print(f"Wrote {args.m} samples, {args.width}-bit signed -> {args.out}")
    print(f"  min={min(codes)} max={max(codes)} (full scale=+/-{(1 << (args.width - 1)) - 1})")


if __name__ == "__main__":
    main()