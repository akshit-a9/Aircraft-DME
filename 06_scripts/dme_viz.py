"""dme_viz.py - live plots of the DME program's once-a-second serial report.

    python 06_scripts/dme_viz.py                       (finds the board's COM port by itself)
    python 06_scripts/dme_viz.py COM9                  (close any other terminal on COM9 first)
    python 06_scripts/dme_viz.py COM9 --log run.csv    (also save every second to a CSV file)
    python 06_scripts/dme_viz.py --replay saved.txt    (plot a saved terminal log, no board)

Type commands (c, r, w 700, i 4, s, h) in the box at the bottom and press Enter: they go to the
board exactly as from a serial terminal. Every line from the board is also printed in this console.

The ground station is set on the VIO in Vivado, and the aircraft cannot see it, so the board only
prints the AC line: the measured distance and speed. Compare them with the VIO's set_distance_m and
gs_distance_now. (Logs from the older firmware, which also printed a GS line, still plot the
GS-vs-aircraft comparison.)

Panels: distance, error against the GS (old logs only), speed (+ away / - towards),
replies per second and pairs per window. Needs: pip install pyserial matplotlib
"""
import argparse
import csv
import queue
import re
import sys
import threading

import matplotlib
import matplotlib.pyplot as plt
from matplotlib.animation import FuncAnimation
from matplotlib.widgets import TextBox

# ---------------- parsing the report ----------------
# GS  set 50.000 km  now 3.000 km  fly away 200 m/s  eff 100%  squitter 2500 pps  err w0 d0
# AC  TRACK  3.004 km  speed 101 m/s away  spread 3003..3004 m  | replies 28/29  pairs/window 9.4
# AC  SEARCH looking for our reply  | replies 18/32  pairs/window 9.5
GS_RE = re.compile(r"GS\s+set\s+(-?[\d.]+) km\s+now\s+(-?[\d.]+) km\s+"
                   r"(static|fly\s+(towards|away)\s+(\d+) m/s)\s+eff\s+(\d+)%"
                   r"(?:\s+squitter\s+(\d+) pps)?\s+err\s+w(\d+)\s+d(\d+)")
AC_RE = re.compile(r"AC\s+(TRACK|SEARCH)")
AC_KM = re.compile(r"TRACK\s+(-?[\d.]+) km")
AC_SPEED = re.compile(r"speed\s+(\d+) m/s (towards|away)")
AC_SPREAD = re.compile(r"spread\s+(-?\d+)\.\.(-?\d+) m")
AC_REPLIES = re.compile(r"replies\s+(\d+)/(\d+)")
AC_PW = re.compile(r"pairs/window\s+([\d.]+)")

FIELDS = ["t", "gs_set_km", "gs_now_km", "gs_fly", "gs_away", "gs_speed", "gs_eff", "gs_squitter",
          "gs_err_w", "gs_err_d", "ac_state", "ac_km", "ac_speed", "spread_min_m", "spread_max_m",
          "replies", "windows", "pairs_per_window", "gs_v_eff"]
NO_GS = {k: None for k in ("gs_set_km", "gs_now_km", "gs_fly", "gs_away", "gs_speed", "gs_eff",
                           "gs_squitter", "gs_err_w", "gs_err_d")}


