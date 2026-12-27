"""Wingman 4.x against BEST_PRACTICES 4f on worst-case data (QA, 2026-12-22).

The smoke test measures on its own small history. This runs the built widget on the
generated datasets the way a pilot's radio does: stored settings, power-up, 400 boot
ticks, idle, a whole flight with Live on, then the Report and a detail page at full
screen (800x480) and the standard slot (784x294). Every Lua instruction is counted;
lcd draw calls are C functions (one instruction each), as on the radio.
Driver: qa/budget/weigh_body.lua (from build's weigh kit, 2026-12-22).

    python3 qa/datasets/gen.py && python3 tools/build.py wingman && python3 qa/budget/wm_4f.py

Fails above 4f: create 3k; any wakeup 10k (boot, flight, idle); idle wakeups 5k on
average (steady); paint 10k. Memory (Gihad approved 2026-12-22, measured on Wingman):
held after power-up and peak in a flight, KB, per dataset (MEM_LIMITS below).
"""
import json
import os
import sys

import lupa.lua54 as lupa   # the radio runs Lua 5.4

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DIST = os.path.join(ROOT, "dist", "Wingman")
OUT = os.path.join(ROOT, "qa", "datasets", "out")
for need, how in ((DIST, "python3 tools/build.py wingman"), (OUT, "python3 qa/datasets/gen.py")):
    if not os.path.isdir(need):
        sys.exit("run %s first" % how)

src = open(os.path.join(ROOT, "harness", "wm_smoke.lua"), encoding="utf-8").read()
PRELUDE = src[:src.index("-- ---------------------------------------------------------------- load the widget")]
BODY = open(os.path.join(ROOT, "qa", "budget", "weigh_body.lua"), encoding="utf-8").read()


def dataset(name):
    d = os.path.join(OUT, name, "scripts", "FlightCountData")
    return {f: open(os.path.join(d, f), encoding="utf-8").read() for f in os.listdir(d)}


def big():
    """big_log's 1,000-flight counter log plus a 599-row Wingman history (4.0 trims at 600)."""
    files = dataset("big_log")
    base = dataset("shaped_like_gihad")["M1_wm.csv"].strip().split("\n")
    base = [l for l in base if l.split(",")[1:2] == ["flight"]]
    rows, t0 = [], 1735000000
    for i in range(599):
        r = base[i % len(base)].split(",")
        r[0] = str(t0 + i * 43200)
        rows.append(",".join(r))
    files["M1_wm.csv"] = "\n".join(rows) + "\n"
    return files


def run(data, split):
    os.chdir(DIST)
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    lua.execute("DIST_MODE = true WEIGH_DATA = {} WEIGH_ON = true SPLIT_ON = %s" % ("true" if split else "false"))
    g = lua.globals()
    for k, v in data.items():
        g.WEIGH_DATA[k] = v
    return json.loads(lua.execute(PRELUDE + "\n" + BODY))


LIMITS = [  # (result key, limit, what)
    ("create", 3000, "create"),
    ("boot_heavy", 10000, "heaviest wakeup in the first 20 s after power-up"),
    ("idle_max", 10000, "heaviest idle wakeup"),
    ("idle_avg", 5000, "idle wakeup on average (steady)"),
    ("flight_max", 10000, "heaviest wakeup in flight"),
    ("paint_boot_fs", 10000, "first full-screen paint"),
    ("paint_boot_std", 10000, "first standard-slot paint"),
    ("paint_warm", 10000, "Start paint with the engine running (4.2; Warm-up in 4.1), both full-page sizes"),
    ("paint_live_fs", 10000, "in-flight paint, full screen (4.1: the Flight phase)"),
    ("paint_live_std", 10000, "in-flight paint, standard slot"),
    ("paint_report_fs", 10000, "Report paint, full screen"),
    ("paint_report_std", 10000, "Report paint, standard slot"),
    ("paint_detail_fs", 10000, "detail page paint, full screen"),
]
# Wingman memory limits, KB (Gihad 2026-12-22: about 10% above 4.0.0's 580/1,304 and 676/1,561).
# (held after boot, peak in a flight). report_worst has a small history; it is held to the Gihad-shaped figures.
MEM_LIMITS = {"shaped_like_gihad": (650, 1450), "report_worst": (650, 1450),
              "big (1,000 flights, 599-row history)": (750, 1750)}   # peak 1,750: Gihad 2026-12-24 (4.2.0)
SETS = {"shaped_like_gihad": dataset("shaped_like_gihad"), "report_worst": dataset("report_worst"),
        "big (1,000 flights, 599-row history)": big()}
fails = 0
for name, split in [(n, s) for n in SETS for s in (False, True)]:    # 4.4.0: both Flight layouts
    r = run(SETS[name], split)
    print("== %s, Flight screen: %s" % (name, "split" if split else "big timer"))
    if r.get("split_seen") != ("true" if split else "false"):
        fails += 1
        print("FAIL the chosen Flight layout was not the one painted (split seen: %s)" % r.get("split_seen"))
    for key, limit, what in LIMITS:
        v = int(r.get(key, 0))
        ok = v <= limit
        fails += 0 if ok else 1
        print("%s %-52s %7d  (limit %d)" % ("OK  " if ok else "FAIL", what, v, limit))
    ok = r.get("view_after") == "report" and r.get("view_detail") == "detail"
    fails += 0 if ok else 1
    print("%s %-52s %s / %s" % ("OK  " if ok else "FAIL", "the flight reached the Report, then the detail page", r.get("view_after"), r.get("view_detail")))
    vok = str(r.get("view_compare", "")).startswith("compare built=true") and r.get("view_after_compare") != "compare"
    print("%s %-52s %s / %s" % ("OK  " if vok else "FAIL", "settings opened, Compare built, then left", r.get("view_compare"), r.get("view_after_compare")))
    fails += 0 if vok else 1
    held_lim, peak_lim = MEM_LIMITS[name]
    for key, lim, what in (("held_kb", held_lim, "memory held after power-up (KB)"),
                           ("held_visited_kb", held_lim, "memory held after settings + Compare (KB)"),
                           ("flight_peak_kb", peak_lim, "memory peak in a flight, after them (KB)")):
        v = int(r.get(key, 0))
        ok = v <= lim
        fails += 0 if ok else 1
        print("%s %-52s %7d  (limit %d)" % ("OK  " if ok else "FAIL", what, v, lim))
    print("     memory KB: registered %.0f, held after boot %.0f, after flight %.0f, peak boot %.0f, peak flight %.0f"
          % tuple(r.get(k, 0) for k in ("reg_kb", "held_kb", "after_kb", "boot_peak_kb", "flight_peak_kb")))
print("\n%d failed" % fails)
sys.exit(1 if fails else 0)
