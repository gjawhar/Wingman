#!/usr/bin/env bash
# A sensor row set to none through Ethos's own picker stays empty (4.6.0): empty it, reload the
# scripts, open settings again (which searches), then pick the sensor again.
#   qa/sim/sensor_none_check.sh <ethos-tools dir> <radio> <dist/Wingman> <tag>
# tag old = 4.5.0: it must fail here (it kept "---" as a sensor).
set -u
ET="${1:?ethos-tools}"; RADIO="${2:-X20RS}"; APP="${3:?dist}"; TAG="${4:-new}"
RUN="node $ET/simulation/run_wasm.js"
REL="${ETHOS_RELEASE-26.2.1}"
OUT="qa-sim-out/sensors-$TAG"; ST="qa-sim-radio/sensors-$TAG"; PORT=8775
export QA_ROW="Receiver voltage"; [ "$TAG" = old ] && export QA_ROW="Voltage sag"      # its name before 4.6.0
rm -rf "$OUT" "$ST"; mkdir -p "$OUT" "$ST/scripts" "$ST/documents" "$ST/macros"
cp -r "$APP" "$ST/scripts/Wingman"; cp qa/sim/macros/qa_sensors.lua "$ST/macros/"
$RUN --radio "$RADIO" ${REL:+--release $REL} --root-directory "$ST" --serve --port $PORT --shots-dir "$OUT" > "$OUT/sim.log" 2>&1 &
SIM=$!
up=0
for i in $(seq 1 90); do
  $RUN status --port $PORT 2>/dev/null | grep -q '"ok": *true' && { up=1; break; }
  kill -0 $SIM 2>/dev/null || break
  sleep 5
done
[ $up = 1 ] || { echo "::error title=sensors $TAG::did not start"; exit 1; }
sleep 5
dismiss() { $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1; }
$RUN touch 560 282 --port $PORT > /dev/null 2>&1; sleep 2
$RUN press RTN --port $PORT > /dev/null 2>&1
$RUN reload all --port $PORT > /dev/null 2>&1; dismiss
$RUN getInformation --port $PORT > "$OUT/info.json" 2>&1
$RUN getModelJson "$OUT/model.json" --port $PORT > /dev/null 2>&1
python3 - "$OUT/model.json" "$OUT/model-sensors.json" 2> "$OUT/telemetry.txt" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m); m["name"] = "QA PLANE"
# frames are ignored while the internal module is off
m["modulesType"] = [12, -1]
m["rf"]["modules"][0] = {"enable": True, "type": 12, "protocol": 0, "frequency": 0, "rawFlags": 0, "channelsStart": 0,
    "channelsCount": 16, "power": 0, "registrationId": "QA", "failsafeMode": 1, "settingsType": "access", "receivers": [],
    "bands": [{"enable": 1, "antenna": 0, "power": 0}, {"enable": 1, "antenna": 0, "power": 0}], "tandemFlexMode": 0,
    "racingModeActiveCondition": None}
m["screens"] = [{"key": "full_screen", "widgets": [{"key": "flcnt20", "title": False}]}]
# the frames alone make no sensors (discovery is a page of its own): they are put in the model
def sensor(app, name, unit, dec):
    return {"key": {"type": "sport", "module": 0, "band": 0, "rx": 0, "physId": 0x18, "appId": app, "subId": 0}, "name": name,
            "displayUnit": unit, "displayDecimals": dec, "writeLogs": False, "ratio": 0, "offset": 0, "autoOffset": False, "sensorLostWarningDelay": 0, "resetCondition": m["timers"][0]["resetCondition"]}
print("QA telemetry before:", json.dumps(m.get("telemetry"))[:300], file=sys.stderr)
m.setdefault("telemetry", {"competition": False})["sensors"] = [sensor(0xF104, "RxBatt", 2, 2)]
json.dump(m, open(sys.argv[2], "w"))
PY
$RUN applyModelJson "$OUT/model-sensors.json" --port $PORT > "$OUT/apply.json" 2>&1
$RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
$RUN wait 8000 --port $PORT > /dev/null 2>&1
$RUN getModelJson "$OUT/model-after.json" --port $PORT > /dev/null 2>&1
$RUN startMacro /macros/qa_sensors.lua 60000 --port $PORT > "$OUT/macro.json" 2>&1
$RUN getLog --port $PORT > "$OUT/log-macro.json" 2>&1
note() { echo "$*"; echo "$*" >> "$OUT/sensors.txt"; }
note "$(head -c 400 "$OUT/telemetry.txt") apply: $(tr -d '\n' < "$OUT/apply.json" | head -c 400)"
note "$(grep -ohE 'QA SENSORS[^"]*' "$OUT/log-macro.json" "$OUT/macro.json" | tail -1)"
$RUN wait 3000 --port $PORT > /dev/null 2>&1
cp qa/sim/tests/test_*.py "$ET/simulation/tests/"
FAIL=0; BROKE=""
for STEP in clear still again; do
  ( cd "$ET/simulation" && QA_STEP=$STEP timeout 600 python3 tests/run_tests.py --port $PORT --out "$OLDPWD/$OUT/ocr-$STEP" wingman_sensor_none ) > "$OUT/ocr-$STEP.txt" 2>&1
  CODE=$?
  note "$STEP: exit $CODE $(grep -E 'QA ROW|QA OCR (picker|after the pick)|[Ff]ail' "$OUT/ocr-$STEP.txt" | tr '\n' ' ' | head -c 1500)"
  [ $CODE = 0 ] || { FAIL=1; BROKE=$STEP; note "$STEP tail: $(tail -5 "$OUT/ocr-$STEP.txt" | tr '\n' ' ' | head -c 500)"; break; }
  $RUN wait 2000 --port $PORT > /dev/null 2>&1
  $RUN reload all --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1; dismiss
  $RUN wait 10000 --port $PORT > /dev/null 2>&1
done
$RUN getLog --port $PORT > "$OUT/log.json" 2>&1
LUAERR='(attempt to|stack traceback|\.lua:[0-9]+:|failed to load|settings error|Max instructions)'
grep -qE "$LUAERR" "$OUT/log.json" && { FAIL=1; note "Lua error: $(grep -oE "[^\"]{0,120}$LUAERR[^\"]{0,160}" "$OUT/log.json" | head -3)"; }
find "$OUT" -path '*ocr-*' -name '*.png' -exec cp {} "$OUT/" \; 2>/dev/null
$RUN quit --port $PORT > /dev/null 2>&1; wait $SIM 2>/dev/null
echo "::notice title=sensors $TAG::$(tr '\n' '|' < "$OUT/sensors.txt" | head -c 3900)"
if [ "$TAG" = old ]; then
  # 4.5.0 kept Ethos's "---" as if it were a sensor: its emptied row reads "0", never "Not set"
  [ "$BROKE" = clear ] && grep -q "the emptied row does not say Not set: \['ON', '0'\]" "$OUT/ocr-clear.txt" && exit 0
  echo "::error title=sensors old::4.5.0 did not fail at its emptied row (${BROKE:-passed}), so this check proves nothing"; exit 1
fi
exit $FAIL
