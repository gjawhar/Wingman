#!/usr/bin/env bash
# Boots the FrSky Ethos WASM simulator (real firmware) with the app installed,
# takes screenshots, runs the QA probe macro and collects the log.
#   qa/sim/run_sim.sh <ethos-tools dir> [radio] [app folder]
# Needs Node 18+. Downloads the simulator from FrSky's release page on first use
# (cached in ~/.cache/ethos-tools). Works in GitHub Actions and on a Mac.
set -u
ET="${1:?ethos-tools dir}"; RADIO="${2:-X20RS}"; APP="${3:-Wingman}"; SEED="${4:-}"
# SEED: a generated dataset (qa/datasets/out/<name>) whose model M1 is re-filed to the
# simulator's first model (model00.bin), so the assistant has a flight history to report.
RUN="node $ET/simulation/run_wasm.js"
# Pinned firmware (QA 2026-12-24): run_wasm takes the NEWEST release by default, and 26.2.2
# arriving mid-cycle looked like an app fault. ETHOS_RELEASE= (empty) runs the newest.
REL="${ETHOS_RELEASE-26.2.1}"; [ "$REL" = newest ] && REL=""; RELARG=""; [ -n "$REL" ] && RELARG="--release $REL"
OUT="qa-sim-out/$RADIO"; ST="qa-sim-radio/$RADIO"
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/macros"
cp -r "$APP" "$ST/scripts/"
cp qa/sim/macros/*.lua "$ST/macros/"
mkdir -p "$ST/documents"
FIX_SEED="${5:-qa/datasets/out/report_worst}"   # the fixture pass's data (drill 2 worst case)
# copy a dataset's FlightCountData in and re-file its M1 to the simulator's first model
seed_data() {
  rm -rf "$ST/scripts/FlightCountData"
  cp -r "$1/scripts/FlightCountData" "$ST/scripts/"
  python3 - "$ST/scripts/FlightCountData/models.csv" <<'PY'
import sys
p = sys.argv[1]; lines = open(p).read().splitlines()
out = []
for l in lines:
    f = l.split(",")
    if f[0] == "M1":
        f[1], f[2] = "model00.bin", "0|0"
        l = ",".join(f)
    out.append(l)
open(p, "w").write("\n".join(out) + "\n")
PY
  echo "seeded from $1"
}
if [ -n "$SEED" ] && [ -d "$SEED/scripts/FlightCountData" ]; then seed_data "$SEED"; fi
[ -f copy/tools/firmware_checks.lua ] && cp copy/tools/firmware_checks.lua "$ST/macros/"
PORT=8765
step() { echo "== $*"; }
# Ethos 26.2.2 can break any widget that is on screen when it reloads (qa/sim/restart_check.sh
# shows it with a five-line widget). On the newest-firmware run the widget is taken off first, so
# the run tests Wingman and not that fault; the pinned run reloads with the widget in place.
reload_all() {
  if [ "${ETHOS_RELEASE:-}" = newest ] && [ -s "$OUT/model.json" ]; then
    python3 -c 'import json,sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["screens"] = [{"key": "full_screen", "widgets": []}]
json.dump(m, open(sys.argv[2], "w"))' "$OUT/model.json" "$OUT/model-cleared.json"
    $RUN applyModelJson "$OUT/model-cleared.json" --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1
    note "widget taken off before the reload (newest firmware run)"
  fi
  $RUN reload all --port $PORT
}
FAILS=""   # what makes this run red: the OCR test, a Lua error, a missing core or Report
note() { echo "$*"; echo "$*" >> "$OUT/summary.txt"; }
# a shot right after an input can catch a frame half drawn: wait, take it twice, keep the second
shot() { $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; $RUN wait 2500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; }

step "simulators on offer"
$RUN --list-simulators --radio '*' $RELARG > "$OUT/simulators.json" 2>&1 || true
head -c 600 "$OUT/simulators.json"; echo

step "start $RADIO"
$RUN --radio "$RADIO" $RELARG --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  if $RUN status --port $PORT > "$OUT/status.json" 2>/dev/null && grep -q '"ok": *true' "$OUT/status.json"; then up=1; break; fi
  if ! kill -0 $SIM 2>/dev/null; then break; fi
  sleep 5
done
if [ $up = 0 ]; then
  note "did not start: $(tail -c 300 "$OUT/sim.log" | tr '\n' ' ')"
  exit 1
fi
note "started: $(tr -d '\n' < "$OUT/status.json" | head -c 200)"
# Whole log, polled (getLog alone gives the last 50 lines; the buffer keeps 1,000): QA's hunt
# for the firmware-level "attempt to call a number value" (2026-12-24). Notes the lines before
# the first one at the end of the run.
( nx=1; while kill -0 $SIM 2>/dev/null; do
    $RUN getLog $nx --port $PORT > "$OUT/.lp.json" 2>/dev/null || { sleep 2; continue; }
    n2=$(python3 -c 'import json,sys
try:
  d=json.load(open(sys.argv[1]))
  open(sys.argv[2],"a").write("\n".join(d.get("lines",[]))+("\n" if d.get("lines") else ""))
  print(d.get("next",sys.argv[3]))
except Exception: print(sys.argv[3])' "$OUT/.lp.json" "$OUT/log-all.txt" "$nx")
    [ "$n2" = "$nx" ] && sleep 2; nx=$n2
    grep -q "attempt to call" "$OUT/log-all.txt" 2>/dev/null && [ $(grep -c "attempt to call" "$OUT/log-all.txt") -gt 400 ] && sleep 10
  done ) &
LOGPOLL=$!
$RUN getInformation --port $PORT > "$OUT/info.json" 2>&1
note "info: $(tr -d '\n' < "$OUT/info.json" | head -c 300)"
sleep 5
shot 01-start
# A fresh radio storage opens with "Select language": confirm it (its button sits at
# about 560,282 on 800x480), then reload so the first-run dialogs are gone.
$RUN touch 560 282 --port $PORT > /dev/null 2>&1
sleep 2
shot 02-after-language
$RUN press RTN --port $PORT > /dev/null 2>&1
reload_all > "$OUT/reload.json" 2>&1
note "reload all: $(tr -d '\n' < "$OUT/reload.json" | head -c 120)"
shot 03-home
# "Model data load" (the startup checks) waits for a key on a fresh model
dismiss() { $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1; }
dismiss
shot 03b-home-dismissed

step "probe macro"
$RUN startMacro /macros/qa_probe.lua 120000 --port $PORT > "$OUT/macro.json" 2>&1
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
python3 - "$OUT/log.json" "$OUT/summary.txt" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    lines = d.get("lines") or d.get("log") or []
except Exception as e:
    lines = ["could not parse getLog: %s" % e]
qa = [l if isinstance(l, str) else json.dumps(l) for l in lines]
qa = [l for l in qa if "QA " in l or "rror" in l]
with open(sys.argv[2], "a") as f:
    for l in qa[:30]:
        print(l[:300]); f.write(l + "\n")
PY
$RUN listFiles /scripts/FlightCountData --port $PORT > "$OUT/datafiles.json" 2>&1
note "data folder: $(tr -d '\n' < "$OUT/datafiles.json" | head -c 300)"
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1
shot 04-after-probe

step "place the widget on a screen of each layout (through the model JSON)"
n=5
for LAYOUT in full_screen_borderless full_screen 2x1; do
  python3 - "$OUT/model.json" "$OUT/model-$LAYOUT.json" "$LAYOUT" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
m = m.get("model", m) if isinstance(m, dict) else m
lay = sys.argv[3]
slots = 2 if lay == "2x1" else 1
m["name"] = "QA PLANE"
m["screens"] = [{"key": lay, "widgets": [{"key": "flcnt20", "title": False} for _ in range(slots)]}]
json.dump(m, open(sys.argv[2], "w"))
PY
  $RUN applyModelJson "$OUT/model-$LAYOUT.json" --port $PORT > "$OUT/apply-$LAYOUT.json" 2>&1
  note "apply $LAYOUT: $(tr -d '\n' < "$OUT/apply-$LAYOUT.json" | head -c 200)"
  $RUN wait 4000 --port $PORT > /dev/null 2>&1
  dismiss
  $RUN wait 3000 --port $PORT > /dev/null 2>&1
  shot "0$n-wingman-$LAYOUT"
  n=$((n+1))
done

$RUN getModelJson "$OUT/model-after.json" --port $PORT > /dev/null 2>&1
python3 - "$OUT/model-after.json" "$OUT/summary.txt" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1])); m = m.get("model", m)
    t = "screens after apply: " + json.dumps(m.get("screens"))[:1500]
except Exception as e:
    t = "model-after.json: %s" % e
open(sys.argv[2], "a").write(t + "\n"); print(t)
PY

step "measure fonts and copy's widths on real firmware"
$RUN startMacro /macros/qa_measure.lua 120000 --port $PORT > "$OUT/measure.json" 2>&1
cp "$ST/documents/qa_measure.csv" "$OUT/" 2>/dev/null && note "measure: $(tr '\n' ';' < "$OUT/qa_measure.csv")" || note "measure: no csv ($(head -c 200 "$OUT/measure.json"))"
cp "$ST/documents/qa_firmware_shot.png" "$OUT/09-firmware-shot.png" 2>/dev/null || note "no firmware-side screenshot"

step "OCR test: assistant on through the settings form, Report home"
# back to one full-page widget so the long press lands on it
python3 - "$OUT/model.json" "$OUT/model-full.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["name"] = "QA PLANE"
m["screens"] = [{"key": "full_screen", "widgets": [{"key": "flcnt20", "title": False}]}]
json.dump(m, open(sys.argv[2], "w"))
PY
$RUN applyModelJson "$OUT/model-full.json" --port $PORT > /dev/null 2>&1
$RUN wait 4000 --port $PORT > /dev/null 2>&1
dismiss
ALWAYS_ON=""; grep -q 'return { on = true, kill = nil' "$APP/wm_host.lua" 2>/dev/null && ALWAYS_ON=1
if [ -n "${WM_SKIP_OCR:-}" ]; then
  note "screen tests skipped in this job (WM_SKIP_OCR): the whole-flight job"
elif [ -n "$ALWAYS_ON" ] && [ -d "$ET/simulation/tests" ]; then
  # 4.6.0: the settings page through the real UI. Setups files from 4.0 to 4.5 are seeded too:
  # they stay on the card, and nothing reads or changes them any more.
  python3 qa/sim/seed_setups.py "$ST/scripts/FlightCountData" | tr '\n' ' ' | sed 's/^/setups seeded: /' >> "$OUT/summary.txt"; echo >> "$OUT/summary.txt"
  reload_all > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
  $RUN applyModelJson "$OUT/model-full.json" --port $PORT > /dev/null 2>&1; $RUN wait 5000 --port $PORT > /dev/null 2>&1
  cp qa/sim/tests/test_*.py "$ET/simulation/tests/"
  ( cd "$ET/simulation" && timeout 900 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr" wingman_settings4 ) > "$OUT/ocr.txt" 2>&1
  OCR_EXIT=$?; [ $OCR_EXIT -eq 0 ] || FAILS="$FAILS ocr-test"
  note "ocr 4.x exit $OCR_EXIT: $(grep -E 'QA OCR (front row|settings reached|Sensors|report)|FAIL|PASS' "$OUT/ocr.txt" | tr '\n' ' ' | head -c 2600)"
  find "$OUT/ocr" -name '*.png' -exec cp {} "$OUT/" \; 2>/dev/null
  # 4.1.1 (build, 2026-12-23): settings and a reading's page let go when left; each twice
  if grep -q 'wm_unload' "$APP/wm_widget.lua" 2>/dev/null; then
    ( cd "$ET/simulation" && timeout 900 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-reopen" wingman_reopen ) > "$OUT/ocr-reopen.txt" 2>&1
    RO=$?; [ $RO -eq 0 ] || FAILS="$FAILS reopen-test"
    note "reopen exit $RO: $(grep -E 'QA OCR (home between|report [12]|detail|after detail|detail skipped)|FAIL|PASS' "$OUT/ocr-reopen.txt" | cut -c1-230 | tr '\n' ' ' | head -c 3000)"
    find "$OUT/ocr-reopen" -name '*.png' -exec cp {} "$OUT/" \; 2>/dev/null
    $RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag-reopen.json" 2>&1
    note "load/unload rows: $(python3 -c 'import sys,re; t=open(sys.argv[1]).read().replace("\\n","\n"); print(" | ".join(re.findall(r"(?:wm_unload|wm_replay|wm_load)[^,\n]*,[^,\n]*", t)[-14:]))' "$OUT/diag-reopen.json")"
    grep -q 'wm_unload' "$OUT/diag-reopen.json" || FAILS="$FAILS no-unload-row"
  fi
elif [ -d "$ET/simulation/tests" ]; then
  cp qa/sim/tests/test_*.py "$ET/simulation/tests/"
  ( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr" wingman_assistant ) > "$OUT/ocr.txt" 2>&1
  OCR_EXIT=$?; [ $OCR_EXIT -eq 0 ] || FAILS="$FAILS ocr-test"
  note "ocr test exit $OCR_EXIT: $(grep -E 'QA OCR short|QA OCR settings reached|FAIL|PASS|Error|error' "$OUT/ocr.txt" | tr '\n' ' ' | head -c 2500)"
  note "ocr tail: $(grep -vE 'QA OCR (home|try|screens)' "$OUT/ocr.txt" | tail -c 1500 | tr '\n' ' ')"
  find "$OUT/ocr" -name '*.png' -exec cp {} "$OUT/" \; 2>/dev/null
fi

step "fixture build: assistant on by default (QA only, never shipped)"
# Widget storage can't be set from JSON, so until the OCR path through the settings form
# works, a QA-only copy flips one default: storage "wmOn" counts as on unless stored off.
# A fresh widget has nothing stored (no "wmAt"), so it runs on defaultCfg(): the fixture
# starts that with the assistant on. Everything else is the app under test, byte for byte
# (the diff is printed below).
if [ "$(basename "$APP")" = "Wingman" ] && grep -q 'local st = storage.read("wmAt")' "$ST/scripts/Wingman/wm_host.lua"; then
  if [ -d "$FIX_SEED/scripts/FlightCountData" ]; then seed_data "$FIX_SEED"; note "fixture data: $FIX_SEED"
    # two more planes with flights of their own, for the list under a reading's graph (4.6.0)
    python3 - "$ST/scripts/FlightCountData" <<'PY'
import os, sys
d = sys.argv[1]
rows = [l for l in open(os.path.join(d, "M1_wm.csv")).read().splitlines() if ",flight,1," in l][-6:]
for k, name, off in (("M2", "PITTS S2", -12), ("M3", "EDGE 540 V3", 9)):
    with open(os.path.join(d, k + "_wm.csv"), "w") as f:
        for r in rows:
            v = r.split(",")
            for i in (4, 5):
                if v[i].isdigit(): v[i] = str(int(v[i]) + off)
            f.write(",".join(v) + "\n")
    open(os.path.join(d, k + ".csv"), "w").write("%s,2026-12-01,id,0,%s | qa.bin\n" % (rows[0].split(",")[0], name))
    open(os.path.join(d, "models.csv"), "a").write("%s,qa%s.bin,1|%s,%s,2026-12-01,\n" % (k, k, k[1], name))
PY
  fi
  sed -i 's/return { on = false, kill = nil/return { on = true, kill = nil/' "$ST/scripts/Wingman/wm_host.lua"
  # a stored copy from an earlier widget would override the defaults: the fixture ignores it
  sed -i 's/local st = storage.read("wmAt")/local st = nil -- QA fixture/' "$ST/scripts/Wingman/wm_host.lua"
  # every sensor "set" (a placeholder the app reads as no value), so the Report shows all rows
  sed -i 's/sensors\[k\] = { src = nil, on = true, filled = false }/sensors[k] = { src = "QA fixture", on = true, filled = false }/' "$ST/scripts/Wingman/wm_host.lua"
  note "fixture diff: $(diff "$APP/wm_host.lua" "$ST/scripts/Wingman/wm_host.lua" | tr "\n" " " | head -c 700)"
  reload_all > /dev/null 2>&1
  # 4.2.0 hunt: the firmware-level "attempt to call a number value" starts somewhere after this
  # reload (X20RS, not every run); keep the log lines from here on, before the flood pushes them out
  $RUN wait 1500 --port $PORT > /dev/null 2>&1
  $RUN getLog --port $PORT > "$OUT/log-after-reload.json" 2>&1
  note "log 1.5 s after the fixture reload: $(tr -d '\n' < "$OUT/log-after-reload.json" | head -c 3000)"
  $RUN wait 1500 --port $PORT > /dev/null 2>&1
  dismiss
  $RUN getLog --port $PORT > "$OUT/log-after-dismiss.json" 2>&1
  note "log after the dismiss: $(tr -d '\n' < "$OUT/log-after-dismiss.json" | head -c 2500)"
  for LAYOUT in full_screen full_screen_borderless; do
    python3 - "$OUT/model-full.json" "$OUT/model-fx-$LAYOUT.json" "$LAYOUT" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m["screens"] = [{"key": sys.argv[3], "widgets": [{"key": "flcnt20", "title": False}]}]
json.dump(m, open(sys.argv[2], "w"))
PY
    $RUN applyModelJson "$OUT/model-fx-$LAYOUT.json" --port $PORT > "$OUT/apply-fx.json" 2>&1
    note "fixture apply $LAYOUT: $(tr -d '\n' < "$OUT/apply-fx.json" | head -c 120)"
    $RUN wait 5000 --port $PORT > /dev/null 2>&1
    shot "10-report-home-$LAYOUT"     # no ENTER/RTN here: they would act on the widget
  done
  # the Report's tab, then a row of its table: that reading's page, with the other planes under
  # the graph (4.6.0), on both page sizes; then back. Red when the page did not open.
  $RUN touch 660 20 --port $PORT > /dev/null 2>&1; shot "10b-report"
  $RUN touch 400 187 --port $PORT > /dev/null 2>&1; $RUN wait 8000 --port $PORT > /dev/null 2>&1; shot "11-report-row-detail"
  $RUN touch 735 450 --port $PORT > /dev/null 2>&1; shot "12-back-from-detail"
  $RUN applyModelJson "$OUT/model-fx-full_screen.json" --port $PORT > /dev/null 2>&1; $RUN wait 6000 --port $PORT > /dev/null 2>&1
  for Y in 75 90 105; do $RUN touch 660 $Y --port $PORT > /dev/null 2>&1; $RUN wait 800 --port $PORT > /dev/null 2>&1; done
  shot "10c-report-standard"
  $RUN touch 400 250 --port $PORT > /dev/null 2>&1; $RUN wait 8000 --port $PORT > /dev/null 2>&1; shot "11b-detail-standard"
  python3 -c 'import sys
s = [open(p, "rb").read() for p in sys.argv[1:]]
sys.exit(0 if len(set(s)) == len(s) else 1)' "$OUT/10-report-home-full_screen_borderless.png" "$OUT/10b-report.png" "$OUT/11-report-row-detail.png" "$OUT/10-report-home-full_screen.png" "$OUT/10c-report-standard.png" "$OUT/11b-detail-standard.png" || FAILS="$FAILS reading-page-not-opened"
  # Flight screen (the shots keep their old name, 13-live): 3.1.0's own simulator
  # replay (scripts/Wingman/replay.csv, read only when system.getVersion().simulation) feeds
  # live values: left cylinder over its limit, receiver under 7.2 V. No key press after the
  # widget is placed: Enter, Return or a touch dismisses the Live screen (3.1.0 behaviour).
  sed -i 's/return c.on and switchOn(c.live) == true/return c.on -- QA fixture: live switch on/' "$ST/scripts/Wingman/wm_host.lua"
  [ -f "$FIX_SEED/replay/replay.csv" ] && cp "$FIX_SEED/replay/replay.csv" "$ST/scripts/Wingman/replay.csv"
  note "live fixture lines: $(grep -c 'QA fixture' "$ST/scripts/Wingman/wm_host.lua"), replay: $(ls "$ST/scripts/Wingman/replay.csv" 2>/dev/null)"
  reload_all > /dev/null 2>&1
  $RUN wait 3000 --port $PORT > /dev/null 2>&1
  dismiss
  for LAYOUT in full_screen full_screen_borderless; do
    $RUN applyModelJson "$OUT/model-fx-$LAYOUT.json" --port $PORT > /dev/null 2>&1
    $RUN wait 6000 --port $PORT > /dev/null 2>&1
    shot "13-live-$LAYOUT"
  done
  # In-flight run (WM_FLIGHT=1): a whole made-up flight through the replay, every sampling
  # tick and the Live screen's paint on real firmware, then the flight closes and the Report
  # is written. Fails on an instruction-limit line or a Lua error; reads the new flight row.
  if [ -n "${WM_FLIGHT:-}" ]; then
    FSECS="${WM_FLIGHT_SECS:-360}"
    # The model goes on first, with no replay file; then one reload starts the replay in a
    # single app state. (Reload, then apply, restarted the app 3 s into the flight: the first
    # state's counted flight was written as an incomplete row, like a power loss mid-air, and
    # the second state flew it again, so one replay gave two rows. QA, 2026-12-22.)
    $RUN applyModelJson "$OUT/model-fx-full_screen_borderless.json" --port $PORT > /dev/null 2>&1
    $RUN wait 2000 --port $PORT > /dev/null 2>&1
    # 4.6.0: WM_FLIGHT=fuel flies with a timer picked and a fuel panel (the radio battery's 8 V
    # stands in for 8 ml used of a 40 ml tank); WM_FLIGHT=plain with neither
    if [ "$WM_FLIGHT" = fuel ]; then
      sed -i 's/timer = 0, fuel = nil, tank = 0,/timer = 1, fuel = system.getSource({ category = CATEGORY_SYSTEM, member = MAIN_VOLTAGE }), tank = 40, --[[ QA fixture ]]/' "$ST/scripts/Wingman/wm_host.lua"
      grep -q 'tank = 40, --\[\[ QA fixture' "$ST/scripts/Wingman/wm_host.lua" || FAILS="$FAILS fuel-fixture-not-set"
    fi
    python3 qa/sim/make_flight_replay.py "$ST/scripts/Wingman/replay.csv" "$FSECS" > /dev/null
    $RUN readFile /scripts/FlightCountData/M1_wm.csv --port $PORT > "$OUT/wm-before.json" 2>&1
    reload_all > /dev/null 2>&1
    $RUN wait 3000 --port $PORT > /dev/null 2>&1
    dismiss
    T0=$(date +%s); HALF=$((FSECS / 2)); SHOT_MID=""
    while [ $(( $(date +%s) - T0 )) -lt $((FSECS + 40)) ]; do
      $RUN wait 15000 --port $PORT > /dev/null 2>&1
      if [ -z "${SHOT_EARLY:-}" ]; then shot "14a-early-flight"; SHOT_EARLY=1; fi
      if [ -z "$SHOT_MID" ] && [ $(( $(date +%s) - T0 )) -ge $HALF ]; then shot "14-in-flight"; SHOT_MID=1; fi
    done
    python3 qa/sim/split_check.py "$OUT/14-in-flight.png" split \
      && note "Flight screen shown in flight" || FAILS="$FAILS flight-screen-not-shown"
    shot "15-after-flight"
    $RUN getLog --port $PORT > "$OUT/log-flight.json" 2>&1
    $RUN readFile /scripts/FlightCountData/M1_wm.csv --port $PORT > "$OUT/wm-after.json" 2>&1
    FB=$(grep -o ',flight,' "$OUT/wm-before.json" | wc -l); FA=$(grep -o ',flight,' "$OUT/wm-after.json" | wc -l)
    # 4.3.0: the graph pages themselves (4.6.0: no pop-up in front of the Report any more):
    # three rows of the table are tapped: the run-up page (bars, no graph), full-throttle
    # RPM and cylinder 2. Back is tapped to leave (RTN never reaches an unfocused widget).
    shot "16-report"
    for ROW in "17-detail-runup 253" "18-detail-ftrpm 286" "19-detail-t2max 187"; do
      $RUN touch 300 ${ROW#* } --port $PORT > /dev/null 2>&1; $RUN wait 4000 --port $PORT > /dev/null 2>&1; shot "${ROW% *}"
      $RUN touch 735 450 --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1
    done
    $RUN getLog --port $PORT > "$OUT/log-detail.json" 2>&1
    note "detail loads in the log: $(grep -o 'loadFile([^)]*wm_detail[^)]*)' "$OUT/log-detail.json" "$OUT/sim.log" | sort | uniq -c | tr '\n' ' ')"
    grep -qE '(attempt to|stack traceback|\.lua:[0-9]+:|Max instructions|Wingman failed to load)' "$OUT/log-detail.json" && FAILS="$FAILS detail-lua-error"
    python3 -c 'import sys
s = [open(p, "rb").read() for p in sys.argv[1:]]
sys.exit(0 if len(set(s)) == len(s) else 1)' "$OUT/16-report.png" "$OUT/17-detail-runup.png" "$OUT/18-detail-ftrpm.png" "$OUT/19-detail-t2max.png" || FAILS="$FAILS detail-pages-not-opened"
    note "in-flight run: ${FSECS} s replay, M1_wm.csv flight rows $FB -> $FA"
    note "in-flight new rows: $(python3 -c 'import json,sys
def rows(p):
    t = open(p).read()
    try: t = json.loads(t)
    except Exception: pass
    t = t if isinstance(t, str) else json.dumps(t)
    return [l for l in t.replace("\\n", "\n").splitlines() if ",flight," in l or ",fsetup," in l or ",shown" in l]
b, a = rows(sys.argv[1]), rows(sys.argv[2])
print(" || ".join(a[len(b) - len(a):] if len(a) > len(b) else a[-3:]))' "$OUT/wm-before.json" "$OUT/wm-after.json" 2>&1 | head -c 1500)"
    note "in-flight instruction-limit lines: $(grep -oE '[^"]{0,80}Max instructions[^"]{0,40}' "$OUT/log-flight.json" | head -3 | tr '\n' ' ')"
    grep -q "Max instructions" "$OUT/log-flight.json" && FAILS="$FAILS in-flight-instruction-limit"
    grep -qE '(attempt to|stack traceback|\.lua:[0-9]+:|Wingman failed to load)' "$OUT/log-flight.json" && FAILS="$FAILS in-flight-lua-error"
    [ "$FA" -gt "$FB" ] || FAILS="$FAILS in-flight-no-flight-row"
    [ "$FA" -le $((FB + 1)) ] || FAILS="$FAILS in-flight-more-than-one-flight-row"
    # 4.1 (W-25): every phase change writes a diag row "phase,<from>><to> <why>"
    $RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag-flight.json" 2>&1
    PH=$(python3 -c 'import sys,re; t=open(sys.argv[1]).read().replace("\\n","\n"); print(" | ".join(re.findall(r"phase,[^,\n]*", t)[-8:]))' "$OUT/diag-flight.json")
    note "in-flight phases: $PH"
    note "replay loaded: $(grep -oE 'wm_replay,[^,\\]*' "$OUT/diag-flight.json" | tail -2 | tr '\n' ' ')"
    # build asked: paint ms per phase (perf rows, attributed to the phase in force when written; WASM timing, not the radio's)
    PP=$(python3 -c '
import sys,re
t=open(sys.argv[1]).read().replace("\\n","\n"); ph="start"; out=[]
for m in re.finditer(r"phase,[^,\n]*>(\w+)|perf,paint n=(\d+) avg=([\d.]+)ms max=([\d.]+)ms", t):
    if m.group(1): ph=m.group(1)
    else: out.append("%s n=%s avg=%sms max=%sms" % (ph, m.group(2), m.group(3), m.group(4)))
print(" | ".join(out[-10:]))' "$OUT/diag-flight.json")
    note "paint ms by phase: $PP"
    if grep -q 'function wm.phase' "$APP/wm_host.lua" "$APP"/wm_*.lua 2>/dev/null; then
      echo "$PH" | grep -q '>flight' || FAILS="$FAILS no-flight-phase"
      echo "$PH" | grep -q 'flight>report' || FAILS="$FAILS no-report-phase-after-flight"
    fi
  fi
  rm -f "$ST/scripts/Wingman/replay.csv"
  $RUN getLog --port $PORT > "$OUT/log-fx.json" 2>&1
  # a Lua error, not the firmware's own file log (f_unlink of a missing trace slot is normal)
  LUAERR='(attempt to|stack traceback|\.lua:[0-9]+:|Wingman failed to load|settings error)'
  grep -qE "$LUAERR" "$OUT/log-fx.json" && FAILS="$FAILS lua-error-in-log"
  [ -s "$OUT/10-report-home-full_screen_borderless.png" ] || FAILS="$FAILS no-report-shot"
  [ -s "$OUT/13-live-full_screen_borderless.png" ] || FAILS="$FAILS no-live-shot"
  note "fixture log, Lua errors: $(grep -oE "[^\"]{0,120}$LUAERR[^\"]{0,160}" "$OUT/log-fx.json" | head -5 | tr '\n' ' ' | head -c 900)"
  # 4.2.0 run: firmware-level errors with no file name; show what the log says just before the
  # first one, how many there are, and when the last one was (is it every frame, or a burst?)
  note "fixture log, first Lua error in context: $(python3 -c 'import json,re,sys
t=open(sys.argv[1]).read()
try: t=json.loads(t); t=t if isinstance(t,str) else json.dumps(t)
except Exception: pass
t=t.replace("\\n","\n")
m=[x for x in re.finditer(r"attempt to|stack traceback|\.lua:[0-9]+:", t)]
print("count=%d" % len(m), "last=" + (t[max(0,m[-1].start()-12):m[-1].start()+60].replace("\n"," / ") if m else "-"),
      "BEFORE FIRST: " + (t[max(0,m[0].start()-1200):m[0].start()+200].replace("\n"," / ") if m else "-"))' "$OUT/log-fx.json" 2>&1 | head -c 1900)"
  note "fixture log, other errors: $(grep -oiE '[^"]{0,100}error[^"]{0,100}' "$OUT/log-fx.json" | head -3 | tr '\n' ' ' | head -c 500)"
  cp "$APP/wm_host.lua" "$ST/scripts/Wingman/wm_host.lua"
fi

note "first firmware Lua error in the whole log: $(python3 -c 'import sys
L=open(sys.argv[1],errors="replace").read().splitlines()
i=next((k for k,l in enumerate(L) if "attempt to" in l or "stack traceback" in l),None)
print("none in %d lines" % len(L) if i is None else "line %d of %d, total %d: " % (i,len(L),sum("attempt to" in l for l in L)) + " / ".join(L[max(0,i-45):i+3]))' "$OUT/log-all.txt" 2>&1 | tail -c 3800)"
step "probe again with the widget placed"
$RUN startMacro /macros/qa_probe.lua 120000 --port $PORT > "$OUT/macro2.json" 2>&1
$RUN getLog --port $PORT > "$OUT/log2.json" 2>&1
python3 - "$OUT/log2.json" "$OUT/summary.txt" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1])); lines = d.get("lines") or d.get("log") or []
except Exception as e:
    lines = ["could not parse getLog: %s" % e]
qa = [l if isinstance(l, str) else json.dumps(l) for l in lines]
qa = [l for l in qa if "QA core" in l or "QA model" in l or "QA datafiles" in l or "rror" in l or "Wingman" in l]
with open(sys.argv[2], "a") as f:
    for l in qa[:12]:
        print(l[:300]); f.write("probe2: " + l + "\n")
PY
$RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag.json" 2>&1
note "diag.csv: $(tr -d '\n' < "$OUT/diag.json" | head -c 600)"
$RUN quit --port $PORT > /dev/null 2>&1
wait $SIM 2>/dev/null
ls -la "$OUT"
# the summary as a few annotations (GitHub keeps 10 per step)
python3 - "$OUT/summary.txt" "$RADIO" <<'PY'
import sys
t = open(sys.argv[1]).read().replace("\n", " || ")
for i in range(0, min(len(t), 27000), 3000):
    print("::notice title=simulator %s %d::%s" % (sys.argv[2], i // 3000 + 1, t[i:i + 3000]))
PY
grep -q "QA core ok" "$OUT/summary.txt" || FAILS="$FAILS core-not-ok"
if [ -n "$FAILS" ]; then echo "::error title=simulator $RADIO::failed:$FAILS"; exit 1; fi
echo "::notice title=simulator $RADIO result::all simulator checks passed"
