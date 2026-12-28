#!/usr/bin/env bash
# Upgrade on real firmware (QA, 2026-12-23): the Wingman build on Gihad's radio (FROM) with
# saved settings and flights, then this build dropped over it, as an install does.
#   qa/sim/run_sim_upgrade.sh <ethos-tools dir> <radio> <from dist> <to dist> [dataset]
# 1. FROM installed on a card seeded with a flight history (+ setups); widget placed full screen.
# 2. Settings opened and closed through the real form, so FROM writes its widget storage.
# 3. scripts/Wingman replaced by TO; reload all; the same model.
# Red on: a Lua error or instruction-limit line after the swap, data files changed by the
# swap (M<n>.csv, models.csv, setups), or the settings form not reachable / showing an error.
set -u
ET="${1:?ethos-tools}"; RADIO="${2:-X20RS}"; FROM="${3:?from dist}"; TO="${4:?to dist}"
DATA="${5:-qa/datasets/out/shaped_like_gihad}"
RUN="node $ET/simulation/run_wasm.js"
# Pinned firmware (QA 2026-12-24): run_wasm takes the NEWEST release by default, and 26.2.2
# arriving mid-cycle looked like an app fault. ETHOS_RELEASE= (empty) runs the newest.
REL="${ETHOS_RELEASE-26.2.1}"; [ "$REL" = newest ] && REL=""; RELARG=""; [ -n "$REL" ] && RELARG="--release $REL"
OUT="qa-sim-out/up-$RADIO"; ST="qa-sim-radio/up-$RADIO"; PORT=8767
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/macros" "$ST/documents"
cp -r "$FROM" "$ST/scripts/Wingman"
# the old version saves values that are nobody's default (a QA-only change to its defaults), so
# the new one can only have them from the widget's storage, read in the right order (4.6.0)
if [ -f "$ST/scripts/Wingman/app.lua" ]; then OLD31=""; else OLD31=1; fi      # 3.1.0, the last public release before 4.6.0
if [ -n "$OLD31" ]; then
  # its assistant is off until switched on, and it has no timer and no tank size
  sed -i 's/return { on = false, kill = nil, live = nil, tempLimit = nil, voltLimit = 72,/return { on = true, kill = nil, live = nil, tempLimit = nil, voltLimit = 74,/' "$ST/scripts/Wingman/wm_host.lua"
  grep -q 'on = true, kill = nil, live = nil, tempLimit = nil, voltLimit = 74' "$ST/scripts/Wingman/wm_host.lua" || { echo "::error title=upgrade::fixture not set"; exit 1; }
else
  sed -i 's/voltLimit = 72,/voltLimit = 74,/; s/timer = 0, fuel = nil, tank = 0,/timer = 1, fuel = nil, tank = 500,/' "$ST/scripts/Wingman/wm_host.lua"
  grep -q 'voltLimit = 74' "$ST/scripts/Wingman/wm_host.lua" && grep -q 'timer = 1, fuel = nil, tank = 500' "$ST/scripts/Wingman/wm_host.lua" || { echo "::error title=upgrade::fixture not set"; exit 1; }
