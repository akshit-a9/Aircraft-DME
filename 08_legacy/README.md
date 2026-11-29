# 08_legacy: Milestones 1–3

The design from before the 2 Nov 2026 spec change. It used three packaged AXI IPs, a 1 MHz
carrier and our own ground station. The final build does **not** use it; it is kept for reference.

| Folder | What's in it |
|---|---|
| `rtl/` | Milestone RTL. TX: `pulse_pair_core`, `modulator`. RX: `envelope_demod`, `pair_detector`. Ground station: `gs_reply_core`, `range_model`, `reply_scheduler`. Debug: `ila_timestamp` |
| `sim/` | Milestone testbenches (`tb_tx_chain`, `tb_rx_chain`, `tb_gs_chain`, `tb_reply_scheduler`, ...) |
| `ip_repo/` | The three packaged IPs: `dme_pulse_gen`, `dme_pulse_pair_detector`, `dme_ground_station`. Each `src/` holds copies of the `rtl/` files |
| `vivado/dme_m1/` | The Vivado project (`dme_m1.xpr`, ZedBoard) with its block design |
| `vitis/` | The Vitis workspace: platform `dme_m1_bd_wrapper`, app `dme_m1_app` (drivers + `main.c`) |
| `scripts/` | Table generators used at the time (`raised_cosine_lut.py`, `sine_lut.py`) |

The folders keep their original relative layout, so `vivado/dme_m1/dme_m1.xpr` still finds
`../../rtl`, `../../sim` and `../../ip_repo`.

The Vitis workspace stores absolute paths from its old location. To rebuild it, create a new
platform from a fresh hardware export.

Documentation: [07_docs/receiver.md](../07_docs/receiver.md) (Milestone 2) and
[07_docs/ground_station.md](../07_docs/ground_station.md) (Milestone 3).
