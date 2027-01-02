#!/usr/bin/env bash
# Takes the README's screenshots on FrSky's Ethos simulator (real firmware) with the built app.
#   qa/readme_shots/run.sh <ethos-tools dir> <dist/Wingman> <flight|alarm|settings>
# PNGs land in readme-shots/<mode>/. See make.py for what is made up.
set -u
ET="${1:?ethos-tools}"; APP="${2:?dist}"; MODE="${3:?mode}"
RUN="node $ET/simulation/run_wasm.js"; PORT=8775
OUT="$PWD/readme-shots/$MODE"; ST="qa-sim-radio/readme-$MODE"
rm -rf "$OUT" "$ST"; mkdir -p "$OUT/work" "$ST/documents" "$ST/macros"
python3 qa/readme_shots/make.py "$APP" "$ST" "$MODE" || exit 1
$RUN --radio X20RS --release "${ETHOS_RELEASE-26.2.1}" --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT/work" > "$OUT/work/sim.log" 2>&1 &
SIM=$!; up=0
for _ in $(seq 1 90); do
  $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }
  kill -0 $SIM 2>/dev/null || break
  sleep 5
done
[ $up = 1 ] || { echo "::error::the simulator did not start"; tail -5 "$OUT/work/sim.log"; exit 1; }
q() { $RUN "$@" --port $PORT > "$OUT/work/last.txt" 2>&1; }
shot() { q resetBacklightTimer; q wait 600; q screenshot "$OUT/$1.png"; q wait 700; q screenshot "$OUT/$1.png"; echo "$1 at $(( $(date +%s) - ${T0:-0} )) s"; }
dismiss() { q press ENTER; sleep 1; q press RTN; sleep 1; }
model() {   # model <layout> <widgets>
  python3 - "$OUT/work/model.json" "$OUT/work/model-$1.json" "$1" "$2" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["name"], m["bitmap"] = "AJ SLICK 103", "slick.bmp"
m["screens"] = [{"key": sys.argv[3], "widgets": [{"key": "flcnt20", "title": False} for _ in range(int(sys.argv[4]))]}]
json.dump(m, open(sys.argv[2], "w"))
PY
  q applyModelJson "$OUT/work/model-$1.json"; q wait 2500
}
till() { while [ $(( $(date +%s) - T0 )) -lt "$1" ]; do sleep 1; done; }
sleep 5; q touch 560 282; sleep 2; q press RTN; q reload all; dismiss       # first power-up: language, startup checks
q getModelJson "$OUT/work/model.json"
if [ "$MODE" = settings ]; then
  model full_screen 1; dismiss; q wait 4000
  cp qa/sim/tests/test_wingman_settings4.py "$ET/simulation/tests/"
  ( cd "$ET/simulation" && timeout 900 python3 tests/run_tests.py --port $PORT --out "$OUT/work/ocr" wingman_settings4 ) > "$OUT/work/ocr.txt" 2>&1
  grep -E 'QA OCR front|FAIL|PASS' "$OUT/work/ocr.txt" | head -12
  for n in s4-02-settings s4-03-front-rows s4-04-flight-history; do cp "$(find "$OUT/work/ocr" -name "*$n*.png" | tail -1)" "$OUT/${n#s4-0?-}.png"; done
else
  model full_screen_borderless 1
  q reload all; T0=$(date +%s); dismiss              # the made-up flight starts with the widget
  if [ "$MODE" = alarm ]; then
    till 200; shot alarm
  else
    till 22; shot start
    till 62; shot start-running
    till 236; shot flight
    till 368; shot report
    q touch 300 187; q wait 7000; shot reading
    q touch 735 450; q wait 1500
    model full_screen 1; q wait 7000
    for Y in 75 90 105; do q touch 660 $Y; q wait 800; done
    shot report-standard
    model 2x1 2; q wait 7000; shot small
  fi
fi
q getLog; cp "$OUT/work/last.txt" "$OUT/work/log.txt"
q readFile /scripts/FlightCountData/diag.csv; cp "$OUT/work/last.txt" "$OUT/work/diag.txt"
echo "::notice title=diag $MODE::$(tr -d '\n' < "$OUT/work/diag.txt" | tail -c 1200)"
q quit; wait $SIM 2>/dev/null
ls -la "$OUT"
if grep -qE '(attempt to|stack traceback|\.lua:[0-9]+:|Max instructions|failed to load)' "$OUT/work/log.txt"; then
  echo "::error title=Lua error $MODE::$(grep -oE '.{0,100}(attempt to|\.lua:[0-9]+:|Max instructions|failed to load).{0,160}' "$OUT/work/log.txt" | head -2 | tr '\n' ' ')"; exit 1
fi
