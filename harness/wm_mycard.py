"""Real card data and real flight logs through two builds of Wingman, side by side.

    python3 harness/wm_mycard.py --data <FlightCountData folder> --old <dist/Wingman of the installed version>
        [--log <Ethos log.csv> --model <M1> --ign SF [--ign-off-when high|low] [--trigger LSW4] [--delay 180]] ...

The files are only read; everything runs in memory. The data is private: nothing of it is
written, and the output must not go into the repository.
1. Every plane on the card: the Report of both builds (values, usual range, status), the
   flight counts, errors, the heaviest wakeup and paint of the new build, rows lost.
2. With --log: the flight is flown again on that plane with both builds, one power cycle,
   and the flight rows they write are compared. Without --trigger the count switch goes on at
   the first 10 s of RPM over 4,000 and off with the ignition.
"""
import argparse
import csv
import os
import re
import sys

os.environ["TZ"] = "UTC"
import lupa.lua54 as lupa

HERE = os.path.dirname(os.path.abspath(__file__))
ap = argparse.ArgumentParser()
ap.add_argument("--data", required=True)
ap.add_argument("--old", required=True)
ap.add_argument("--new", default=os.path.join(os.path.dirname(HERE), "dist", "Wingman"))
ap.add_argument("--log")
ap.add_argument("--model")
ap.add_argument("--ign", default="SF")
ap.add_argument("--ign-off-when", default="high", choices=("high", "low"))
ap.add_argument("--trigger")
ap.add_argument("--delay", type=int, default=180)
ap.add_argument("--start", type=float, default=100.0, help="clock at power-up, the same for both builds; try fractions of a second")
a = ap.parse_args()

lib = open(os.path.join(HERE, "wm_life.lua"), encoding="utf-8").read()
lib = lib[:lib.index("local DAY = 86400")]
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.DIST = ""
lua.execute(lib)
lua.execute(r"""
ROOTS = { old = OLDDIR, new = NEWDIR }
function resetCard(name, path, id1, id2)
  SLOTS, TIMERS, NOREAD, NOWRITE = {}, {}, {}, {}
  SW.trigger, SW.kill, TEL = false, true, false
  VAL.rpm, VAL.thr = 0, -1024
  for p in pairs(FS) do FS[p] = nil end
  MODEL = { name = name, path = path }
  model.id = function() return { id1, id2 } end
  FS["/models/" .. path] = "x"
end
function powerUp(ver, delay)
  boot(ver) MAXW, MAXP, COUNT = 0, 0, true
  create() run(12)
  if not SLOTS[MODEL.path] then setup({ delay = delay, timer = 1 }) save() end
  if M().wmph then M().wmph.P.phase = "report" end
  run(2) paint()
  return err()
end
function reportRows()
  if M().wmph then M().wmph.P.phase = "report" end
  run(1) paint()
  local o, rep = {}, M().wm.report()
  for _, r in ipairs(rep and rep.rows or {}) do
    local t = { tostring(r.label) }
    for _, k in ipairs({ "value", "usual", "status", "statusText", "word" }) do if type(r[k]) == "string" or type(r[k]) == "number" then t[#t + 1] = tostring(r[k]) end end
    o[#o + 1] = table.concat(t, " | ")
  end
  return table.concat(o, "\n"), M().core.lifetime(), M().core.S.key
end
""".replace("OLDDIR", lua.eval("function(s) return string.format('%q', s) end")(os.path.join(os.path.abspath(a.old), "")))
     .replace("NEWDIR", lua.eval("function(s) return string.format('%q', s) end")(os.path.join(os.path.abspath(a.new), ""))))
files = {f: open(os.path.join(a.data, f), encoding="utf-8", errors="replace").read()
         for f in os.listdir(a.data) if f.endswith(".csv")}
D = "SCRIPTS:/FlightCountData/"
bad = 0
latest = max([int(x) for f in files.values() for x in re.findall(r"^(1[789]\d{8}),", f, re.M)] or [1790000000])


def check(ok, what, more=""):
    global bad
    bad += 0 if ok else 1
    print(("OK   " if ok else "FAIL ") + what + (" -- " + str(more) if more and not ok else ""))


def norm(text):
    return text.replace("Limit reached", "Alarm").replace("Voltage drop", "Voltage sag")


def card(m):
    ids = [int(x) if x.isdigit() else 0 for x in (m[2].split("|") + ["0", "0"])[:2]]
    g.resetCard(m[3], m[1], *ids)
    for f, t in files.items():
        g.FS[D + f] = t
    g.BASE = latest + 3600
    g.clock = a.start                  # both builds start at the same moment, or whole seconds fall differently


def rows(k):
    return [l for l in (g.FS[D + k + "_wm.csv"] or "").splitlines() if l]


