# Screenshots

Taken in Nov 2026: the live viewer (`06_scripts/dme_viz.py`) on the Zybo, and the ILA on
the ZedBoard. ILA captures trigger on `dbg_tx_p1` (our P1) at sample 5000. `i n` means one
sample every n cycles.

## Final results, one per requirement

| File | What it shows |
|---|---|
| `01_Static_Distances.png` | Req 1: static distances 0 → 10 → 100 → 250 → 389 km → 0; error within ±3 m |
| `02_Distance_and_Speed_while_Flying.png` | Req 2: flying towards and away; distance follows each 1 km step, speed is measured |
| `03_Efficiency_at_60.png` | Req 3: the ground station answers only 60 % of interrogations; still locked |
| `04_Squitter_and_flying_at_60.png` | Req 6: 2500 pps squitter + flying at 200 m/s + 60 % efficiency |
| `05_ILA_at_5KM.png` | ILA, whole round trip at 5 km: reply 83.6 µs after our pair, envelope, `dbg_pulse`, `pair_valid` |
| `06_ILA_squitter.png` | ILA (`i 40`), the whole 3.8 ms window: squitters every 400 µs and our reply at 84 µs |

## More detail

| File | What it shows |
|---|---|
| `viewer_req1-3_flying_60pct.png` | Req 1–3: static, flying both ways, `d` while flying, `e 60`; error within ±3 m |
| `viewer_req4-6_squitter.png` | Req 6 (squitter + flying + 60 %), Req 5 (100 %), Req 4 (fly off) |
| `viewer_req4_static_squitter_relock.png` | Req 4 at 150 km with squitter; re-locks after `r` |
| `ila_interrogation_150km_i1.png` | Our pair at full rate: 7 µs pulses 12 µs apart, half-sine × 10 MHz; `dbg_time_us` |
| `ila_reply_undersampled_i4.png` | A reply at 1 sample per 4 cycles: carrier undersampled (2.5 samples per cycle) |
| `ila_w600_rejected_window_i40.png` | `w 600`: width error, no reply, only squitters |
| `ila_w600_rejected_i1.png` | `w 600` at full rate: 6 µs pulses; the GS checks them 16.8 µs later (uplink delay at 5 km) |
| `ila_w700_accepted_i1.png` | `w 700`: no error, reply and valid pair |

The viewer screenshots `01_`–`04_` and `viewer_*` come from firmware that still printed a GS line.
The final firmware prints only the aircraft line, so compare against the VIO's `gs_distance_now`.
