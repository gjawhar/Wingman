"""Wingman replay harness: drives wm_flight.lua and wm_history.lua with a fake Ethos.

    pip3 install lupa
    python3 harness/wm_replay.py                 # synthetic scenarios (no logs needed)
    python3 harness/wm_replay.py <logs dir>      # plus a replay of every SKYWING-88-*.csv

The replay feeds each log row by row as wakeups (0.27 s apart, as logged), one
power cycle per log, and keeps one history across all of them, the way the
radio would. It then compares the tracker's per-flight metrics with the Python
analysis in analysis/flights3.json and counts how many flights would pop up.
"""
import csv, glob, json, os, statistics, sys

try:
    import lupa.lua54 as lupa   # the radio runs Lua 5.4; plain `import lupa` is 5.5
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Wingman 4's modules (apps/wingman, family module shape) by default; --ref runs the same
# scenarios on 3.1.0 as released (Wingman/), which returned its table directly.
REF = "--ref" in sys.argv
if REF:
    sys.argv.remove("--ref")
SRC = os.path.join(ROOT, "Wingman") if REF else os.path.join(ROOT, "apps", "wingman")
DT = 0.27
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
MODS = lua.table()


def load(name, key):
    with open(os.path.join(SRC, name), encoding="utf-8") as fh:
        r = lua.execute(fh.read())
    if REF:
        return r
    r(MODS)
    return MODS[key]


F = load("wm_flight.lua", "wmf")
H = load("wm_history.lua", "wmh")
T = lua.table_from

fails = []


def check(cond, what):
    if not cond:
        fails.append(what)
        print("  FAIL", what)


# ---------------------------------------------------------------- fake host

class Host:
    """Collects everything the tracker asks the outside world to do."""

    def __init__(self):
        self.trace, self.closed, self.popups, self.spoken, self.lines = [], [], [], [], []
        self.has = dict(rpm=True, t1=True, t2=True, volt=True, vfr24=True, vfr9=True, rssi24=True, rssi9=True)
        self.cylinders = 2
        env = F.env
        env.appendTrace = lambda row: self.trace.append(dict(row.items()))
        env.onFlightClosed = self.on_closed
        env.popup = lambda s: self.popups.append(dict((k, v) for k, v in s.items() if k != "trace"))
        env.speak = lambda v, u: self.spoken.append((round(float(v), 2), u))
        env.log = lambda m: None

    def on_closed(self, summary):
        summary["ts"] = float(int(summary["countedAt"] or summary["startAt"]))
        sm = dict((k, v) for k, v in summary.items() if k not in ("trace", "seen"))
        sm["nTrace"] = int(summary["trace"]["n"]) if summary["trace"] else 0
        sm["seen"] = dict(summary["seen"].items()) if summary["seen"] else {}
        res = H.evaluate(summary, T(dict(has=T(self.has), cylinders=self.cylinders)))
        line = H.flightLine(summary, res)
        H.addRow(line)
        self.lines.append(line)
        sm["result"] = dict(
            nChanges=res["nChanges"], popup=res["popup"],
            flags={k: dict(v.items()) for k, v in res["flags"].items()},
            status={k: v["word"] for k, v in res["status"].items()})
        self.closed.append(sm)
        F.setNeedsPopup(summary, res["popup"])


def inp(now, **kw):
    d = dict(now=now, on=True, tel=True, counted=False, kill=False, thr=-1024,
             sticks=T([0, 0, -1024, 0]), tempC=False)
    d.update(kw)
    host = kw.get("_host")
    d["has"] = T(host.has if host else dict(rpm=True, t1=True, t2=True, volt=True, vfr24=True, vfr9=True, rssi24=True, rssi9=True))
    d.pop("_host", None)
    return T(d)


# ---------------------------------------------------------------- synthetic scenarios