models = [l.split(",") for l in files.get("models.csv", "").splitlines() if l and not l.startswith("#")]
print("%d planes on the card" % len(models))
for m in models:
    k = m[0]
    if a.model and k != a.model:
        continue
    print("== %s: %d history rows" % (k, len(rows(k)) or len(files.get(k + "_wm.csv", "").splitlines())))
    card(m)
    e1 = g.powerUp("old", a.delay)
    r_old, life_old, key_old = g.reportRows()
    before = rows(k)
    e2 = g.powerUp("new", a.delay)                         # the upgrade: same card, the settings the old one stored
    r_new, life_new, key_new = g.reportRows()
    check(not e1 and not e2, k + ": no error on screen", "%s / %s" % (e1, e2))
    check(key_new == key_old == k, k + ": the plane is recognized", "%s %s" % (key_old, key_new))
    check(life_old == life_new, k + ": same number of flights", "%s %s" % (life_old, life_new))
    A, B = norm(r_old).splitlines(), norm(r_new).splitlines()
    check(A == B, k + ": same values, usual ranges and status in the Report (%d rows)" % len(B),
          "\n  " + "\n  ".join("%s   ->   %s" % (x, y) for x, y in zip(A, B) if x != y) + ("" if len(A) == len(B) else "\n  rows %d %d" % (len(A), len(B))))
    lost = [l for l in before if l not in rows(k)]
    check(not lost, k + ": no history row lost", len(lost))
    check(g.MAXW < 10000 and g.MAXP < 10000, k + ": wakeups and paints under 10k (%d, %d)" % (g.MAXW, g.MAXP), "over")

if a.log:
    m = [x for x in models if x[0] == a.model][0]
    raw = list(csv.reader(open(a.log, encoding="utf-8", errors="replace")))
    head = [h.strip() for h in raw[0]]

    def col(*names):                      # a name can stand twice (a renamed sensor): the filled one
        for n in names:
            hits = [i for i, h in enumerate(head) if h.split("(")[0].strip().upper() == n.upper()]
            if hits:
                return max(hits, key=lambda i: sum(1 for r in raw[1:] if len(r) > i and r[i].strip()))
        return None
    C = {"rpm": col("ENGINE RPM", "AES RPM 1", "RPM SENSOR"), "t1": col("LEFT TEMP"), "t2": col("RIGHT TEMP"), "volt": col("RxBatt"), "vfr24": col("VFR 2.4G"),
         "vfr9": col("VFR 900M"), "rssi24": col("RSSI 2.4G"), "rssi9": col("RSSI 900M"), "thr": col("Throttle", "Thr")}
    ci, ct = col(a.ign), col(a.trigger) if a.trigger else None
    print("log columns found: " + ", ".join(k for k, v in C.items() if v is not None) + "; missing: " + (", ".join(k for k, v in C.items() if v is None) or "none"))
    if ci is None or (a.trigger and ct is None):
        sys.exit("no such column; the log has: " + ", ".join(head))

    def num(r, i):
        try:
            return float(r[i])
        except (ValueError, IndexError, TypeError):
            return None

    def secs(r):
        h, mi, s = r[1].split(":")
        return int(h) * 3600 + int(mi) * 60 + float(s)
    data = [r for r in raw[1:] if len(r) >= len(head) - 1 and re.match(r"\d+:\d+:\d+", r[1])]
    out = {}
    for ver in ("old", "new"):
        card(m)
        g.TEL = False
        err = g.powerUp(ver, a.delay)
        g.COUNT = True
        g.MAXW = g.MAXP = 0
        n0, life0, since, trig, prev, n = len(rows(m[0])), g.M().core.lifetime(), None, False, secs(data[0]) - 0.27, 0
        same = 0
        phases, peaks = [], []
        for r in data:
            t = secs(r)
            for key, i in C.items():
                if i is not None:
                    v = num(r, i)
                    if v is not None or key != "thr":
                        g.VAL[key] = v
            g.TEL = g.VAL["volt"] is not None or g.VAL["rpm"] is not None
            iv = num(r, ci) or 0
            off = iv > 0 if a.ign_off_when == "high" else iv <= 0
            g.SW.kill = off
            if ct is not None:
                trig = (num(r, ct) or 0) > 0
            else:
                since = (since or t) if (g.VAL["rpm"] or 0) > 4000 else None
                if since is not None and t - since >= 10:
                    trig = True
                if off:
                    trig = False
            g.SW.trigger = trig
            dt = t - prev if 0 < t - prev < 30 else 0.27          # whole-second logs: the rows share the second
            prev = t
            for _ in range(max(1, min(200, round(dt / 0.09)))):
                m0 = g.MAXW
                g.tick(0.09)
                if g.MAXW > m0 and g.MAXW > 9000:
                    peaks.append((ver, n, phases[-1] if phases else "", g.SW.trigger, g.SW.kill, g.MAXW))
            n += 1
            if n % 12 == 0:
                g.paint()
                err = err or g.err()
            ph = g.M().wmph and g.M().wmph.phase()
            if ph and (not phases or phases[-1] != ph):
                phases.append(ph)
        g.SW.trigger = False
        g.run(20)
        g.paint()
        got = rows(m[0])[n0:]
        out[ver] = [l for l in got if ",flight," in l]
        check(not err, ver + ": no error on screen", err)
        print("%s: %d flight rows, %d counted, pages %s, heaviest wakeup %d, paint %d" % (ver, len(out[ver]), g.M().core.lifetime() - life0, " > ".join(phases), g.MAXW, g.MAXP))
        if peaks:
            print("  over 9k at (row, page, count switch, ignition off): %s" % peaks[-3:])
        if ver == "new":
            check(g.MAXW < 10000 and g.MAXP < 10000, "new: wakeups and paints under 10k in the flight")
    # the row starts with the time of the count: whole seconds of a clock the two runs don't share
    x, y = [norm(l).split(",", 1)[1] for l in out["old"]], [norm(l).split(",", 1)[1] for l in out["new"]]
    check(x == y and len(y) > 0, "both builds write the same flight", "\n  old %s\n  new %s" % ("\n      ".join(x), "\n      ".join(y)))
print("\nwm_mycard: %d failed" % bad)
sys.exit(1 if bad else 0)
