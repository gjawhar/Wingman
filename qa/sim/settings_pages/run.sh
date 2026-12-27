#!/usr/bin/env bash
# qa/sim/settings_pages/run.sh <ethos-tools dir> [radio]   (trial for idea 10, not Wingman)
set -u
ET="$1"; RADIO="${2:-X20RS}"; REL="${ETHOS_RELEASE:-26.2.1}"; HERE="$(cd "$(dirname "$0")" && pwd)"
RUN="node $ET/simulation/run_wasm.js"; OUT="$PWD/qa-sim-out/setpages"; ST="$PWD/qa-sim-radio/setpages"; PORT=8779
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/documents"; cp -r "$HERE/SetPages" "$ST/scripts/"
cp "$HERE/test_settings_pages.py" "$ET/simulation/tests/"
$RUN --radio "$RADIO" --release "$REL" --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!; up=0
for i in $(seq 1 90); do $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }; kill -0 $SIM 2>/dev/null || break; sleep 5; done
[ $up = 1 ] || { echo "::error title=setpages::did not start $(tail -c 300 "$OUT/sim.log")"; exit 1; }
sleep 5
dismiss() { $RUN press ENTER --port $PORT; sleep 1; $RUN press RTN --port $PORT; sleep 1; }
{ $RUN touch 560 282 --port $PORT; sleep 2; $RUN press RTN --port $PORT; $RUN reload all --port $PORT; dismiss
$RUN getInformation --port $PORT; $RUN getModelJson "$OUT/model.json" --port $PORT; } > "$OUT/setup.txt" 2>&1
python3 - "$OUT" <<'PY'
import json, sys
o = sys.argv[1]; m = json.load(open(o + "/model.json")); m = m.get("model", m)
m["screens"] = [{"key": "full_screen", "widgets": [{"key": "setpgs", "title": False}]}]
json.dump(m, open(o + "/model2.json", "w"))
PY
{ $RUN applyModelJson "$OUT/model2.json" --port $PORT; $RUN wait 3000 --port $PORT; dismiss; } >> "$OUT/setup.txt" 2>&1
( cd "$ET/simulation" && timeout 600 python3 tests/run_tests.py --port $PORT --out "$OUT/ocr" settings_pages ) > "$OUT/ocr.txt" 2>&1; CODE=$?
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
$RUN quit --port $PORT > /dev/null 2>&1
cat "$OUT/ocr.txt"; grep -oE '26\.[0-9.]+' "$OUT/setup.txt" | head -1
echo "::notice title=setpages steps::exit $CODE || $(grep -E 'QA OCR|FAIL|PASS|Error' "$OUT/ocr.txt" | tr '\n' '|' | head -c 3700)"
echo "::notice title=setpages log::$(grep -oE 'QA (PAGE|PANEL)[^"\\]*|[a-zA-Z/]*\.lua:[0-9]+:[^"\\]*|Max instructions[^"\\]*' "$OUT/log.json" | sort | uniq -c | tr '\n' '|' | head -c 3000)"
exit $CODE