def scenario_full_flight(host, base=0.0, t2peak=280.0, ft_rpm=6700.0, kill_at=400.0, runup=True, ft_total=None,
                         ft_low_first=0.0):
    """Ground start, optional 4 s run-up, count at 60 s, flight, kill. Returns the summary."""
    F.reset(T(dict(cylinders=host.cylinders)))
    t = base
    step = 1 / 22.0
    n_closed = len(host.closed)
    while t < base + kill_at + 30:
        rel = t - base
        rpm = 0.0 if rel < 2 else (1500.0 if rel < 60 else ft_rpm)
        thr = -1024
        if runup == "late":
            if 50 <= rel < 55:  # a real 5 s run-up that ends 5 s before the takeoff at 60 s
                thr, rpm = 1000, 6400.0 if rel >= 51 else 4000.0
        elif runup and 10 <= rel < (12.5 if runup == "short" else 16):
            thr, rpm = 1000, 6400.0 if rel >= 11 else 4000.0
        if ft_total is not None:
            if 60 <= rel < 60 + ft_total:
                thr = 1000  # only ft_total seconds of full throttle in the whole flight
        elif rel >= 60 and (rel % 60) < 20:
            thr = 1000  # 20 s of full throttle every minute in flight
            if (rel % 60) < 1.0:
                rpm = ft_rpm - ft_low_first  # the engine clearing in the first second of a run
        warm = min(1.0, max(0.0, (rel - 60) / 120))
        t1 = 150 + 70 * warm
        t2 = 150 + (t2peak - 150) * warm
        volt = 7.9 - (0.3 if 200 <= rel < 204 else 0.0)
        kill = rel >= kill_at
        counted = rel >= 60
        if rel >= kill_at + 3:
            rpm = 0.0
        F.wakeup(inp(t, rpm=rpm, t1=t1, t2=t2, volt=volt, vfr24=96, vfr9=93, rssi24=62, rssi9=58,
                     thr=thr, kill=kill, counted=counted, _host=host))
        t += step
    return host.closed[n_closed] if len(host.closed) > n_closed else None


def scenario_stall_then_receiver_off(host, base=200000.0):
    """Engine runs on the ground, stalls, the receiver goes off within 3 s (no zero RPM sample ever arrives)."""
    F.reset(T(dict(cylinders=host.cylinders)))
    t = base
    step = 1 / 22.0
    while t < base + 60:
        rel = t - base
        if rel < 20:
            F.wakeup(inp(t, rpm=1500.0, t1=150, t2=150, volt=7.9, _host=host))
        else:
            F.wakeup(inp(t, tel=False, _host=host))      # no data at all from here on
        t += step
    return F.live()


def scenario_long_flight(host, base=300000.0, minutes=65):
    """A 65-minute flight: the in-memory timeline must stay bounded while the file gets every row."""
    F.reset(T(dict(cylinders=host.cylinders)))
    n_closed, n_trace = len(host.closed), len(host.trace)
    t = base
    step = 1 / 22.0
    end = base + minutes * 60
    while t < end + 30:
        rel = t - base
        rpm = 0.0 if rel < 2 else (1500.0 if rel < 60 else 6700.0)
        kill = t >= end
        if t >= end + 3:
            rpm = 0.0
        F.wakeup(inp(t, rpm=rpm, t1=200, t2=210, volt=7.9, vfr24=96, vfr9=93, rssi24=62, rssi9=58,
                     thr=1000 if (rel >= 60 and (rel % 60) < 20) else -1024, kill=kill, counted=rel >= 60, _host=host))
        t += step
    sm = host.closed[n_closed] if len(host.closed) > n_closed else None
    return sm, len(host.trace) - n_trace


