#!/usr/bin/env bash
# Flight Count 4.0.0 on the FrSky Ethos WASM simulator (real firmware), beside Wingman 3.1.0.
#   python3 tools/build.py flightcount && qa/sim/run_sim_fc.sh <ethos-tools dir> [radio] [dataset]
# Installs dist/FlightCount4 and Wingman/ (3.1.0) together on one radio with a dataset's
# FlightCountData, places Flight Count's widget (key flcnt40) in each layout and beside a
# Wingman widget, counts a flight with qa_fc_probe.lua, and fails on a Lua error, a widget
# that did not register or draw, or a probe step that failed.
set -u
ET="${1:?ethos-tools dir}"; RADIO="${2:-X20RS}"; SEED="${3:-qa/datasets/out/shaped_like_gihad}"
RUN="node $ET/simulation/run_wasm.js"
# Pinned firmware (QA 2026-12-24): run_wasm takes the NEWEST release by default, and 26.2.2
# arriving mid-cycle looked like an app fault. ETHOS_RELEASE= (empty) runs the newest.
REL="${ETHOS_RELEASE-26.2.1}"; [ "$REL" = newest ] && REL=""; RELARG=""; [ -n "$REL" ] && RELARG="--release $REL"
TAG="${FC_TAG:-}"   # a second run in the same job (the 1,000-flight worst case) gets its own folders
OUT="qa-sim-out/fc-$RADIO${TAG:+-$TAG}"; ST="qa-sim-radio/fc-$RADIO${TAG:+-$TAG}"
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/macros" "$ST/documents"
FC_SRC="${FC_SRC:-dist/FlightCount4}"   # Wingman repo: qa/fixtures/FlightCount-4.0.0 (frozen)
WM_SRC="${WM_SRC:-Wingman}"             # Wingman repo: dist/Wingman (this build)
[ -d "$FC_SRC" ] || { echo "no $FC_SRC: build first"; exit 1; }
mkdir -p "$ST/scripts/FlightCount4" && cp -r "$FC_SRC"/. "$ST/scripts/FlightCount4/"
ALONE="${FC_ALONE:-}"   # 1: Flight Count alone (its own worst case, without Wingman 3.1.0's known limits)
[ -n "$ALONE" ] || { mkdir -p "$ST/scripts/Wingman" && cp -r "$WM_SRC"/. "$ST/scripts/Wingman/"; }
cp qa/sim/macros/*.lua "$ST/macros/"
if [ -d "$SEED/scripts/FlightCountData" ]; then
  cp -r "$SEED/scripts/FlightCountData" "$ST/scripts/"
  python3 - "$ST/scripts/FlightCountData/models.csv" <<'PY'
import sys
p = sys.argv[1]; out = []
for l in open(p).read().splitlines():
    f = l.split(",")
    if f[0] == "M1":
        f[1], f[2] = "model00.bin", "0|0"; l = ",".join(f)
    out.append(l)
open(p, "w").write("\n".join(out) + "\n")
PY
  echo "seeded from $SEED"
fi
PORT=8766
FAILS=""
step() { echo "== $*"; }
note() { echo "$*"; echo "$*" >> "$OUT/summary.txt"; }
shot() { $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; $RUN wait 2500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; $RUN wait 1500 --port $PORT > /dev/null 2>&1
         $RUN screenshot "$OUT/$1.png" --port $PORT > /dev/null 2>&1; }
dismiss() { $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1; }

step "start $RADIO"
$RUN --radio "$RADIO" $RELARG --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  if $RUN status --port $PORT > "$OUT/status.json" 2>/dev/null && grep -q '"ok": *true' "$OUT/status.json"; then up=1; break; fi
  if ! kill -0 $SIM 2>/dev/null; then break; fi
  sleep 5
done
[ $up = 1 ] || { note "did not start: $(tail -c 300 "$OUT/sim.log" | tr '\n' ' ')"; exit 1; }
$RUN getInformation --port $PORT > "$OUT/info.json" 2>&1
note "info: $(tr -d '\n' < "$OUT/info.json" | head -c 300)"
sleep 5
$RUN touch 560 282 --port $PORT > /dev/null 2>&1; sleep 2
$RUN press RTN --port $PORT > /dev/null 2>&1
$RUN reload all --port $PORT > /dev/null 2>&1
dismiss
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1

step "place Flight Count in each layout, and beside Wingman"
n=1
LAYOUTS="full_screen full_screen_borderless 2x1 both"; [ -n "$ALONE" ] && LAYOUTS="full_screen full_screen_borderless 2x1"
for LAYOUT in $LAYOUTS; do
  python3 - "$OUT/model.json" "$OUT/model-$LAYOUT.json" "$LAYOUT" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
lay = sys.argv[3]
m["name"] = "QA PLANE"
if lay == "both":
    ws = [{"key": "flcnt40", "title": False}, {"key": "flcnt20", "title": False}]
    lay = "2x1"
elif lay == "2x1":
    ws = [{"key": "flcnt40", "title": False}, {"key": "flcnt40", "title": False}]
else:
    ws = [{"key": "flcnt40", "title": False}]
m["screens"] = [{"key": lay, "widgets": ws}]
json.dump(m, open(sys.argv[2], "w"))
PY
  $RUN applyModelJson "$OUT/model-$LAYOUT.json" --port $PORT > "$OUT/apply-$LAYOUT.json" 2>&1
  note "apply $LAYOUT: $(tr -d '\n' < "$OUT/apply-$LAYOUT.json" | head -c 160)"
  $RUN wait 5000 --port $PORT > /dev/null 2>&1
  shot "fc-0$n-$LAYOUT"
  n=$((n+1))
done

step "count a flight with the installed modules (qa_fc_probe.lua)"
$RUN startMacro /macros/qa_fc_probe.lua 120000 --port $PORT > "$OUT/macro.json" 2>&1
$RUN wait 2000 --port $PORT > /dev/null 2>&1
shot "fc-05-after-count"
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
python3 - "$OUT/log.json" "$OUT/summary.txt" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1])); lines = d.get("lines") or d.get("log") or []
except Exception as e:
    lines = ["could not parse getLog: %s" % e]
qa = [l if isinstance(l, str) else json.dumps(l) for l in lines]
with open(sys.argv[2], "a") as f:
    for l in qa:
        if "QA fc" in l or "rror" in l:
            print(l[:300]); f.write(l[:600] + "\n")
PY
$RUN readFile /scripts/FlightCountData/diag.csv --port $PORT > "$OUT/diag.json" 2>&1
note "diag.csv tail: $(tr -d '\n' < "$OUT/diag.json" | tail -c 900)"
$RUN quit --port $PORT > /dev/null 2>&1
wait $SIM 2>/dev/null

LUAERR='(attempt to|stack traceback|\.lua:[0-9]+:|failed to load|settings error)'
grep -qE "$LUAERR" "$OUT/log.json" && FAILS="$FAILS lua-error-in-log"
grep -q "Max instructions" "$OUT/log.json" && FAILS="$FAILS instruction-limit-hit"
note "instruction-limit lines: $(grep -oE '[^"]{0,60}Max instructions[^"]{0,40}' "$OUT/log.json" | head -3 | tr '\n' ' ')"
for s in load core count; do grep -q "QA fc $s ok" "$OUT/summary.txt" || FAILS="$FAILS probe-$s"; done
grep -q "Flight Count 4.0.0" "$OUT/diag.json" || FAILS="$FAILS no-diag-row-from-the-widget"
SHOTS="fc-01-full_screen fc-03-2x1 fc-04-both"; [ -n "$ALONE" ] && SHOTS="fc-01-full_screen fc-03-2x1"
for s in $SHOTS; do [ -s "$OUT/$s.png" ] || FAILS="$FAILS no-shot-$s"; done
python3 - "$OUT/summary.txt" "$RADIO${TAG:+-$TAG}" <<'PY'
import sys
t = open(sys.argv[1]).read().replace("\n", " || ")
for i in range(0, min(len(t), 18000), 3000):
    print("::notice title=fc simulator %s %d::%s" % (sys.argv[2], i // 3000 + 1, t[i:i + 3000]))
PY
if [ -n "$FAILS" ]; then echo "::error title=fc simulator $RADIO${TAG:+-$TAG}::failed:$FAILS"; exit 1; fi
echo "::notice title=fc simulator $RADIO${TAG:+-$TAG} result::all Flight Count simulator checks passed"
