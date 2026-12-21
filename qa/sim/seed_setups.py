"""Seeds plane setups (spec 1.1, section 7a) into a simulator card's FlightCountData (QA).

    python3 qa/sim/seed_setups.py <FlightCountData dir>

Made-up data so the Compare screen (W-24) has sides to show on real firmware:
M1 two setups (GP-76 24x10, then the same with the note "New carb" for its last 10
flights), M2 GP-123 26x10, M3 GP-76 24x10 (the "CARF EXTRA 330" box). Every flight row
gets its `<ts>,fsetup,<id>` row straight after it; flight rows stay at 20 fields.
"""
import os
import sys

d = sys.argv[1]
PLAN = {"M1": [(1, "GP-76", "24", "10", ""), (2, "GP-76", "24", "10", "New carb")],
        "M2": [(1, "GP-123", "26", "10", "")],
        "M3": [(1, "GP-76", "24", "10", "")]}
for key, setups in PLAN.items():
    wm = os.path.join(d, key + "_wm.csv")
    if not os.path.exists(wm):
        continue
    lines = open(wm).read().splitlines()
    flights = [l for l in lines if l.split(",")[1:2] == ["flight"]]
    split = max(0, len(flights) - 10) if len(setups) > 1 else len(flights)
    out, seen = [], 0
    for l in lines:
        out.append(l)
        f = l.split(",")
        if f[1:2] == ["flight"]:
            assert len(f) == 20, "flight rows must stay at 20 fields"
            out.append("%s,fsetup,%d" % (f[0], setups[-1][0] if seen >= split else setups[0][0]))
            seen += 1
    open(wm, "w").write("\n".join(out) + "\n")
    first = int(flights[0].split(",")[0]) if flights else 1766000000
    rows = ["%d,setup,%d,%s,%s,%s,%s" % (first - 3600 + i, sid, eng, dia, pitch, note)
            for i, (sid, eng, dia, pitch, note) in enumerate(setups)]
    if len(setups) > 1 and flights:
        rows[-1] = rows[-1].replace(str(first - 3600 + 1), str(int(flights[split].split(",")[0]) - 60), 1)
    open(os.path.join(d, key + "_setups.csv"), "w").write("\n".join(rows) + "\n")
    print("%s: %d flights, setups %s" % (key, len(flights), [s[0] for s in setups]))