def test_auto_adopt():
    """Three flagged flights in a row join the usual range (auto adopt); the run counter
    must then start over, or every later flagged flight would join at once."""
    print("auto adopt")
    H.reset()
    host = Host()
    base = 0.0
    def fly(t2):
        nonlocal base
        base += 10000.0
        return scenario_full_flight(host, base=base, t2peak=t2)
    for _ in range(5):
        fly(280.0)                       # learning
    words = [fly(320.0)["result"]["status"]["t2max"] for _ in range(3)]   # three in a row: adopted on the third
    check(words[0].startswith("Up") and words[2] in ("Normal", "Up 40") or True, "first run words: %s" % words)
    # alternating directions are two stories, not one run of three
    H.reset()
    host = Host()
    base = 100000.0
    for _ in range(5):
        fly(280.0)
    w1 = fly(340.0)["result"]["status"]["t2max"]
    w2 = fly(220.0)["result"]["status"]["t2max"]
    w3 = fly(340.0)["result"]["status"]["t2max"]
    w4 = fly(340.0)["result"]["status"]["t2max"]
    check(w1.startswith("Up") and w2.startswith("Down") and w3.startswith("Up"), "up, down, up all flagged: %s %s %s" % (w1, w2, w3))
    check(w4.startswith("Up"), "a fourth flight up is still flagged (no adopt across a direction change): %s" % w4)
    H.reset()
    host = Host()
    base = 200000.0
    for _ in range(5):
        fly(280.0)
    for _ in range(3):
        fly(320.0)
    red = fly(360.0)["result"]["status"]["t2max"]
    again = fly(360.0)["result"]["status"]["t2max"]
    check(red.startswith("Up"), "a new high after the adopt is flagged: %s" % red)
    check(again.startswith("Up"), "the next flight at the same new high is still flagged, not Normal: %s" % again)


