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
BENCH=""; grep -q '"Low idle switch"' "$TO"/wm_settings.lua 2>/dev/null && grep -q 'line("Low idle switch"' "$TO"/wm_settings.lua && BENCH=bench
for i in 0 1 2 3; do $RUN setSwitch $i -1024 --port $PORT > /dev/null 2>&1; done
python3 - "$OUT/model.json" "$OUT/model-full.json" $BENCH <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["name"] = "QA PLANE"
m["screens"] = [{"key": "full_screen", "widgets": [{"key": "flcnt20", "title": False}]}]
if len(sys.argv) > 3 and sys.argv[3] == "bench":
    # 4.1.1 short run: L1..L4 follow switches SA..SD (L1 starts timer 1, L2 resets it, L3 is the
    # low idle switch, L4 the ignition kill); the radio's own model is untouched otherwise
    def ls(i, name):
        return {"key": "gt", "name": name, "comment": "", "values": [{"category": "switch", "member": i}, 0],
                "negative": False, "activeCondition": None, "delayOn": 0, "delayOff": 0, "minDuration": 0,
                "maxDuration": 0, "confirmOn": False, "confirmOff": False, "checkInterval": 0}
    m["logicSwitches"] = [ls(0, "QA tmr run"), ls(1, "QA tmr rst"), ls(2, "QA low idle"), ls(3, "QA kill")]
    if m.get("timers"):
        m["timers"][0].update({"name": "QA flight", "mode": 1, "startValue": 300, "alarmValue": 60,
                               "startCondition": {"category": "switch", "member": 0},
                               "resetCondition": {"category": "switch", "member": 1}})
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
note "paging, from: $(qa/sim/page_check.sh "$ET" $PORT "$ST" "$OUT/model-full.json" "$OUT" from 2>&1 | tail -4 | tr '\n' ' ')"
$RUN applyModelJson "$OUT/model-full.json" --port $PORT > /dev/null 2>&1; $RUN wait 6000 --port $PORT > /dev/null 2>&1
sums > "$OUT/sums-before.txt"

