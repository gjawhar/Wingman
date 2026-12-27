"""Spec 1.1 kit checks C13-C15 (QA, 2026-12-21). Plane setups: M<n>_setups.csv and
`<ts>,fsetup,<id>` rows after flight rows (FLIGHTCOUNTDATA_SPEC.md section 7a).

Data: the shaped_like_gihad dataset (made-up) as written by 3.1.0 (spec 1.0), and the same
card with setups added the way spec 1.1 says (qa/sim/seed_setups.py). Readers: Wingman 3.1.0
as released (Wingman/wm_history.lua) and this repo's built Wingman (dist/Wingman).

    python3 qa/datasets/gen.py && python3 tools/build.py wingman && python3 qa/contract/spec11.py
"""
import os
import shutil
import subprocess
import sys
import tempfile

import lupa.lua54 as lupa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "qa", "datasets", "out", "shaped_like_gihad", "scripts", "FlightCountData")
if not os.path.isdir(SRC):
    sys.exit("run python3 qa/datasets/gen.py first")
tmp = tempfile.mkdtemp()
V11 = os.path.join(tmp, "FlightCountData")
shutil.copytree(SRC, V11)
subprocess.run([sys.executable, os.path.join(ROOT, "qa", "sim", "seed_setups.py"), V11], check=True, capture_output=True)

fails = []
def check(label, ok, detail=""):
    print(("OK   " if ok else "FAIL ") + label + ("" if ok else " -- " + str(detail)))
    if not ok:
        fails.append(label)

def read(d, f):
    p = os.path.join(d, f)
    return open(p).read() if os.path.exists(p) else None

ENGINES = {"DA-35", "DA-50", "DA-60", "DA-70", "DA-85", "DA-100L", "DA-120", "DA-150L", "DA-170", "DA-200L",
           "DA-215", "DLE-20", "DLE-35RA", "DLE-40", "DLE-55RA", "DLE-60", "DLE-65", "DLE-111", "DLE-120",
           "DLE-130", "DLE-170", "DLE-222", "GP-38", "GP-61", "GP-76", "GP-123"}

# C13: the 1.1 card passes the 7a rules
for name in sorted(os.listdir(V11)):
    if name.endswith("_wm.csv"):
        key = name[:-7]
        lines = read(V11, name).splitlines()
        flights = [l for l in lines if l.split(",")[1:2] == ["flight"]]
        check("C13 %s: every flight row has exactly 20 fields" % key, all(len(l.split(",")) == 20 for l in flights))
        ids = set()
        su = read(V11, key + "_setups.csv")
        if su:
            prev = 0
            for row in su.splitlines():
                f = row.split(",")
                ok = len(f) == 7 and f[1] == "setup" and f[2].isdigit() and int(f[2]) > prev
                check("C13 %s setups row well formed, ids rising: %s" % (key, row[:40]), ok, row)
                check("C13 %s engine has no comma or newline: %s" % (key, f[3]), len(f) == 7, row)
                prev = int(f[2]) if f[2].isdigit() else prev
                ids.add(int(f[2]) if f[2].isdigit() else -1)
        fs = [l for l in lines if l.split(",")[1:2] == ["fsetup"]]
        ts_flight = {l.split(",")[0] for l in flights}
        check("C13 %s: every fsetup row follows a flight with its ts" % key, all(l.split(",")[0] in ts_flight for l in fs))
        check("C13 %s: every fsetup id has a setups row" % key, all(int(l.split(",")[2]) in ids for l in fs if l.split(",")[2]))

def wm31_flights(content):
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    return lua.execute('''local content, root = ...
local H = dofile(root .. "/Wingman/wm_history.lua")
H.load(content)
local n, newest = 0, 0
for _, r in ipairs(H.rows()) do if r.kind == "flight" then n = n + 1; newest = math.max(newest, r.ts) end end
return n, newest''', content, ROOT)

def wm4_rows(content):
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    return lua.execute('''local content, dir = ...
local M = { app = { id = "wingman", name = "Wingman", version = "4.0.0" } }
assert(loadfile(dir .. "/wm_history.lua"))()(M)
local H = M.wmh
H.load(content)
local n, withSetup, last = 0, 0, nil
for _, r in ipairs(H.rows()) do
  if r.kind == "flight" then n = n + 1; if r.setup then withSetup = withSetup + 1 end; last = r end
end
return n, withSetup, last and last.setup''', content, os.path.join(ROOT, "dist", "Wingman"))

# C14: 1.0 data (no setups file, no fsetup rows) reads as "No setup recorded" in Wingman 4
for key in ("M1", "M2", "M3"):
    n, with_setup, last = wm4_rows(read(SRC, key + "_wm.csv"))
    check("C14 %s 1.0 data: Wingman 4 loads %d flights, none with a setup" % (key, n), n > 0 and with_setup == 0, (n, with_setup))
    # Wingman 4.6.0 no longer uses setups: it must read past the fsetup rows and keep every flight
    n0 = n
    n, with_setup, last = wm4_rows(read(V11, key + "_wm.csv"))
    check("C14 %s 1.1 data: Wingman 4.6 reads past the setup rows, every flight kept" % key, n == n0 and with_setup == 0, (n0, n, with_setup, last))
# a 1.0 writer's flight row appended to a 1.1 file (no fsetup row) reads as No setup recorded
c = read(V11, "M1_wm.csv") + "1797900000,flight,1,400,280,270,10,6200,6700,0.06,96,96,-60,-55,,,kill,40,0,\n"
n, with_setup, last = wm4_rows(c)
check("C14 a 1.0 writer's row in a 1.1 file reads as No setup recorded", last is None, last)

# C15: older readers on 1.1 data. Flight Count 4.0.0 never reads Wingman files and 1.1 doesn't
# touch M<n>.csv or models.csv, so its totals can't change; Wingman 3.1.0 must still see the flights.
for f in sorted(os.listdir(SRC)):
    if not f.endswith("_wm.csv"):
        check("C15 %s unchanged by 1.1 (Flight Count 4.0.0's totals)" % f, read(SRC, f) == read(V11, f))
for key in ("M1", "M2", "M3"):
    n10, newest10 = wm31_flights(read(SRC, key + "_wm.csv"))
    n11, newest11 = wm31_flights(read(V11, key + "_wm.csv"))
    check("C15 %s: Wingman 3.1.0 sees the newest flight in 1.1 data" % key, newest11 == newest10, (newest10, newest11))
    check("C15 %s: Wingman 3.1.0 keeps at least 10 flights for change tracking (1.0: %d, 1.1: %d)" % (key, n10, n11),
          n11 >= min(10, n10), (n10, n11))
    if n11 < n10:
        print("KNOWN %s: 3.1.0 keeps %d of its usual %d flights on 1.1 data (fsetup lines use half its 160-line tail)" % (key, n11, n10))

shutil.rmtree(tmp)
print("\n%d failed" % len(fails))
sys.exit(1 if fails else 0)