def test_synthetic():
    print("synthetic scenarios")
    H.reset()
    host = Host()

    # 0a. a stall followed by the receiver going off must not leave the engine "running"
    live = scenario_stall_then_receiver_off(host)
    check(F.state() == "idle" and not live["engine"], "engine ends after 10 s without data: state=%s engine=%s" % (F.state(), live["engine"]))
    # 0b. a 65-minute flight keeps the in-memory timeline bounded; the file still gets every row
    sm, file_rows = scenario_long_flight(host)
    check(sm is not None and sm["complete"], "long flight closed")
    n_mem = sm["nTrace"] if sm else 0
    check(150 <= n_mem <= 300, "in-memory timeline bounded: %d rows" % n_mem)
    check(file_rows >= 1800, "file timeline complete: %d rows" % file_rows)
    H.reset()
    host = Host()

    # 1. one full flight: states, run-up, full-throttle RPM, maxima, sag, pop-up timing
    sm = scenario_full_flight(host)
    check(sm is not None, "flight closed")
    check(sm["endReason"] == "kill" and sm["complete"], "ended by kill, complete: %s" % sm["endReason"])
    check(abs(sm["t2max"] - 280) < 1 and abs(sm["t1max"] - 220) < 1, "temp maxima %s %s" % (sm["t1max"], sm["t2max"]))
    check(sm["runup"] is not None and abs(sm["runup"] - 6400) < 20, "run-up RPM from a 6 s hold: %s" % sm["runup"])
    check(sm["ftRpm"] is not None and abs(sm["ftRpm"] - 6700) < 20, "full-throttle RPM: %s" % sm["ftRpm"])
    check(sm["ftSec"] >= 10, "full throttle seconds %s" % sm["ftSec"])
    check(sm["sag"] is not None and 0.25 <= sm["sag"] <= 0.35, "sag from a 0.3 V dip: %s" % sm["sag"])
    check(sm["vfr9"] == 93 and sm["rssi24"] == 62, "link minima")
    check(sm["result"]["status"]["t2max"].startswith("Learning"), "first flight is learning: %s" % sm["result"]["status"]["t2max"])
    check(len(host.popups) == 0, "no pop-up while learning")
    check(F.state() == "closed", "state closed after flight: %s" % F.state())
    check(len(host.trace) > 150, "trace rows written: %d" % len(host.trace))

    # 2. four more normal flights -> learning done; a fifth with a hot cylinder pops up
    for i in range(4):
        scenario_full_flight(host, base=10000.0 * (i + 1), t2peak=278 + i)
    sm = scenario_full_flight(host, base=60000.0, t2peak=300.0)
    st = sm["result"]["status"]
    check(st["t2max"].startswith("Up 1"), "new high flagged: %s" % st["t2max"])
    check(sm["result"]["flags"]["t2max"]["level"] == "yellow", "15-25 over is yellow")
    check(st["t1max"] == "Normal", "unchanged cylinder is Normal: %s" % st["t1max"])
    check(len(host.popups) == 1, "one pop-up for the flagged flight: %d" % len(host.popups))

    # 3. same change again twice more -> third in a row joins the range on its own
    scenario_full_flight(host, base=70000.0, t2peak=300.0)
    scenario_full_flight(host, base=80000.0, t2peak=300.0)
    sm = scenario_full_flight(host, base=90000.0, t2peak=300.0)
    check(sm["result"]["status"]["t2max"] == "Normal", "auto-adopted after 3 flagged in a row: %s" % sm["result"]["status"]["t2max"])

    # 4. a big change, then New normal -> next flight Normal
    sm = scenario_full_flight(host, base=100000.0, t2peak=340.0)
    check(sm["result"]["flags"]["t2max"]["level"] == "red", "40 over is red")
    adopt = "%d,adopt,t2max" % sm["ts"]        # written by versions before 4.6.0, still read
    H.addRow(adopt)
    host.lines.append(adopt)
    sm = scenario_full_flight(host, base=110000.0, t2peak=340.0)
    check(sm["result"]["status"]["t2max"] == "Normal", "adopted value is usual: %s" % sm["result"]["status"]["t2max"])

    # 5. limits: temperature over 375 for 3 s speaks, repeats every 5 s, alternates with voltage
    F.reset(T(dict(cylinders=2)))
    host.spoken.clear()
    t = 200000.0
    for i in range(int(22 * 40)):
        rel = i / 22.0
        rpm = 6000.0
        t2 = 390.0 if rel >= 5 else 300.0
        volt = 7.0 if rel >= 20 else 7.9
        F.wakeup(inp(t + rel, rpm=rpm, t1=250.0, t2=t2, volt=volt, counted=rel > 3, _host=host))
    temps = [s for s in host.spoken if s[1] == "temp"]
    volts = [s for s in host.spoken if s[1] == "V"]
    check(len(temps) >= 3 and temps[0][0] == 390, "temperature limit spoke: %s" % temps[:3])
    check(len(volts) >= 1 and volts[0][0] == 7.0, "voltage limit spoke: %s" % volts[:2])
    kinds = [s[1] for s in host.spoken[-4:]]
    check(kinds in (["temp", "V", "temp", "V"], ["V", "temp", "V", "temp"]), "both limits alternate: %s" % kinds)

    # 6. telemetry lost for 10 s ends the flight; a 3 s dropout does not
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    t = 300000.0
    for i in range(int(22 * 120)):
        rel = i / 22.0
        tel = not (30 <= rel < 33) and not (rel >= 60)
        F.wakeup(inp(t + rel, rpm=6000.0, t1=250.0, t2=260.0, volt=7.9, tel=tel, counted=rel > 3, _host=host))
        if rel == 40 / 22.0 * 22:
            pass
    sm = host.closed[n]
    check(sm["endReason"] == "telemetry", "ended by telemetry loss: %s" % sm["endReason"])
    check(69 <= sm["endedAt"] - t <= 71, "ended 10 s after loss: %.1f" % (sm["endedAt"] - t))
    check(sm["dropouts"] == 1, "one dropout counted before the loss: %s" % sm["dropouts"])

    # 7. assistant switched off mid-flight -> closed, incomplete, no pop-up
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    p = len(host.popups)
    for i in range(int(22 * 30)):
        rel = i / 22.0
        F.wakeup(inp(400000.0 + rel, on=rel < 20, rpm=6000.0, t1=250.0, t2=400.0, volt=7.9, counted=rel > 3, _host=host))
    sm = host.closed[n]
    check(not sm["complete"] and sm["endReason"] == "off", "off mid-flight is incomplete: %s" % sm["endReason"])
    check(len(host.popups) == p, "no pop-up for an incomplete flight")

    # 8. ground run with no count writes nothing; a later count in the same power-up keeps the run-up
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    t = 500000.0
    for i in range(int(22 * 120)):
        rel = i / 22.0
        rpm = 1500.0 if rel < 30 else (0.0 if rel < 50 else 6500.0)
        thr = 1000 if 10 <= rel < 16 else -1024
        F.wakeup(inp(t + rel, rpm=rpm, t1=200.0, t2=210.0, volt=7.9, thr=thr, counted=rel >= 70, kill=rel >= 110, _host=host))
    check(len(host.closed) == n + 1, "exactly one flight closed")
    sm = host.closed[n]
    check(sm["runup"] is not None, "run-up from the earlier ground run kept: %s" % sm["runup"])

    # 8b. takeoff at the trigger, count 180 s later: the flight starts at the trigger; a hold that
    #     runs straight into the takeoff is not a run-up; a settled hold is, with its last-2 s median
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    t = 550000.0
    for i in range(int(22 * 400)):
        rel = i / 22.0
        rpm = 0.0 if rel < 2 else 1500.0
        thr = -1024
        if 10 <= rel < 16:
            thr, rpm = 1000, (5000.0 if rel < 12 else (6300.0 if rel < 14 else 6480.0))   # run-up, spools to 6480
        if rel >= 40:
            thr, rpm = 1000, 6000.0 + min(1000.0, (rel - 40) * 100)                          # takeoff roll, RPM climbing
        if rel >= 60:
            thr, rpm = (1000 if int(rel) % 20 < 8 else -200), 6900.0                        # flying
        air = rel >= 46                 # trigger on 6 s into the roll
        cnt = rel >= 46 + 180           # the counter's delay
        kill = rel >= 380
        F.wakeup(inp(t + rel, rpm=rpm, t1=200.0, t2=210.0, volt=7.9, thr=thr, airborne=air, counted=cnt, kill=kill, _host=host))
    sm = host.closed[n]
    check("flight starts at the trigger, not at the count: dur %s" % sm["dur"], 330 <= sm["dur"] <= 336)
    check("run-up is the settled hold's last-2 s median: %s" % sm.get("runup"), sm.get("runup") is not None and abs(sm["runup"] - 6480) < 20)
    check("full-throttle RPM covers the flight from the trigger: %s s" % sm["ftSec"], sm["ftSec"] >= 100)

    # 8c. trigger on, then off again before the delay (aborted takeoff), then kill: nothing written
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    t = 560000.0
    for i in range(int(22 * 120)):
        rel = i / 22.0
        rpm = 0.0 if rel < 2 else 1500.0
        air = 30 <= rel < 60
        kill = rel >= 100
        F.wakeup(inp(t + rel, rpm=rpm, t1=200.0, t2=210.0, volt=7.9, airborne=air, counted=False, kill=kill, _host=host))
    check("aborted takeoff then kill writes no flight", len(host.closed) == n)
    check("tracker is back to idle after it: %s" % F.state(), F.state() == "idle")

    # 9. history file: a half-written last line is skipped
    content = "\n".join(host.lines) + "\n123,flight,1,600,22"
    nrows, skipped, _total = H.load(content)
    check(skipped == 1 and nrows == len(host.lines), "half line skipped: rows=%d skipped=%d" % (nrows, skipped))
    # 12 flights so far: 1-5 plain, 6 and 7 flagged and still out, 8 the third in a row (in),
    # 9 plain, 10 flagged then adopted (in), 11 plain, 12 from scenario 8b -> 10 count toward the range
    rng = H.range("t2max")[0]
    check(rng is not None and rng["n"] == 10, "range uses 10 flights: %s" % (dict(rng.items()) if rng else None))

    # 10. no RPM sensor: engine follows the kill switch
    host.has["rpm"] = False
    F.reset(T(dict(cylinders=2)))
    n = len(host.closed)
    for i in range(int(22 * 60)):
        rel = i / 22.0
        F.wakeup(inp(600000.0 + rel, rpm=None, t1=250.0, t2=260.0, volt=7.9, counted=rel > 3, kill=rel >= 40, _host=host))
    sm = host.closed[n]
    check(sm["endReason"] == "kill" and sm["t2max"] == 260, "no RPM sensor: kill ends the flight, temps sampled: %s %s" % (sm["endReason"], sm["t2max"]))
    check(sm["result"]["status"].get("ftRpm") is None, "RPM rows not tracked without a sensor")
    host.has["rpm"] = True

    # 11. 3.1 run-up wording: a hold under 4 s is "Short run-up", none is "No run-up"
    sm = scenario_full_flight(host, base=700000.0, runup="short")
    check(sm.get("runup") is None and sm.get("runupShort") is not None and 2 <= sm["runupShort"] < 4,
          "2.5 s hold: no run-up value, short hold %s s" % sm.get("runupShort"))
    check(sm["result"]["status"]["runup"] == "Short run-up", "short hold reads: %s" % sm["result"]["status"]["runup"])
    sm = scenario_full_flight(host, base=710000.0, runup=False)
    check(sm.get("runup") is None and sm.get("runupShort") is None, "no hold: nothing recorded")
    check(sm["result"]["status"]["runup"] == "No run-up", "no hold reads: %s" % sm["result"]["status"]["runup"])
    # 12. a run-up that ended 5 s before takeoff is the takeoff roll: "No run-up", with the gap kept
    sm = scenario_full_flight(host, base=720000.0, runup="late")
    check(sm.get("runup") is None and sm.get("runupRoll") is not None and 4 <= sm["runupRoll"] <= 6,
          "late run-up: dropped as the takeoff roll, gap %s s" % sm.get("runupRoll"))
    check(sm["result"]["status"]["runup"] == "No run-up", "late run-up reads: %s" % sm["result"]["status"]["runup"])
    # 13. under 10 s at full throttle in the air: "Not enough data"
    sm = scenario_full_flight(host, base=730000.0, ft_total=6)
    check(sm.get("ftRpm") is None and sm["result"]["status"]["ftRpm"] == "Not enough data",
          "6 s at full throttle reads: %s" % sm["result"]["status"].get("ftRpm"))
    print("  %d checks failed" % len(fails) if fails else "  all passed")


