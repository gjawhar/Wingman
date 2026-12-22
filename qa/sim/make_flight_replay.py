"""A whole made-up gas flight for Wingman's simulator-only replay (QA, 2026-12-21).

    python3 qa/sim/make_flight_replay.py OUT.csv [seconds]

Wingman reads scripts/Wingman/replay.csv in the simulator only, one row every 0.27 s,
airborne and counted from the first second. This file is a flight shaped like Gihad's
GP76 planes (made-up numbers, no real data): cruise, full-throttle bursts of 15-20 s,
temperatures climbing, receiver sag at full throttle, a low-throttle descent, then the
kill switch (SF) and the engine stopping, so the flight closes and the Report is written.
Used by run_sim.sh's in-flight phase (WM_FLIGHT=1) to run every sampling tick on real
firmware for the whole flight.
"""
import random
import sys

out = sys.argv[1]
secs = int(sys.argv[2]) if len(sys.argv) > 2 else 360
rng = random.Random(7)
STEP = 0.27
head = ("Date,Time,Throttle,ENGINE RPM(r/m),LEFT TEMP(°F),RIGHT TEMP(°F),RxBatt(V),"
        "VFR 2.4G(%),VFR 900M(%),RSSI 2.4G(dB),RSSI 900M(dB),SF")
rows = [head]
n = int(secs / STEP)
for i in range(n):
    t = i * STEP
    left = secs - t
    burst = (40 <= t < 60) or (t >= 60 and (t % 60) < 15 and left > 60)
    if left < 8:                       # kill switch, engine stopped
        thr, rpm, sf = -1024, 0, 1
    elif left < 45:                    # descent and landing at idle
        thr, rpm, sf = -900, 2200 + rng.randint(-60, 60), 0
    elif burst:
        thr, rpm, sf = 1024, 6750 + rng.randint(-50, 50), 0
    else:
        thr, rpm, sf = 300, 5400 + rng.randint(-80, 80), 0
    warm = min(1.0, t / 200.0)
    t1 = int(250 + 70 * warm + (12 if burst else 0) + rng.randint(-2, 2))
    t2 = int(245 + 62 * warm + (10 if burst else 0) + rng.randint(-2, 2))
    volt = 7.40 - (0.08 if burst else 0.02) + rng.randint(-1, 1) * 0.01
    hh, mm, ss = 16, int(t // 60), int(t % 60)
    rows.append("2026-12-20,%02d:%02d:%02d,%d,%d,%d,%d,%.2f,%d,%d,%d,%d,%d" % (
        hh, mm, ss, thr, rpm, t1, t2, volt, 95 + rng.randint(0, 3), 96 + rng.randint(0, 2),
        -60 + rng.randint(-3, 3), -55 + rng.randint(-3, 3), sf))
open(out, "w").write("\n".join(rows) + "\n")
print("%s: %d rows, %d s" % (out, n, secs))
