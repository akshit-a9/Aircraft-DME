"""Write 01_rtl/half_sine_1024.mem: one half-sine pulse, 1024 samples, unsigned 12-bit.

Sample i is round(4095 * sin(pi * i / 1024)). The transmitter steps through the table at
1024 / WIDTH entries per clock, so the same table serves any pulse width (700 cycles = 7 us).
"""
import math
import pathlib

N = 1024
PEAK = 4095

out = pathlib.Path(__file__).resolve().parent.parent / "01_rtl" / "half_sine_1024.mem"
with open(out, "w", newline="\n") as f:
    for i in range(N):
        f.write(f"{round(PEAK * math.sin(math.pi * i / N)):03x}\n")
print(f"wrote {out} ({N} samples, peak {PEAK})")