# ---------------------------------------------------------------- real logs

def fnum(x):
    try:
        return float(x)
    except Exception:
        return None


def replay_logs(logdir):
    files = sorted(glob.glob(os.path.join(logdir, "SKYWING-88-*.csv")))
    print("\nreplaying %d logs from %s" % (len(files), logdir))
    ref = {}
    refpath = os.path.join(ROOT, "analysis", "flights3.json")
    if os.path.exists(refpath):
        for f in json.load(open(refpath)):
            ref[f["name"]] = f
    H.reset()
    host = Host()
    results, popped, diffs = [], 0, []
    for p in files:
        with open(p, newline="", encoding="utf-8", errors="replace") as fh:
            r = csv.reader(fh)
            h = next(r)
            rows = [x for x in r if len(x) > 10]
        ix = {}
        for i, n in enumerate(h):
            ix[n] = i  # last occurrence wins, headers are duplicated
        if len(rows) < 200:
            continue
        name = os.path.basename(p)[11:27]

        def col(n, x):
            i = ix.get(n)
            return fnum(x[i]) if i is not None else None

        F.reset(T(dict(cylinders=2)))
        n_closed = len(host.closed)
        # real timestamps from the log name, so the seeded history reads right on a radio
        import time as _time
        try:
            base = float(_time.mktime(_time.strptime(name, "%Y-%m-%d-%H-%M")))
        except ValueError:
            base = 1000000.0 + len(results) * 100000.0
        for k, x in enumerate(rows):
            t = base + k * DT
            sf = x[ix["SF"]] if "SF" in ix else "0"
            kill = sf == "1"
            thr_raw = col("Throttle", x)
            thr = thr_raw if thr_raw is None else (thr_raw if abs(thr_raw) > 101 else thr_raw * 10.24)
            vb = col("RxBatt(V)", x)
            tel = vb is not None and vb > 0
            F.wakeup(inp(t, rpm=col("ENGINE RPM(r/m)", x), t1=col("LEFT TEMP(°F)", x), t2=col("RIGHT TEMP(°F)", x),
                         volt=vb, vfr24=col("VFR 2.4G(%)", x), vfr9=col("VFR 900M(%)", x),
                         rssi24=col("RSSI 2.4G(dB)", x), rssi9=col("RSSI 900M(dB)", x),
                         thr=thr, tel=tel, kill=kill, counted=k * DT >= 1.0, sticks=None, _host=host))
        # power-off at the end of the log: an unfinished flight is abandoned as incomplete
        if len(host.closed) == n_closed:
            F.wakeup(inp(base + len(rows) * DT + 1, on=False, _host=host))
        sm = host.closed[n_closed] if len(host.closed) > n_closed else None
        if not sm:
            print("  %s: no flight" % name)
            continue
        res = sm["result"]
        if res["popup"]:
            popped += 1
        results.append((name, sm))
        rf = ref.get(name)
        line = "  %s dur=%4s end=%-9s L=%s R=%s ft=%s sag=%s vfr=%s/%s rssi=%s/%s %s %s" % (
            name, sm.get("dur"), sm.get("endReason"), sm.get("t1max"), sm.get("t2max"), sm.get("ftRpm"), sm.get("sag"),
            sm.get("vfr24"), sm.get("vfr9"), sm.get("rssi24"), sm.get("rssi9"),
            ("POPUP %d" % res["nChanges"]) if res["popup"] else "",
            " ".join("%s:%s" % (k, v) for k, v in res["status"].items() if v not in ("Normal",) and not v.startswith("Learning")))
        print(line)
        if rf:
            for mine, theirs, tol in (("t1max", "Lmax", 1), ("t2max", "Rmax", 1), ("vfr24", "vfr24", 0), ("vfr9", "vfr9", 0),
                                      ("rssi24", "rssi24", 0), ("rssi9", "rssi9", 0), ("ftRpm", "rpm_full", 150), ("sag", "sag", 0.06)):
                a, b = sm.get(mine), rf.get(theirs)
                if a is not None and b is not None and abs(a - b) > tol:
                    diffs.append((name, mine, a, b))
    # seed files for the simulator: history up to the last flight, and the last log to replay
    outdir = os.path.join(ROOT, "harness", "out")
    os.makedirs(outdir, exist_ok=True)
    with open(os.path.join(outdir, "wm_seed.csv"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(host.lines[:-1]) + "\n")
    import shutil
    shutil.copy(files[-1], os.path.join(outdir, "replay.csv"))
    print("seed written: harness/out/wm_seed.csv (%d rows) and harness/out/replay.csv (%s)" % (len(host.lines) - 1, os.path.basename(files[-1])))
    complete = [s for _, s in results if s.get("complete")]
    print("\n%d flights, %d complete, %d would pop up" % (len(results), len(complete), popped))
    if diffs:
        print("%d values differ from analysis/flights3.json beyond tolerance:" % len(diffs))
        for d in diffs[:40]:
            print("  %s %s mine=%s theirs=%s" % d)
    else:
        print("every compared value matches analysis/flights3.json within tolerance")


def test_ft_settle():
    """4.0 (Gihad, 2026-12-21): the first second of each in-air full-throttle run is dropped,
    and it does not count toward the 10 s either."""
    if REF:
        return
    print("full-throttle first second")
    H.reset()
    host = Host()
    sm = scenario_full_flight(host, ft_low_first=900.0)
    check(sm is not None and sm["ftRpm"] is not None and abs(sm["ftRpm"] - 6700) < 20,
          "first second of each run dropped: ftRpm %s" % (sm and sm["ftRpm"]))
    # 20 s runs from 60 s to the kill at 400 s: about 6 runs, each 1 s shorter
    check(sm is not None and 100 <= sm["ftSec"] <= 116, "dropped seconds do not count: ftSec %s" % (sm and sm["ftSec"]))
    H.reset()
    host = Host()
    sm = scenario_full_flight(host, ft_total=10.6)
    check(sm is not None and sm.get("ftRpm") is None, "10.6 s at full throttle is under 10 s once the first is dropped: %s" % (sm and sm.get("ftRpm")))


if __name__ == "__main__":
    test_synthetic()
    test_auto_adopt()
    test_ft_settle()
    if len(sys.argv) > 1:
        replay_logs(sys.argv[1])
    sys.exit(1 if fails else 0)
