#!/usr/bin/env bash
# The paging check on its own (a few minutes): boots the pinned simulator with one build and
# made-up data, then runs page_check.sh. The upgrade run does the same after its install.
#   qa/sim/run_page_check.sh <ethos-tools dir> <radio> <dist/Wingman> <tag>
set -u
ET="${1:?ethos-tools}"; RADIO="${2:-X20RS}"; APP="${3:?dist}"; TAG="${4:-to}"
RUN="node $ET/simulation/run_wasm.js"
REL="${ETHOS_RELEASE-26.2.1}"
OUT="qa-sim-out/page-$TAG"; ST="qa-sim-radio/page-$TAG"; PORT=8771
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/documents"
cp -r "$APP" "$ST/scripts/Wingman"
$RUN --radio "$RADIO" ${REL:+--release $REL} --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }
  kill -0 $SIM 2>/dev/null || break
  sleep 5
done
[ $up = 1 ] || { echo "::error title=paging $TAG::did not start"; exit 1; }
sleep 5
$RUN touch 560 282 --port $PORT > /dev/null 2>&1; sleep 2
$RUN press RTN --port $PORT > /dev/null 2>&1
$RUN reload all --port $PORT > /dev/null 2>&1
$RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1
python3 - "$OUT/model.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m); m["name"] = "QA PLANE"
json.dump(m, open(sys.argv[1], "w"))
PY
qa/sim/page_check.sh "$ET" $PORT "$ST" "$OUT/model.json" "$OUT" "$TAG" > "$OUT/page.txt" 2>&1; CODE=$?
cat "$OUT/page.txt"
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
grep -qE '(attempt to|stack traceback|\.lua:[0-9]+:|failed to load|Max instructions)' "$OUT/log.json" && { echo "Lua error while paging" >> "$OUT/page.txt"; CODE=1; }
$RUN quit --port $PORT > /dev/null 2>&1; wait $SIM 2>/dev/null
python3 - "$OUT/page.txt" "$TAG" <<'PY'
import sys
t = open(sys.argv[1]).read().replace("\n", " || ")
for i in range(0, min(len(t), 9000), 3000):
    print("::notice title=paging %s %d::%s" % (sys.argv[2], i // 3000 + 1, t[i:i + 3000]))
PY
# the old build is expected to fail: it proves that the check sees the fault
if [ "$TAG" = old ]; then
  [ $CODE -ne 0 ] && exit 0
  echo "::error title=paging old::the check passes on 4.2.0, so it proves nothing"; exit 1
fi
exit $CODE
