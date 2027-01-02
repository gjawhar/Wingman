"""Generates the synthetic worst-case datasets in the 3.1.0 file formats.

    python3 qa/datasets/gen.py            # writes qa/datasets/out/<name>/
    python3 qa/datasets/verify.py         # loads each one with the real 3.1.0 code

Every value is made up. The repo is public: no real flight data goes in here.
Each dataset is a radio storage folder (scripts/FlightCountData/..., and
scripts/FlightCount/Files/ for 1.x totals) plus expected.json, which says what
3.1.0 must show for each model at the dataset's fixed "now". Same seed, same
bytes: the generator is deterministic, so CI can diff a regenerated dataset.

Formats (from Wingman/core.lua and wm_history.lua, 3.1.0):
  models.csv  "# Flight Counter 2 models: key,file,rxid,name,created,v1" then key,file,rxid,name,created,v1
  M<n>.csv    ts,date,kind,n,extra   kinds f (flight), u (undo), b (flights before), e (erase), id
  M<n>_wm.csv ts,flight,complete,dur,<10 metrics>,flags,limits,reason,ftSec,dropouts,status
              ts,shown | ts,adopt,m;m | ts,sensor,metric,name
  M<n>_t<k>.csv  #flight,ts,clock,names  then t,rpm,t1,t2,volt,vfr24,vfr9,rssi24,rssi9,thr,tel,eng
"""
import json
import os
import random
import shutil
import time
import calendar

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
NOW = calendar.timegm((2026, 12, 20, 18, 0, 0))     # every dataset's "now", UTC
DAY = 86400
HDR = "# Flight Counter 2 models: key,file,rxid,name,created,v1\n"
METRICS = ["t1max", "t2max", "spread", "runup", "ftRpm", "sag", "vfr24", "vfr9", "rssi24", "rssi9"]


def date(ts):
    return time.strftime("%Y-%m-%d", time.gmtime(ts))


class Model:
    def __init__(self, key, file, name, rxid="0|1", created=None, v1=""):
        self.key, self.file, self.name, self.rxid, self.v1 = key, file, name, rxid, v1
        self.created = created or "2024-03-01"
        self.rows = []          # counter log lines
        self.flights = []       # ts of counted flights, after undo/erase
        self.before = 0
        self.wm = []            # Wingman history lines
        self.traces = {}        # slot -> text
        self.expect_extra = {}

    def flight(self, ts):
        self.rows.append("%d,%s,f,1," % (ts, date(ts)))
        self.flights.append(ts)

    def undo(self, ts):
        undone = self.flights.pop()
        self.rows.append("%d,%s,u,-1,%s" % (ts, date(ts), date(undone)))

    def set_before(self, ts, n):
        self.rows.append("%d,%s,b,%d," % (ts, date(ts), n))
        self.before = n

    def erase(self, ts):
        self.rows.append("%d,%s,e,0," % (ts, date(ts)))
        self.flights, self.before = [], 0

    def expected(self):
        d = date(NOW)
        return {
            "key": self.key, "file": self.file, "name": self.name, "rxid": self.rxid,
            "lifetime": self.before + len(self.flights),
            "logged": len(self.flights),
            "before": self.before,
            "today": sum(1 for t in self.flights if date(t) == d),
            "month": sum(1 for t in self.flights if date(t)[:7] == d[:7]),
            "year": sum(1 for t in self.flights if date(t)[:4] == d[:4]),
            **self.expect_extra,
        }


def wm_flight_line(ts, dur, v, flags="", limits="", reason="kill", ft=40, drop=0, status=""):
    vals = []
    for k in METRICS:
        x = v.get(k)
        vals.append("" if x is None else (("%d" % x) if x == int(x) else ("%.2f" % x)))
    return ",".join(["%d" % ts, "flight", "1", "%d" % dur] + vals + [flags, limits, reason, "%d" % ft, "%d" % drop, status])


def gas_values(rng, base_t=280):
    t1 = base_t + rng.randint(-8, 8)
    t2 = base_t - 10 + rng.randint(-8, 8)
    return {"t1max": t1, "t2max": t2, "spread": abs(t1 - t2), "runup": 6200 + rng.randint(-60, 60),
            "ftRpm": 6700 + rng.randint(-60, 60), "sag": round(0.05 + rng.random() * 0.03, 2),
            "vfr24": 96 + rng.randint(-3, 3), "vfr9": 97 + rng.randint(-3, 2),
            "rssi24": -60 + rng.randint(-4, 4), "rssi9": -55 + rng.randint(-4, 4)}