class Report:
    """Turns lines into one sample per GS + AC line pair."""

    def __init__(self):
        self.gs = None
        self.speed_set = 200
        self.t = 0
        self.messages = []          # other lines (command answers), newest last
        self.v_gs = 0.0             # GS speed as it really moves (see gs_effective_speed)
        self.prev_now = None

    def feed(self, line):
        m = GS_RE.search(line)
        if m:
            fly = m.group(3) != "static"
            if fly:
                self.speed_set = int(m.group(5))
            self.gs = dict(gs_set_km=float(m.group(1)), gs_now_km=float(m.group(2)), gs_fly=int(fly),
                           gs_away=int(m.group(4) == "away") if fly else 0, gs_speed=self.speed_set,
                           gs_eff=int(m.group(6)), gs_squitter=int(m.group(7) or 0),
                           gs_err_w=int(m.group(8)), gs_err_d=int(m.group(9)))
            return None
        m = AC_RE.search(line)
        if m:
            s = dict(self.gs or NO_GS, t=self.t, ac_state=m.group(1), ac_km=None, ac_speed=None,
                     spread_min_m=None, spread_max_m=None, replies=None, windows=None,
                     pairs_per_window=None, gs_v_eff=None)
            self.t += 1
            if self.gs is not None:
                # The GS finishes its current step period before a new speed / direction applies,
                # so switch at its next step (fly off: at once).
                target = gs_effective_speed(s)
                stepped = self.prev_now is not None and s["gs_now_km"] != self.prev_now
                if target == 0 or self.v_gs == 0 or stepped:
                    self.v_gs = target
                self.prev_now = s["gs_now_km"]
                s["gs_v_eff"] = self.v_gs
            if (k := AC_KM.search(line)):
                s["ac_km"] = float(k.group(1))
            if s["ac_state"] == "TRACK":
                k = AC_SPEED.search(line)
                s["ac_speed"] = (int(k.group(1)) * (1 if k.group(2) == "away" else -1)) if k else 0
            if (k := AC_SPREAD.search(line)):
                s["spread_min_m"], s["spread_max_m"] = int(k.group(1)), int(k.group(2))
            if (k := AC_REPLIES.search(line)):
                s["replies"], s["windows"] = int(k.group(1)), int(k.group(2))
            if (k := AC_PW.search(line)):
                s["pairs_per_window"] = float(k.group(1))
            return s
        if line.strip():
            self.messages = (self.messages + [(self.t, line.strip())])[-3:]
        return None

    def recent_messages(self, secs=5):
        """Command answers from the last few seconds only (an old 'searching' is not the state)."""
        return [text for t, text in self.messages if self.t - t <= secs]


