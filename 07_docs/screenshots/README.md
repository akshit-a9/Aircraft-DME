# Screenshots

Taken on 20–21 Nov 2026: the viewer (`06_scripts/dme_viz.py`) on the Zybo, the ILA on the ZedBoard.
ILA captures trigger on `dbg_tx_p1` (our P1) at sample 5000; `i n` = one sample every n cycles.

| File | What it shows |
|---|---|
| `viewer_req1-3_flying_60pct.png` | Req 1–3: static, flying both ways, `d` while flying, `e 60`; error within ±3 m |
| `viewer_req4-6_squitter.png` | Req 6 (squitter + flying + 60%), Req 5 (100%), Req 4 (fly off) |
| `viewer_req4_static_squitter_relock.png` | Req 4 at 150 km with squitter; re-locks after `r` |
| `ila_interrogation_150km_i1.png` | Our pair at full rate: 7 µs pulses 12 µs apart, half-sine × 10 MHz; `dbg_time_us` |
| `ila_round_trip_5km_i1.png` | Whole round trip at 5 km: reply 83.6 µs later, envelope, `dbg_pulse`, `pair_valid` |
| `ila_reply_undersampled_i4.png` | A reply at 1 sample / 4 cycles: carrier undersampled (2.5 samples per cycle) |
| `ila_squitter_window_i40.png` | The 3.8 ms window with 2500 pps squitters every 400 µs and our reply at 84 µs |
| `ila_w600_rejected_window_i40.png` | `w 600`: width error, no reply, only squitters |
| `ila_w600_rejected_i1.png` | `w 600` at full rate: 6 µs pulses; the GS checks them 16.8 µs later (uplink delay at 5 km) |
| `ila_w700_accepted_i1.png` | `w 700`: no error, reply and valid pair |
