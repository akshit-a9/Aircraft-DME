#!/usr/bin/env python3
"""
raised_cosine_lut.py

Raised-cosine (cos^2) pulse-envelope LUT for the DME pulse-pair generator ROM.

   envelope[k] = sin(pi*k/N)^2   (0 at the edges, 1.0 in the middle)

Default N = 5000  ->  50 us pulse @ 100 MHz  (50 us / 10 ns = 5000 samples).
Values are unsigned (envelope is always >= 0), scaled to WIDTH bits, written
as one hex word per line in Xilinx $readmemh format (.mem).

Usage:
    python raised_cosine_lut.py
    python raised_cosine_lut.py --n 50 --width 12 --out ../ip_repo/pulse_gen_v1_0/hdl/roms/raised_cosine_50.mem
"""

import argparse
import math


# def generate_envelope(n: int) -> list[float]:
#     """cos^2(pi*k/n) for k = 0..n-1, each in [0, 1]."""
#     return [math.cos(math.pi * k / n) ** 2 for k in range(n)]

def generate_envelope(n: int) -> list[float]:
    """sin^2(pi*k/n) for k = 0..n-1 — 0 at edges, peak (1.0) at center."""
    return [math.sin(math.pi * k / n) ** 2 for k in range(n)]


def scale_unsigned(values: list[float], width: int) -> list[int]:
    """Scale [0,1] float values to unsigned WIDTH-bit integers."""
    max_code = (1 << width) - 1
    codes = []
    for v in values:
        code = round(v * max_code)
        code = max(0, min(max_code, code))  # clamp for FP rounding safety
        codes.append(code)
    return codes


def write_mem(codes: list[int], width: int, out_path: str, n: int) -> None:
    hex_digits = math.ceil(width / 4)
    with open(out_path, "w") as f:
        f.write(f"// raised_cosine_lut.py: cos^2(pi*k/{n}) envelope, "
                f"{n} samples, {width}-bit unsigned\n")
        for code in codes:
            f.write(f"{code:0{hex_digits}x}\n")


def main():
    ap = argparse.ArgumentParser(description="Generate raised-cosine (cos^2) envelope LUT (.mem)")
    ap.add_argument("--n", type=int, default=5000,
                help="samples = pulse width in clock cycles (default: 5000, 50us @ 100MHz)")
    ap.add_argument("--width", type=int, default=12,
                     help="ROM data width in bits, unsigned (default: 12)")
    ap.add_argument("--out", type=str, default="raised_cosine_5000.mem", 
                    help="output .mem file path")
    args = ap.parse_args()

    envelope = generate_envelope(args.n)
    codes = scale_unsigned(envelope, args.width)
    write_mem(codes, args.width, args.out, args.n)

    print(f"Wrote {args.n} samples, {args.width}-bit unsigned -> {args.out}")
    print(f"  min={min(codes)} max={max(codes)} (full scale={(1 << args.width) - 1})")


if __name__ == "__main__":
    main()