def gs_effective_speed(s):
    """What the GS really does: 1 km every floor(1000 / v) s. + away, - towards, 0 static."""
    if not s["gs_fly"] or s["gs_speed"] <= 0:
        return 0.0
    v = 1000.0 / (1000 // s["gs_speed"])
    return v if s["gs_away"] else -v


# ---------------- serial ----------------
def serial_reader(ser, q, stop):
    buf = b""
    while not stop.is_set():
        try:
            buf += ser.read(ser.in_waiting or 1)
        except Exception as e:                       # unplugged
            q.put(f"[serial error: {e}]")
            return
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            q.put(line.decode("ascii", "replace").rstrip("\r"))


# ---------------- plots ----------------
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("port", nargs="?", help="serial port, e.g. COM9")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--span", type=int, default=120, help="seconds shown (default 120)")
    ap.add_argument("--log", help="save every second to this CSV file")
    ap.add_argument("--replay", help="plot a saved terminal log instead of a serial port")
    ap.add_argument("--snapshot", help="with --replay: save the plot to this PNG and exit")
    a = ap.parse_args()
    if not a.port and not a.replay:
        from serial.tools import list_ports
        ports = [p.device for p in list_ports.comports()]
        if len(ports) != 1:
            ap.error(f"COM ports found: {ports or 'none'}. Give one, e.g. dme_viz.py COM9")
        a.port = ports[0]
        print(f"using {a.port}")
    if a.snapshot:
        matplotlib.use("Agg")
    for k in list(plt.rcParams):                     # typing in the command box must not
        if k.startswith("keymap."):                  # trigger save / quit / fullscreen keys
            plt.rcParams[k] = []

    q, stop, ser = queue.Queue(), threading.Event(), None
    if a.replay:
        with open(a.replay, encoding="utf-8", errors="replace") as f:
            for line in f:
                q.put(line.rstrip("\r\n"))
    else:
        import serial                                # pyserial
        try:
            ser = serial.Serial(a.port, a.baud, timeout=0.2)
        except serial.SerialException as e:
            sys.exit(f"cannot open {a.port}: {e}\n(close PuTTY / the Vitis terminal first)")
        threading.Thread(target=serial_reader, args=(ser, q, stop), daemon=True).start()

    log_file = open(a.log, "w", newline="") if a.log else None
    log = csv.DictWriter(log_file, FIELDS) if log_file else None
    if log:
        log.writeheader()

    rep, data = Report(), []

    fig = plt.figure(figsize=(12, 9))
    fig.canvas.manager.set_window_title("DME live view")
    gsp = fig.add_gridspec(5, 1, height_ratios=[0.55, 3, 1.6, 2, 1.6], hspace=0.45,
                           left=0.07, right=0.93, top=0.97, bottom=0.09)
    ax_txt = fig.add_subplot(gsp[0]); ax_txt.axis("off")
    ax_d = fig.add_subplot(gsp[1])
    ax_e = fig.add_subplot(gsp[2], sharex=ax_d)
    ax_v = fig.add_subplot(gsp[3], sharex=ax_d)
    ax_r = fig.add_subplot(gsp[4], sharex=ax_d)
    ax_p = ax_r.twinx()

    status = ax_txt.text(0, 1, "waiting for the board ...", va="top", family="monospace", fontsize=10)

    l_set, = ax_d.step([], [], ":", where="post", color="0.5", lw=1.2, label="GS set")
    l_now, = ax_d.step([], [], where="post", color="C0", lw=2, label="GS now (o_distance)")
    l_ac, = ax_d.plot([], [], "o-", color="C1", ms=3, lw=1, label="aircraft")
    ax_d.set_ylabel("distance (km)")
    ax_d.legend(loc="upper left", fontsize=8)

    ax_e.axhline(0, color="0.6", lw=0.8)
    l_err, = ax_e.plot([], [], "o", color="C1", ms=3)
    ax_e.set_ylim(-20, 20)
    ax_e.set_ylabel("AC - GS (m)")
    err_note = ax_e.text(0.99, 0.95, "", transform=ax_e.transAxes, ha="right", va="top", fontsize=8, color="0.4")

    ax_v.axhline(0, color="0.6", lw=0.8)
    l_vgs, = ax_v.step([], [], where="post", color="C0", ls="--", lw=1.5, label="GS actual (changes at its next step)")
    l_vac, = ax_v.plot([], [], "o-", color="C1", ms=3, lw=1, label="aircraft")
    ax_v.set_ylabel("speed (m/s)\n+ away / - towards")
    ax_v.legend(loc="upper left", fontsize=8)

    l_rep, = ax_r.plot([], [], "o-", color="C2", ms=3, lw=1, label="replies / windows")
    l_eff, = ax_r.step([], [], where="post", color="C2", ls="--", lw=1, label="GS efficiency")
    l_pw, = ax_p.plot([], [], "-", color="C3", lw=1, label="pairs / window")
    ax_r.set_ylim(0, 110)
    ax_r.set_ylabel("replies (%)")
    ax_p.set_ylabel("pairs / window", color="C3")
    ax_p.set_ylim(0, 12)
    ax_r.set_xlabel("time (s, one report per second)")
    ax_r.legend(handles=[l_rep, l_eff, l_pw], loc="lower left", fontsize=8, ncol=3)

    box_ax = fig.add_axes([0.16, 0.012, 0.55, 0.035])
    box = TextBox(box_ax, "command  ", initial="")
    if ser is None:
        box_ax.set_visible(False)

    def send(text):
        text = text.strip()
        if not text or ser is None:
            return
        ser.write((text + "\r").encode("ascii", "replace"))
        box.set_val("")
    box.on_submit(send)

    def fit(ax, values, min_span):
        v = [x for x in values if x == x]               # drop NaN
        if not v:
            return
        lo, hi = min(v), max(v)
        span = max(hi - lo, min_span)
        c = (lo + hi) / 2
        ax.set_ylim(c - 0.55 * span, c + 0.55 * span)

    def series(key, rows):
        return [r[key] if r[key] is not None else float("nan") for r in rows]

    def update(_frame):
        new = False
        while True:
            try:
                line = q.get_nowait()
            except queue.Empty:
                break
            if ser is not None:
                print(line, flush=True)
            s = rep.feed(line)
            if s:
                data.append(s)
                new = True
                if log:
                    log.writerow(s); log_file.flush()
        if not new:
            return []

        rows = data[-a.span:]
        t = [r["t"] for r in rows]
        l_set.set_data(t, series("gs_set_km", rows))
        l_now.set_data(t, series("gs_now_km", rows))
        l_ac.set_data(t, series("ac_km", rows))
        err = [(r["ac_km"] - r["gs_now_km"]) * 1000 if r["ac_km"] is not None and r["gs_now_km"] is not None
               else float("nan") for r in rows]
        l_err.set_data(t, err)
        off = sum(1 for e in err if e == e and abs(e) > 20)
        if rows[-1]["gs_now_km"] is None:
            err_note.set_text("ground station on the VIO: compare with gs_distance_now in Vivado")
        else:
            err_note.set_text(f"{off} s off-scale (the second of a 1 km step lags)" if off else "")
        l_vgs.set_data(t, series("gs_v_eff", rows))
        l_vac.set_data(t, series("ac_speed", rows))
        l_rep.set_data(t, [100.0 * r["replies"] / r["windows"] if r["windows"] else float("nan") for r in rows])
        l_eff.set_data(t, series("gs_eff", rows))
        l_pw.set_data(t, series("pairs_per_window", rows))

        ax_d.set_xlim(t[0], max(t[0] + 10, t[-1] + 1))
        # y ranges set by hand every time (set_ylim switches matplotlib's autoscaling off)
        fit(ax_d, series("gs_now_km", rows) + series("ac_km", rows), min_span=1.0)
        fit(ax_v, series("gs_v_eff", rows) + series("ac_speed", rows) + [-50, 50], min_span=100)

        s = rows[-1]
        if s["ac_state"] != "TRACK":
            ac = "SEARCH looking for our reply"
        elif s["ac_km"] is None:
            ac = "TRACK no reply this second"
        else:
            ac = (f"TRACK {s['ac_km']:.3f} km  speed " +
                  (f"{abs(s['ac_speed'])} m/s {'away' if s['ac_speed'] > 0 else 'towards'}"
                   if s["ac_speed"] else "---"))
        if s["gs_now_km"] is None:
            gs_line = "GS  set on the VIO in Vivado (the aircraft cannot see it)"
            err_txt = ""
        else:
            fly = f"fly {'away' if s['gs_away'] else 'towards'} {s['gs_speed']} m/s" if s["gs_fly"] else "static"
            sq = f"squitter {s['gs_squitter']} pps" if s["gs_squitter"] else "squitter off"
            gs_line = (f"GS  set {s['gs_set_km']:.3f} km   now {s['gs_now_km']:.3f} km   {fly}   eff {s['gs_eff']}%"
                       f"   {sq}   GS errors w{s['gs_err_w']} d{s['gs_err_d']}")
            err_txt = f"   (error {err[-1]:+.0f} m)" if err[-1] == err[-1] else ""
        status.set_text(
            f"{gs_line}\n"
            f"AC  {ac}{err_txt}   replies {s['replies']}/{s['windows']}   pairs/window {s['pairs_per_window']}\n"
            + ("    board said: " + "  |  ".join(rep.recent_messages()) if rep.recent_messages() else ""))
        gs_bad = bool(s["gs_err_w"]) or bool(s["gs_err_d"])
        status.set_color("C3" if gs_bad else ("black" if s["ac_state"] == "TRACK" else "C1"))
        return []

    if a.snapshot:
        update(0)
        fig.savefig(a.snapshot, dpi=90)
        print(f"saved {a.snapshot} ({len(data)} seconds)")
        return

    _anim = FuncAnimation(fig, update, interval=250, cache_frame_data=False)
    try:
        plt.show()
    except KeyboardInterrupt:                        # Ctrl+C in the console: just close
        pass
    finally:
        stop.set()
        if ser is not None:
            ser.close()
        if log_file:
            log_file.close()


if __name__ == "__main__":
    main()
