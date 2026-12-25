#!/usr/bin/env bash
# Restart check (2026-12-25): does a placed widget come back after Ethos restarts?
# On simulated 26.2.2 Wingman sometimes stayed blank, with "create() error: attempt to call a
# number value" on every frame. Runs a list of steps and counts those lines after each one.
#   qa/sim/restart_check.sh <ethos-tools> <radio> <tag> "<folder=source ...>" "<widget keys>" "<steps>" [dataset]
# Steps: place (put the widgets on the home screen), clear (take them off), probe / measure / empty (run a macro),
#        reload (as after a power cycle), scripts (reload scripts), restart (stop and start the simulator),
#        wait. Exit 1 when any step logs the fault. The full log is printed at the end.
set -u
ET="$1"; RADIO="$2"; TAG="$3"; APPS="$4"; KEYS="$5"; STEPS="$6"; SEED="${7:-}"
RUN="node $ET/simulation/run_wasm.js"; PORT=8767
REL="${ETHOS_RELEASE-26.2.1}"; [ "$REL" = newest ] && REL=""; RELARG=""; [ -n "$REL" ] && RELARG="--release $REL"
OUT="qa-sim-out/restart-$TAG"; ST="qa-sim-radio/restart-$TAG"
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/macros" "$ST/documents"
for a in $APPS; do mkdir -p "$ST/scripts/${a%%=*}"; cp -r "${a#*=}"/. "$ST/scripts/${a%%=*}/"; done
[ -n "$SEED" ] && cp -r "$SEED/scripts/FlightCountData" "$ST/scripts/"
cp qa/sim/macros/*.lua copy/tools/firmware_checks.lua "$ST/macros/"
echo 'print("QA empty macro")' > "$ST/macros/empty.lua"
FAULT='attempt to call|create\(\) error|Max instructions|stack traceback'
r() { $RUN "$@" --port $PORT; }
start() {
  $RUN --radio "$RADIO" $RELARG --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" >> "$OUT/sim.log" 2>&1 &
  SIM=$!; NX=1
  for i in $(seq 1 120); do r status 2>/dev/null | grep -q '"ok": *true' && return 0; kill -0 $SIM 2>/dev/null || break; sleep 2; done
  echo "did not start: $(tail -c 400 "$OUT/sim.log")"; exit 1
}
# every new log line, 200 at a time; stops after 1,000 so a flood can't hold it
drain() {
  : > "$OUT/new.txt"
  for i in 1 2 3 4 5; do
    r getLog $NX > "$OUT/lp.json" 2>/dev/null
    read -r NX MORE < <(python3 - "$OUT/lp.json" "$OUT/new.txt" "$NX" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1])); L = d.get("lines", [])
    open(sys.argv[2], "a").write("".join(l + "\n" for l in L)); print(d.get("next", sys.argv[3]), d.get("more", False))
except Exception: print(sys.argv[3], False)
PY
)
    [ "$MORE" = True ] || break
  done
  { echo "--- $1"; cat "$OUT/new.txt"; } >> "$OUT/log.txt"
}
BAD=0; N=0
report() {
  drain "$1"; c=$(grep -cE "$FAULT" "$OUT/new.txt")
  echo "STEP $N $1: fault lines $c, creates $(grep -c 'TINY create' "$OUT/new.txt")"; [ "$c" -gt 0 ] && BAD=1; N=$((N+1))
}
dismiss() { r press ENTER; sleep 1; r press RTN; sleep 1; }
start; r getInformation | tr -d '\n' | grep -oE '"(board|version|gitHash)":"[^"]*"' | tr '\n' ' '; echo
sleep 3; r touch 560 282 > /dev/null 2>&1; sleep 1; r press RTN > /dev/null 2>&1
r reload all > /dev/null 2>&1; dismiss > /dev/null 2>&1
report first-start
r getModelJson "$OUT/model.json" > /dev/null 2>&1
python3 - "$OUT/model.json" "$OUT/placed.json" $KEYS <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m); m["name"] = "QA PLANE"
m["screens"] = [{"key": "full_screen", "widgets": [{"key": k, "title": False}]} for k in sys.argv[3:]]
json.dump(m, open(sys.argv[2], "w"))
m["screens"] = [{"key": "full_screen", "widgets": []}]
json.dump(m, open(sys.argv[2].replace("placed", "cleared"), "w"))
PY
for s in $STEPS; do
  case $s in
    place) r applyModelJson "$OUT/placed.json" > /dev/null 2>&1 ;;
    clear) r applyModelJson "$OUT/cleared.json" > /dev/null 2>&1 ;;
    probe|measure) r startMacro /macros/qa_$s.lua 60000 > /dev/null 2>&1 ;;
    empty) r startMacro /macros/empty.lua 60000 > /dev/null 2>&1 ;;
    reload) r reload all > /dev/null 2>&1 ;;
    scripts) r reload scripts > /dev/null 2>&1 ;;
    restart) r quit > /dev/null 2>&1; wait $SIM 2>/dev/null; start ;;
    wait) r wait 8000 > /dev/null 2>&1 ;;
  esac
  r wait 3000 > /dev/null 2>&1; report "$s"
done
r screenshot "$OUT/end.png" > /dev/null 2>&1
r quit > /dev/null 2>&1; wait $SIM 2>/dev/null
echo "=== log (repeats of the fault folded)"
sed -E 's/^([0-9]+) attempt to call/attempt to call/' "$OUT/log.txt" | uniq -c | cut -c1-260 | head -700
[ $BAD = 0 ] && echo "RESULT $TAG: clean" || echo "RESULT $TAG: FAULT"
exit $BAD