def trace_text(rng, ts, minutes):
    names = "rpm=ENGINE RPM;t1=LEFT TEMP;t2=RIGHT TEMP;volt=RxBatt;vfr24=VFR 2.4G;vfr9=VFR 900M;rssi24=RSSI 2.4G;rssi9=RSSI 900M"
    out = ["#flight,%d,%.2f,%s" % (ts, 1000.0, names)]
    n = minutes * 30                                     # one row every 2 s
    for i in range(n):
        if i == 20:
            out.append("#counted,%d" % (ts + 40))
        out.append("%.2f,%d,%d,%d,%.2f,%d,%d,%d,%d,%d,1,1" % (
            1000 + i * 2, 6500 + rng.randint(-300, 300), 250 + rng.randint(0, 50), 240 + rng.randint(0, 50),
            7.8 - rng.random() * 0.2, 95 + rng.randint(-5, 4), 96 + rng.randint(-5, 3),
            -60 + rng.randint(-6, 6), -55 + rng.randint(-6, 6), rng.randint(-100, 100)))
    return "\n".join(out) + "\n"


def write(name, models, extra_files=None, notes="", index_text=None):
    root = os.path.join(OUT, name)
    data = os.path.join(root, "scripts", "FlightCountData")
    os.makedirs(data, exist_ok=True)
    if index_text is None:
        index_text = HDR + "".join("%s,%s,%s,%s,%s,%s\n" % (m.key, m.file, m.rxid, m.name, m.created, m.v1) for m in models)
    if index_text is not False:
        open(os.path.join(data, "models.csv"), "w", newline="\n").write(index_text)
    for m in models:
        open(os.path.join(data, m.key + ".csv"), "w", newline="\n").write("".join(r + "\n" for r in m.rows))
        if m.wm:
            open(os.path.join(data, m.key + "_wm.csv"), "w", newline="\n").write("".join(r + "\n" for r in m.wm))
        for slot, text in m.traces.items():
            open(os.path.join(data, "%s_t%d.csv" % (m.key, slot)), "w", newline="\n").write(text)
    for rel, text in (extra_files or {}).items():
        p = os.path.join(root, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w", newline="\n").write(text)
    exp = {"name": name, "now": NOW, "notes": notes, "models": [m.expected() for m in models]}
    json.dump(exp, open(os.path.join(root, "expected.json"), "w"), indent=1, sort_keys=True)
    return root


def spread_flights(m, rng, n, start, end):
    times = sorted(rng.randint(start, end) for _ in range(n))
    for t in times:
        m.flight(t)
    return times


# ---------------------------------------------------------------- datasets

def ds_fresh():
    root = os.path.join(OUT, "fresh")
    os.makedirs(os.path.join(root, "scripts"), exist_ok=True)
    json.dump({"name": "fresh", "now": NOW, "notes": "no FlightCountData folder at all",
               "models": [{"key": "M1", "file": "new plane.bin", "name": "New Plane", "rxid": "0|1",
                           "lifetime": 0, "logged": 0, "before": 0, "today": 0, "month": 0, "year": 0}]},
              open(os.path.join(root, "expected.json"), "w"), indent=1, sort_keys=True)


def ds_big_log(rng):
    m = Model("M1", "skywing 88.bin", "SKYWING 88", created="2023-12-01")
    m.set_before(calendar.timegm((2023, 12, 1, 12, 0, 0)), 250)
    times = spread_flights(m, rng, 1000, NOW - 3 * 365 * DAY, NOW - 2 * DAY)
    for k in range(3):                      # a few undos along the way
        m.undo(times[-1] + 60 + k)
        m.flight(times[-1] + 120 + k)
    m.flight(NOW - 3600)                    # two today
    m.flight(NOW - 1800)
    write("big_log", [m], notes="1000+ flights over 3 years, undo lines, flights before 250")


def ds_many_models(rng):
    models = []
    for i in range(1, 61):
        m = Model("M%d" % i, "plane %02d.bin" % i, "PLANE %02d" % i, rxid="%d|1" % (i % 7))
        spread_flights(m, rng, rng.randint(0, 40), NOW - 400 * DAY, NOW - DAY)
        models.append(m)
    models[10].name = models[11].name = "TWIN NAME"        # one name reused by two models
    models[20].erase(NOW - 10 * DAY)                       # one started over
    spread_flights(models[20], rng, 3, NOW - 9 * DAY, NOW - DAY)
    write("many_models", models, notes="60 models, a reused name, one erased and restarted")


def ds_broken_rows(rng):
    m = Model("M1", "extra 330.bin", "EXTRA 330")
    spread_flights(m, rng, 30, NOW - 60 * DAY, NOW - DAY)
    t = calendar.timegm((2026, 12, 17, 15, 0, 0))
    m.rows.append("%d.5,%s,f,1," % (t, date(t)))           # float timestamp (3.0 era)
    m.flights.append(t)
    m.rows.append("# a comment line")
    m.rows.append(",,,,")                                  # empty fields: ignored
    root = write("broken_rows", [m], notes="float timestamp, comment, empty row, last row without newline")
    p = os.path.join(root, "scripts", "FlightCountData", "M1.csv")
    text = open(p).read().rstrip("\n")                     # half-written last row: no newline
    open(p, "w", newline="\n").write(text)


def ds_foreign_folder():
    root = os.path.join(OUT, "foreign_folder")
    data = os.path.join(root, "scripts", "FlightCountData")
    os.makedirs(data, exist_ok=True)
    open(os.path.join(data, "models.csv"), "w").write("name,flights\nmy glider,12\n")
    json.dump({"name": "foreign_folder", "now": NOW,
               "notes": "models.csv without the family header. 3.1.0 has no header check (S-28 is new): "
                        "verify only records that the file is left byte-for-byte unchanged.",
               "models": [], "unchanged": ["scripts/FlightCountData/models.csv"]},
              open(os.path.join(root, "expected.json"), "w"), indent=1, sort_keys=True)


def ds_clock_chaos(rng):
    m = Model("M1", "slick 103.bin", "AJ SLICK 103")
    spread_flights(m, rng, 20, NOW - 30 * DAY, NOW - 2 * DAY)
    m.flight(calendar.timegm((2026, 1, 1, 0, 0, 5)))       # year boundary, out of order
    m.flight(calendar.timegm((2025, 12, 31, 23, 59, 50)))
    m.flight(calendar.timegm((2027, 6, 1, 12, 0, 0)))      # clock set ahead by mistake
    m.flight(NOW - 60)
    write("clock_chaos", [m], notes="flights out of date order, a year boundary, a future date")


def ds_v1_and_fc2(rng):
    a = Model("M1", "old timer.bin", "Old Timer", created="2025-05-01")
    a.rows.append("%d,%s,id,0,Old Timer|old timer.bin" % (calendar.timegm((2025, 5, 1, 9, 0, 0)), "2025-05-01"))
    spread_flights(a, rng, 12, NOW - 200 * DAY, NOW - DAY)
    b = Model("M2", "v1 plane.bin", "V1 Plane")      # not yet bound: 1.x total waits for the first boot
    write("v1_and_fc2", [a], extra_files={
        "scripts/FlightCount/Files/V1 Plane-Lifetime.txt": "240\n",
        "scripts/FlightCount/Files/V1 Plane-Preset.txt": "10\n",
        "scripts/FlightCount/Files/Old Timer-Lifetime.txt": "0\n",
    }, notes="a 2.x-era log with an id row; 1.x totals for a model 3.1.0 has not seen yet")
    exp_p = os.path.join(OUT, "v1_and_fc2", "expected.json")
    exp = json.load(open(exp_p))
    exp["models"].append({"key": "M2", "file": b.file, "name": b.name, "rxid": "0|1", "new": True,
                          "lifetime": 250, "logged": 0, "before": 250, "today": 0, "month": 0, "year": 0})
    json.dump(exp, open(exp_p, "w"), indent=1, sort_keys=True)


def wingman_history(m, rng, n_flights, start, end, base_t=280, hot_from=None):
    times = spread_flights(m, rng, n_flights, start, end)
    for i, t in enumerate(times):
        v = gas_values(rng, base_t if not (hot_from and i >= hot_from) else base_t + 40)
        flags = "t1max:red+" if hot_from and i == hot_from else ""
        m.wm.append(wm_flight_line(t + 5, rng.randint(300, 900), v, flags=flags))
        if flags:
            m.wm.append("%d,shown" % (t + 6))
        if hot_from and i == hot_from + 1:
            m.wm.append("%d,adopt,t1max" % (t + 6))
    return times


def ds_wm_seasons(rng):
    m = Model("M1", "skywing 88.bin", "SKYWING 88", created="2024-04-01")
    m.wm.append("%d,sensor,t1max,LEFT TEMP" % (NOW - 700 * DAY))
    times = wingman_history(m, rng, 400, NOW - 600 * DAY, NOW - DAY, hot_from=380)
    m.wm.append("%d,sensor,ftRpm,ENGINE RPM 2" % (times[390] + 30))      # a sensor change restarts ftRpm
    inc = wm_flight_line(NOW - 50 * DAY, 120, gas_values(rng), reason="boot")
    m.wm.append(inc.replace(",flight,1,", ",flight,0,", 1))            # incomplete flight, out of order
    m.wm.append("%d,flight,1,200,280,27" % (NOW - 3 * DAY))             # half-written row: skipped
    for slot in range(1, 6):
        m.traces[slot] = trace_text(rng, times[-slot], 65)               # five 65-minute traces
    m.expect_extra = {"wm_rows_min": 400}
    write("wm_seasons", [m], notes="400 tracked flights, adoptions, a sensor change, an incomplete and a "
                                   "half-written row, five 65-minute traces")


def ds_shaped_like_gihad(rng):
    gas = [Model("M1", "skywing 88.bin", "SKYWING 88", created="2024-04-01"),
           Model("M2", "aj slick 103.bin", "AJ SLICK 103", created="2025-03-10"),
           Model("M3", "carf extra 330.bin", "CARF EXTRA 330", created="2026-06-01")]
    for i, m in enumerate(gas):
        m.set_before(calendar.timegm((2024, 4, 1, 12, 0, 0)), [64, 0, 12][i])
        wingman_history(m, rng, [150, 60, 25][i], NOW - 300 * DAY, NOW - DAY - i * 3600)
    gas[0].flight(NOW - 7200)
    gas[0].wm.append(wm_flight_line(NOW - 7195, 397, gas_values(rng)))
    clone = Model("M5", "carf extra 330 copy.bin", "CARF EXTRA 330")    # archived clone at zero
    counters = [Model("M6", "trainer.bin", "TRAINER"), Model("M7", "foamie.bin", "FOAMIE")]
    for m in counters:
        spread_flights(m, rng, 30, NOW - 200 * DAY, NOW - DAY)
    diag = "".join("%d,%s,boot,v3.1.0 M1 life=%d\n" % (NOW - k * DAY, date(NOW - k * DAY), 200 + k) for k in range(20, 0, -1))
    write("shaped_like_gihad", gas + [clone] + counters,
          extra_files={"scripts/FlightCountData/diag.csv": diag},
          notes="made-up values in the shape of a real 3.1.0 radio: 3 gas planes with history, an archived "
                "clone, 2 counter-only models, diag rows")


def ds_report_worst(rng):
    """Drill 2's worst case (PM gate 0), as the app itself writes it: the last flight has a limit
    reached, a red and two yellow steps, Learning, Not enough data and No data; two cylinders,
    a 4-digit lifetime, the longest model name. For the Report home and the Live screen on firmware."""
    m = Model("M1", "carf extra 330 sc 2.bin", "CARF EXTRA 330 SC 2", created="2024-04-01")
    m.set_before(calendar.timegm((2024, 4, 1, 12, 0, 0)), 1140)
    times = wingman_history(m, rng, 39, NOW - 200 * DAY, NOW - 2 * DAY)
    last = NOW - 7200
    m.flight(last)
    v = gas_values(rng)
    v.update({"t1max": 395, "t2max": 301, "spread": 40, "rssi24": -72, "rssi9": None, "sag": 0.31})
    status = ";".join([
        "t1max:red:Limit reached", "t2max:yellow:Up 21", "spread:yellow:Up 18", "runup:green:Normal",
        "ftRpm:grey:Not enough data", "sag:grey:Learning 3 of 5", "vfr24:green:Normal", "vfr9:green:Normal",
        "rssi24:red:Down 12", "rssi9:yellow:No data"])
    m.wm.append(wm_flight_line(last + 5, 452, v, flags="t2max:yellow+;spread:yellow+;rssi24:red-",
                               limits="T", ft=6, status=status))
    m.expect_extra = {"wm_rows_min": 40}
    # Wingman 3.1.0 replays scripts/Wingman/replay.csv in the simulator only (wm_host loadReplay):
    # live values for the Live screen, the left cylinder over the 375°F limit and the receiver under 7.2 V
    head = "Date,Time,Throttle,ENGINE RPM(r/m),LEFT TEMP(°F),RIGHT TEMP(°F),RxBatt(V),VFR 2.4G(%),VFR 900M(%),RSSI 2.4G(dB),RSSI 900M(dB),SF"
    rows = [head] + ["2026-12-20,16:00:%02d,300,%d,%d,%d,%.2f,%d,%d,%d,%d,0" % (
        i % 60, 6650 + rng.randint(-40, 40), 388 + (i % 7), 298 + (i % 5), 7.05 - (i % 3) * 0.02,
        95 + (i % 3), 96, -61 + (i % 4), -56 + (i % 3)) for i in range(900)]
    write("report_worst", [m], extra_files={"replay/replay.csv": "\n".join(rows) + "\n"}, notes="drill 2 worst case: limit reached, red and yellow steps, Learning, "
                                    "Not enough data, No data; lifetime 1180")


def main():
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    rng = random.Random(20261221)
    ds_fresh()
    ds_big_log(rng)
    ds_many_models(rng)
    ds_broken_rows(rng)
    ds_foreign_folder()
    ds_clock_chaos(rng)
    ds_v1_and_fc2(rng)
    ds_wm_seasons(rng)
    ds_shaped_like_gihad(rng)
    ds_report_worst(random.Random(20261222))
    names = sorted(os.listdir(OUT))
    print("generated %d datasets in %s: %s" % (len(names), os.path.relpath(OUT), ", ".join(names)))


if __name__ == "__main__":
    main()