fi
cp qa/sim/macros/*.lua "$ST/macros/"
cp -r "$DATA/scripts/FlightCountData" "$ST/scripts/"
python3 - "$ST/scripts/FlightCountData/models.csv" <<'PY'
import sys
p = sys.argv[1]; out = []
for l in open(p).read().splitlines():
    f = l.split(",")
    if f[0] == "M1": f[1], f[2] = "model00.bin", "0|0"
    out.append(",".join(f))
open(p, "w").write("\n".join(out) + "\n")
PY
python3 qa/sim/seed_setups.py "$ST/scripts/FlightCountData" > /dev/null
FAILS=""
note() { echo "$*"; echo "$*" >> "$OUT/summary.txt"; }
shot() { $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; $RUN wait 2500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; }
dismiss() { $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1; }
sums() { ( cd "$ST/scripts/FlightCountData" && sha256sum $(ls | grep -vE '_wm\.csv$|_t[0-9]+\.csv$|^diag\.csv$') ) ; }

$RUN --radio "$RADIO" $RELARG --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }
  kill -0 $SIM 2>/dev/null || break
  sleep 5
done
[ $up = 1 ] || { note "did not start: $(tail -c 300 "$OUT/sim.log" | tr '\n' ' ')"; exit 1; }
sleep 5
$RUN touch 560 282 --port $PORT > /dev/null 2>&1; sleep 2
$RUN press RTN --port $PORT > /dev/null 2>&1
$RUN reload all --port $PORT > /dev/null 2>&1; dismiss
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1
for i in 0 1 2 3; do $RUN setSwitch $i -1024 --port $PORT > /dev/null 2>&1; done
python3 - "$OUT/model.json" "$OUT/model-full.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["name"] = "QA PLANE"
m["screens"] = [{"key": "full_screen", "widgets": [{"key": "flcnt20", "title": False}]}]
json.dump(m, open(sys.argv[2], "w"))
PY
$RUN applyModelJson "$OUT/model-full.json" --port $PORT > /dev/null 2>&1
$RUN wait 8000 --port $PORT > /dev/null 2>&1
shot "u1-from-home"
# FROM writes its storage when its settings form closes
cp qa/sim/tests/test_*.py "$ET/simulation/tests/"
( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-from" wingman_settings_roundtrip ) > "$OUT/ocr-from.txt" 2>&1
note "from: settings opened and closed, exit $?: $(grep -E 'QA OCR' "$OUT/ocr-from.txt" | tr '\n' ' ' | head -c 900)"
$RUN wait 4000 --port $PORT > /dev/null 2>&1
shot "u2-from-after-settings"
sums > "$OUT/sums-before.txt"
$RUN getLog --port $PORT > "$OUT/log-from.json" 2>&1

# 4.2.1: paging away and back on the old build, report only (4.2.0 is known to fail)
# not on 3.1.0: putting the model on again (which paging does too) can crash the 26.2.1
# simulator itself with that old version on screen, before the install (2 of 3 runs, 2026-12-28)
if [ -z "$OLD31" ]; then
  note "paging, from: $(qa/sim/page_check.sh "$ET" $PORT "$ST" "$OUT/model-full.json" "$OUT" from 2>&1 | tail -4 | tr '\n' ' ')"
  $RUN applyModelJson "$OUT/model-full.json" --port $PORT > /dev/null 2>&1; $RUN wait 6000 --port $PORT > /dev/null 2>&1
fi
sums > "$OUT/sums-before.txt"

kill -0 $SIM 2>/dev/null || { note "the simulator stopped before the install: $(tail -c 600 "$OUT/sim.log" | tr '\n' ' ')"; FAILS="$FAILS simulator-stopped"; }

# the install: TO replaces scripts/Wingman, data and model untouched. From 3.1.0 it is a merge,
# as FrSky Suite installs: the old files stay beside the new ones.
[ -n "$OLD31" ] || rm -rf "$ST/scripts/Wingman"
mkdir -p "$ST/scripts/Wingman"; cp -r "$TO"/. "$ST/scripts/Wingman/"
note "files after the install: $(ls "$ST/scripts/Wingman" | tr '\n' ' ')"
$RUN reload all --port $PORT > /dev/null 2>&1
$RUN wait 3000 --port $PORT > /dev/null 2>&1
dismiss
$RUN wait 15000 --port $PORT > /dev/null 2>&1    # boot slices: history, counter log
shot "u3-to-home"
( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-to" wingman_settings_roundtrip ) > "$OUT/ocr-to.txt" 2>&1
TO_EXIT=$?
note "to: settings after the upgrade, exit $TO_EXIT: $(grep -E 'QA OCR' "$OUT/ocr-to.txt" | tr '\n' ' ' | head -c 1500)"
[ $TO_EXIT -eq 0 ] || FAILS="$FAILS settings-after-upgrade"
# settings must match after the upgrade: the value beside each common row, before and after
SF=$(grep -oE 'QA SETTINGS .*' "$OUT/ocr-from.txt" | tail -1); ST2=$(grep -oE 'QA SETTINGS .*' "$OUT/ocr-to.txt" | tail -1)
note "settings before: ${SF#QA SETTINGS } || after: ${ST2#QA SETTINGS }"
python3 - "$SF" "$ST2" "$OLD31" > "$OUT/settings-diff.txt" <<'PY' || FAILS="$FAILS settings-differ-after-upgrade"
import sys
def parse(l):
    d = {}
    for part in l.replace("QA SETTINGS ", "").split(" ;; "):
        if "=" in part:
            k, v = part.split("=", 1); d[k.strip()] = v.strip()
    return d
a, b = parse(sys.argv[1]), parse(sys.argv[2])
def norm(v):
    v = "".join(v.split()).lower()
    return v if any(c.isalnum() for c in v) else ""
cmp = [(k, norm(a[k]), norm(b.get(k, ""))) for k in a]
diff = ["%s: %r -> %r" % (k, x, y) for k, x, y in cmp if x and y and x != y]
read = [k for k, x, y in cmp if x and y]
print("compared %d rows read on both sides (%s); differ: %s" % (len(read), ", ".join(read), diff or "none"))
old31 = sys.argv[3] == "1"
saved = {"voltage alarm": "7.4v"}                             # what the old version was given to save
if not old31: saved["tank"] = "500ml"
lost = ["%s reads %r, saved %r" % (k, norm(b.get(k, "")), v) for k, v in saved.items() if norm(b.get(k, "")) != v]
print("saved values kept: %s" % (lost or "all"))
sys.exit(1 if (diff or lost or len(read) < (3 if old31 else 5)) else 0)
PY
note "settings match: $(cat "$OUT/settings-diff.txt")"
find "$OUT" -path '*ocr-*' -name '*.png' -exec cp {} "$OUT/" \; 2>/dev/null
$RUN wait 4000 --port $PORT > /dev/null 2>&1
shot "u4-to-after-settings"
sums > "$OUT/sums-after.txt"
if ! diff -q "$OUT/sums-before.txt" "$OUT/sums-after.txt" > /dev/null; then
  FAILS="$FAILS data-changed-by-upgrade"; note "data changed: $(diff "$OUT/sums-before.txt" "$OUT/sums-after.txt" | tr '\n' ' ' | head -c 600)"
fi
$RUN getLog --port $PORT > "$OUT/log-to.json" 2>&1
LUAERR='(attempt to|stack traceback|\.lua:[0-9]+:|Wingman failed to load|settings error|Max instructions)'
note "after the upgrade, Lua errors: $(grep -oE "[^\"]{0,120}$LUAERR[^\"]{0,160}" "$OUT/log-to.json" | head -5 | tr '\n' ' ' | head -c 900)"
grep -qE "$LUAERR" "$OUT/log-to.json" && FAILS="$FAILS lua-error-after-upgrade"
$RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag.json" 2>&1
note "diag tail: $(tr -d '\n' < "$OUT/diag.json" | tail -c 600)"
qa/sim/page_check.sh "$ET" $PORT "$ST" "$OUT/model-full.json" "$OUT" to > "$OUT/page-to.txt" 2>&1 || FAILS="$FAILS paging-leaves-marks"
note "paging, to: $(tail -4 "$OUT/page-to.txt" | tr '\n' ' ')"
$RUN getLog --port $PORT > "$OUT/log-page.json" 2>&1
grep -qE "$LUAERR" "$OUT/log-page.json" && FAILS="$FAILS lua-error-while-paging"
$RUN quit --port $PORT > /dev/null 2>&1; wait $SIM 2>/dev/null
python3 - "$OUT/summary.txt" "$RADIO" <<'PY'
import sys
t = open(sys.argv[1]).read().replace("\n", " || ")
for i in range(0, min(len(t), 15000), 3000):
    print("::notice title=upgrade %s %d::%s" % (sys.argv[2], i // 3000 + 1, t[i:i + 3000]))
PY
[ -z "$FAILS" ] || { echo "failed:$FAILS"; echo "::error title=upgrade $RADIO::failed:$FAILS"; exit 1; }
echo "upgrade run OK"