# the install: TO replaces scripts/Wingman, data and model untouched
rm -rf "$ST/scripts/Wingman"; cp -r "$TO" "$ST/scripts/Wingman"
$RUN reload all --port $PORT > /dev/null 2>&1
$RUN wait 3000 --port $PORT > /dev/null 2>&1
dismiss
$RUN wait 15000 --port $PORT > /dev/null 2>&1    # boot slices: history, counter log
shot "u3-to-home"
[ -n "$BENCH" ] && export QA_WANT_EXTRA="Low idle switch"
( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-to" wingman_settings_roundtrip ) > "$OUT/ocr-to.txt" 2>&1
TO_EXIT=$?
note "to: settings after the upgrade, exit $TO_EXIT: $(grep -E 'QA OCR' "$OUT/ocr-to.txt" | tr '\n' ' ' | head -c 1500)"
[ $TO_EXIT -eq 0 ] || FAILS="$FAILS settings-after-upgrade"
# settings must match after the upgrade: the value beside each common row, before and after
SF=$(grep -oE 'QA SETTINGS .*' "$OUT/ocr-from.txt" | tail -1); ST2=$(grep -oE 'QA SETTINGS .*' "$OUT/ocr-to.txt" | tail -1)
note "settings before: ${SF#QA SETTINGS } || after: ${ST2#QA SETTINGS }"
python3 - "$SF" "$ST2" > "$OUT/settings-diff.txt" <<'PY' || FAILS="$FAILS settings-differ-after-upgrade"
import sys
def parse(l):
    d = {}
    for part in l.replace("QA SETTINGS ", "").split(" ;; "):
        if "=" in part:
            k, v = part.split("=", 1); d[k.strip()] = v.strip()
    return d
a, b = parse(sys.argv[1]), parse(sys.argv[2])
# OCR reads the screen in its own order: the token after a label is only a value when it
# is not itself a label or heading, and spacing ("375 F" / "375F") is not a difference
LABELS = {"trigger switch", "trigger delay", "flights before flight counter", "plane power switch",
          "ignition switch", "ignition switch (ends the flight)", "low idle switch", "live screen switch",
          "temperature limit", "voltage limit", "sensors", "engine", "engine name", "propeller diameter",
          "propeller pitch", "setup note (optional)", "flight screen shows", "flight screen layout", "timer", "fuel sensor",
          "tank size", "yellow at", "red at", "tuning mode 1", "tuning mode 2", "tuning mode 3", "text", "compare", "plane", "display", "border", "counting", "wingman", "widget"}
def norm(v):
    v = "".join(v.split()).lower()
    return "" if (not v or v in {l.replace(" ", "") for l in LABELS} or not any(c.isalnum() for c in v)) else v
cmp = [(k, norm(a[k]), norm(b.get(k, ""))) for k in a]
diff = ["%s: %r -> %r" % (k, x, y) for k, x, y in cmp if x and y and x != y]
read = [k for k, x, y in cmp if x and y]
print("compared %d rows read on both sides (%s); differ: %s" % (len(read), ", ".join(read), diff or "none"))
sys.exit(1 if (diff or len(read) < 3) else 0)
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
if [ -n "$BENCH" ]; then
  # ---- 4.1.1 short run, step 2: set the low idle switch (SC), the timer (1, run by SA, reset by
  # SB) and the ignition kill (SD) through a QA-only fallback, open and close settings so they are STORED, then
  # put the shipped file back: from here they can only come from the widget's storage.
  HOST="$ST/scripts/Wingman/wm_host.lua"; cp "$HOST" "$OUT/wm_host.orig.lua"
  sed -i 's/c.lowIdle = asSrc(storage.read("wmLowIdle"))/c.lowIdle = asSrc(storage.read("wmLowIdle")) or system.getSource({ category = CATEGORY_SWITCH, member = 2 }) -- QA fixture/' "$HOST"
  sed -i 's/c.kill = asSrc(storage.read("wmKill"))/c.kill = asSrc(storage.read("wmKill")) or system.getSource({ category = CATEGORY_SWITCH, member = 3 }) -- QA fixture/' "$HOST"
  sed -i 's/c.timer = math.floor(tonumber(storage.read("wmTimer")) or 0)/c.timer = math.floor(tonumber(storage.read("wmTimer")) or 0); if c.timer == 0 then c.timer = 1 end -- QA fixture/' "$HOST"
  note "bench fixture lines: $(grep -c 'QA fixture' "$HOST") of 3"
  $RUN reload all --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
  $RUN wait 10000 --port $PORT > /dev/null 2>&1
  ( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-set" wingman_settings_roundtrip ) > "$OUT/ocr-set.txt" 2>&1
  note "bench: settings stored, exit $?"
  cp "$OUT/wm_host.orig.lua" "$HOST"
  $RUN reload all --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
  $RUN wait 12000 --port $PORT > /dev/null 2>&1
  ( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-kept" wingman_settings_roundtrip ) > "$OUT/ocr-kept.txt" 2>&1
  note "bench: settings reopened (shipped file), exit $?: $(grep -oE 'QA OCR rows seen: .{0,600}' "$OUT/ocr-kept.txt" | head -c 700)"
  shot "b0-bench-start"
  # ---- step 3: bench phases with no RPM. Each move is followed by the probe and the diag rows.
  cp qa/sim/macros/qa_bench.lua "$ST/macros/"
  WMROWS0=$(grep -c ',flight,' "$ST/scripts/FlightCountData/M1_wm.csv" 2>/dev/null || echo 0)
  probe() { $RUN startMacro /macros/qa_bench.lua 20000 --port $PORT > "$OUT/bench-$1.json" 2>&1
            note "bench $1: $(grep -oE 'QA BENCH[^"]*' "$OUT/bench-$1.json" | tail -1)"; }
  sw() { $RUN setSwitch $1 $2 --port $PORT > /dev/null 2>&1; $RUN wait ${3:-3000} --port $PORT > /dev/null 2>&1; }
  # how this simulator takes a switch position: try values until SA reads above 0 (on), then below
  HI=""; LO=""
  for v in 2 1024 1 100; do
    $RUN setSwitch 0 $v --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1; probe "sa-$v"
    grep -oE 'S0=[-0-9.]+' "$OUT/bench-sa-$v.json" | tail -1 | grep -qE 'S0=[1-9]' && { HI=$v; break; }
  done
  for v in 0 -1024 -1 -100; do
    $RUN setSwitch 0 $v --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1; probe "sa-$v"
    grep -oE 'S0=[-0-9.]+' "$OUT/bench-sa-$v.json" | tail -1 | grep -qE 'S0=-[1-9]' && { LO=$v; break; }
  done
  note "bench: setSwitch on=${HI:-none} off=${LO:-none}"
  [ -n "$HI" ] || note "bench: setSwitch moves nothing (report only)"
  HI=${HI:-1024}; LO=${LO:--1024}
  for i in 0 1 2 3; do $RUN setSwitch $i $LO --port $PORT > /dev/null 2>&1; done; $RUN wait 2000 --port $PORT > /dev/null 2>&1
  probe "0-all-off"
  sw 2 $LO; sw 2 $HI 4000; probe "1-low-idle-on"; shot "b1-low-idle-on"
  sw 0 $HI 5000; probe "2-timer-running"; shot "b2-timer-running"
  sw 0 $LO 2500; sw 1 $HI 2500; sw 1 $LO 4000; probe "3-timer-reset"; shot "b3-timer-reset"
  sw 0 $HI 5000; probe "4-timer-again"
  sw 3 $HI 4000; probe "5-ignition-off"; shot "b5-ignition-off"
  sw 0 $LO 1000; sw 2 $LO 1000; sw 3 $LO 1000
  $RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag-bench.json" 2>&1
  PH=$(python3 -c 'import sys,re; t=open(sys.argv[1]).read().replace("\\n","\n"); print(" | ".join(re.findall(r"phase,[^,\n]*", t)[-8:]))' "$OUT/diag-bench.json")
  note "bench phases: $PH"
  BENCH_OPEN=""
  for want in 'start>warm low idle' 'warm>flight timer' 'flight>start timer reset' 'start>flight timer' 'flight>start ignition off'; do
    # REPORT ONLY (QA, 2026-12-23): on the 26.2.1 simulator setSwitch moves a switch's value
    # (+-100) but its state() stays false and a timer on it never runs, so no phase can move
    # here; the phase moves are proven by the harness (smoke W-25) and on the radio
    echo "$PH" | grep -qF "$want" || BENCH_OPEN="${BENCH_OPEN:-} '$want'"
  done
  [ -z "$BENCH_OPEN" ] || note "bench, not shown on the simulator (report only):$BENCH_OPEN"
  WMROWS1=$(grep -c ',flight,' "$ST/scripts/FlightCountData/M1_wm.csv" 2>/dev/null || echo 0)
  note "bench: flight rows in M1_wm.csv $WMROWS0 -> $WMROWS1"
  [ "$WMROWS0" = "$WMROWS1" ] || FAILS="$FAILS bench-wrote-a-flight-row"
  $RUN getLog --port $PORT > "$OUT/log-bench.json" 2>&1
  note "bench, Lua errors: $(grep -oE "[^\"]{0,120}$LUAERR[^\"]{0,160}" "$OUT/log-bench.json" | head -5 | tr '\n' ' ' | head -c 900)"
  grep -qE "$LUAERR" "$OUT/log-bench.json" && FAILS="$FAILS lua-error-on-bench"
fi
if grep -q 'wmLayout' "$ST/scripts/Wingman/wm_host.lua"; then
  # 4.4.0: Split screen picked (a QA-only fallback while settings open and close, so it is
  # STORED), then the shipped files back and a reload: it can only come from the widget's storage
  HOST="$ST/scripts/Wingman/wm_host.lua"; cp "$HOST" "$OUT/wm_host.shipped.lua"
  LAYOUT_ROW() { grep -oE 'QA OCR rows seen: .*' "$OUT/$1.txt" | tail -1 | grep -oiE '(big timer|split screen)' | head -1 | tr 'A-Z' 'a-z'; }
  note "layout after the upgrade: $(LAYOUT_ROW ocr-to)"
  [ "$(LAYOUT_ROW ocr-to)" = "big timer" ] || FAILS="$FAILS layout-not-big-timer-after-upgrade"
  sed -i 's/c.layout = (tonumber(storage.read("wmLayout")) == 2) and 2 or 1/storage.read("wmLayout") c.layout = 2/' "$HOST"
  grep -q 'storage.read("wmLayout") c.layout = 2' "$HOST" || FAILS="$FAILS layout-fixture-not-set"
  for PASS in set kept; do
    [ $PASS = kept ] && cp "$OUT/wm_host.shipped.lua" "$HOST"
    $RUN reload all --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
    $RUN wait 12000 --port $PORT > /dev/null 2>&1
    ( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-layout-$PASS" wingman_settings_roundtrip ) > "$OUT/ocr-layout-$PASS.txt" 2>&1
    $RUN wait 4000 --port $PORT > /dev/null 2>&1
  done
  note "layout stored, then read back by the shipped files after a reload: $(LAYOUT_ROW ocr-layout-kept)"
  [ "$(LAYOUT_ROW ocr-layout-kept)" = "split screen" ] || FAILS="$FAILS split-screen-not-kept"
else FAILS="$FAILS no-layout-setting"; fi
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
