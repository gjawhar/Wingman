#!/usr/bin/env bash
# Receiver power from telemetry on real firmware (4.5.0): the Start page's button is green while
# sensor frames arrive, stays green through drops that Ethos reports for about 1.2 s, and goes grey when they stop.
#   qa/sim/power_check.sh <ethos-tools dir> <radio> <dist/Wingman> <tag>
# tag old = a build before 4.5.0: it must fail here, or the check proves nothing.
set -u
ET="${1:?ethos-tools}"; RADIO="${2:-X20RS}"; APP="${3:?dist}"; TAG="${4:-new}"
RUN="node $ET/simulation/run_wasm.js"
REL="${ETHOS_RELEASE-26.2.1}"
OUT="qa-sim-out/power-$TAG"; ST="qa-sim-radio/power-$TAG"; PORT=8773
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/documents" "$ST/macros"
cp -r "$APP" "$ST/scripts/Wingman"; cp qa/sim/macros/qa_power.lua "$ST/macros/"
$RUN --radio "$RADIO" ${REL:+--release $REL} --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }
  kill -0 $SIM 2>/dev/null || break
  sleep 5
done
[ $up = 1 ] || { echo "::error title=power $TAG::did not start"; exit 1; }
sleep 5
dismiss() { $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1; }
$RUN touch 560 282 --port $PORT > /dev/null 2>&1; sleep 2
$RUN press RTN --port $PORT > /dev/null 2>&1
$RUN reload all --port $PORT > /dev/null 2>&1; dismiss
$RUN getInformation --port $PORT > "$OUT/info.json" 2>&1
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1
python3 - "$OUT/model.json" "$OUT/model-power.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m); m["name"] = "QA PLANE"
# frames are ignored while the internal module is off
m["modulesType"] = [12, -1]
m["rf"]["modules"][0] = {"enable": True, "type": 12, "protocol": 0, "frequency": 0, "rawFlags": 0, "channelsStart": 0,
    "channelsCount": 16, "power": 0, "registrationId": "QA", "failsafeMode": 1, "settingsType": "access", "receivers": [],
    "bands": [{"enable": 1, "antenna": 0, "power": 0}, {"enable": 1, "antenna": 0, "power": 0}], "tandemFlexMode": 0,
    "racingModeActiveCondition": None}
m["screens"] = [{"key": "full_screen_borderless", "widgets": [{"key": "flcnt20", "title": False}]}]
json.dump(m, open(sys.argv[2], "w"))
PY
$RUN applyModelJson "$OUT/model-power.json" --port $PORT > "$OUT/apply.json" 2>&1
$RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
$RUN wait 8000 --port $PORT > /dev/null 2>&1
$RUN getModelJson "$OUT/model-after.json" --port $PORT > /dev/null 2>&1
$RUN startMacro /macros/qa_power.lua 120000 --port $PORT > "$OUT/macro.json" 2>&1
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
cp "$ST"/documents/power-*.png "$OUT/" 2>/dev/null
python3 - "$OUT" "$TAG" > "$OUT/power.txt" <<'PY'
import glob, json, re, sys
from PIL import Image
out, tag = sys.argv[1:]
log = open(out + "/log.json").read() + open(out + "/macro.json").read()
said = re.search(r"QA POWER[^\"\\]*", log)
said = said.group(0) if said else "no answer: " + open(out + "/macro.json").read()[:600]
print(said)
bad = []
want = {"0-none": 0, "1-on": 1, "2-drop1": 1, "2-drop2": 1, "2-drop3": 1, "2-drop4": 1, "3-back": 1, "4-gone": 0, "5-again": 1}
for name, on in want.items():
    try: im = Image.open("%s/power-%s.png" % (out, name)).convert("RGB")
    except Exception as e: bad.append("%s: %s" % (name, e)); continue
    r, g, b = im.getpixel((im.size[0] * 60 // 100, im.size[1] * 30 // 100))    # inside the button, clear of its words
    green = g > r + 60 and g > b + 60
    print("%s: %s (%d,%d,%d)" % (name, "green" if green else "grey", r, g, b))
    if green != bool(on): bad.append("%s should be %s" % (name, "green" if on else "grey"))
m = re.search(r"reads-without-link=(\d+)", said)
if not m or int(m.group(1)) == 0: bad.append("the drops never reached Ethos's own telemetry state, so they prove nothing")
if "1-on=true" not in said or "4-gone=false" not in said: bad.append("the frames did not switch Ethos's telemetry on and off")
if re.search(r"(attempt to|stack traceback|\.lua:[0-9]+:|failed to load|Max instructions)", log): bad.append("Lua error in the log")
if not re.search("26", open(out + "/info.json").read()): bad.append("no firmware version read")
print("firmware: " + " ".join(open(out + "/info.json").read().split())[:300])
print("RESULT " + ("; ".join(bad) or "all as expected"))
sys.exit(1 if bad else 0)
PY
CODE=$?
cat "$OUT/power.txt"
[ $CODE = 0 ] || { echo "apply: $(head -c 400 "$OUT/apply.json")"; python3 -c "
import json,sys; m=json.load(open('$OUT/model-after.json')); m=m.get('model',m); print('rf after:', json.dumps(m.get('rf'))[:700], 'telemetry:', json.dumps(m.get('telemetry'))[:500])"; } | tee -a "$OUT/power.txt"
$RUN quit --port $PORT > /dev/null 2>&1; wait $SIM 2>/dev/null
echo "::notice title=power $TAG::$(tr '\n' '|' < "$OUT/power.txt" | head -c 3500)"
if [ "$TAG" = old ]; then
  [ $CODE -ne 0 ] && grep -q "1-on should be green" "$OUT/power.txt" && ! grep -q "did not switch\|never reached" "$OUT/power.txt" && exit 0
  echo "::error title=power old::the old build did not fail the way it should, so this check proves nothing"; exit 1
fi
exit $CODE
