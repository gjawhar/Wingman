#!/usr/bin/env bash
# Paging check (4.2.1; Gihad's X20RS, 2026-12-25): page away from Wingman and back, several
# times, and compare the settled Start screen with the first one, pixel by pixel. 4.2.0 drew
# Start too big for a moment on coming back and left a line under the plane's picture.
# Uses a made-up picture and model. The simulator must be running (called by the upgrade run).
#   qa/sim/page_check.sh <ethos-tools> <port> <radio root> <model.json> <out dir> <tag>
# Prints one line per layout set; exit 1 when a settled screen differs from the first one.
set -u
ET="$1"; PORT="$2"; ST="$3"; MODEL="$4"; OUT="$5"; TAG="$6"
RUN="node $ET/simulation/run_wasm.js"
mkdir -p "$ST/bitmaps/models"
BAD=0
python3 - "$MODEL" <<'PY'
import json, sys
m = json.load(open(sys.argv[1])); m = m.get("model", m)
print("model keys: %s; picture field: %s" % (" ".join(sorted(m))[:500],
      {k: v for k, v in m.items() if any(x in k.lower() for x in ("bitmap", "image", "pict", "icon"))}))
PY
for SET in other-page two-wingman; do
  python3 - "$MODEL" "$OUT/model-page-$SET.json" "$SET" "$ST/bitmaps/models/qaplane.bmp" <<'PY'
import json, sys
from PIL import Image, ImageDraw
im = Image.new("RGB", (480, 480), (60, 150, 255)); d = ImageDraw.Draw(im)
d.rectangle((220, 20, 260, 460), fill=(20, 30, 90)); d.rectangle((40, 160, 440, 230), fill=(230, 40, 40))
d.rectangle((130, 330, 350, 470), fill=(255, 160, 40)); im.save(sys.argv[4])
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["bitmap"] = "qaplane.bmp"
wm = {"key": "flcnt20", "title": False}
first = ({"key": "full_screen", "widgets": []} if sys.argv[3] == "other-page"
         else {"key": "full_screen_borderless", "widgets": [wm]})
m["screens"] = [first, {"key": "full_screen", "widgets": [dict(wm)]}]
json.dump(m, open(sys.argv[2], "w"))
PY
  $RUN applyModelJson "$OUT/model-page-$SET.json" --port $PORT > "$OUT/apply-page.json" 2>&1
  $RUN wait 6000 --port $PORT > /dev/null 2>&1
  grab() { $RUN screenshot "$OUT/pg-$TAG-$SET-$1.png" --port $PORT > /dev/null 2>&1; }
  same() { python3 - "$OUT/pg-$TAG-$SET-$1.png" "$OUT/pg-$TAG-$SET-$2.png" <<'PY'
import sys
from PIL import Image, ImageChops
a, b = [Image.open(f).convert("L") for f in sys.argv[1:]]
w, h = a.size; box = (0, int(h * 0.17), w, int(h * 0.87))
d = ImageChops.difference(a.crop(box), b.crop(box)).point(lambda v: 255 if v > 24 else 0)
sys.exit(0 if d.histogram()[255] <= 2000 else 1)
PY
  }
  page() { $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1
           case "$KEY" in swipe*) $RUN $KEY --port $PORT ;; *) $RUN press $KEY --port $PORT ;; esac > "$OUT/page-key.txt" 2>&1; }
  # the key that turns the page is not the same on every simulator: use the first that moves it
  TRIED=""; $RUN wait 4000 --port $PORT > /dev/null 2>&1; grab away-0
  for KEY in PAGE_DOWN PAGE_UP PAGE_DN PAGEDN PAGE_NEXT PAGE_PREV RIGHT PAGE "swipe 700 240 100 240"; do
    page; $RUN wait 2500 --port $PORT > /dev/null 2>&1; grab moved
    same away-0 moved || break
    TRIED="$TRIED [$KEY: $(tr '\n' ' ' < "$OUT/page-key.txt" | tail -c 160)]"; KEY=""
  done
  echo "$TAG $SET: page key '$KEY'"
  [ -n "$KEY" ] || { echo "$TAG $SET: no key turns the page; tried$TRIED; cli: $($RUN --help 2>&1 | grep -iE 'press|key|swipe|drag|page' | tr '\n' ' ' | head -c 700); src: $(grep -ohE "['\"]?[A-Z_]*PAGE[A-Z_]*['\"]?" $ET/simulation/*.js $ET/simulation/tests/*.py 2>/dev/null | sort -u | tr '\n' ' ' | head -c 300)"; BAD=1; continue; }
  $RUN wait 4000 --port $PORT > /dev/null 2>&1; $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; grab settled-0
  for i in 1 2 3 4; do
    page; $RUN wait 1500 --port $PORT > /dev/null 2>&1
    [ $i = 1 ] && grab away-1
    page
    for k in 1 2 3 4 5; do grab "early-$i-$k"; done
    $RUN wait 4000 --port $PORT > /dev/null 2>&1; $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; grab "settled-$i"
  done
  python3 - "$OUT" "$TAG" "$SET" <<'PY' || BAD=1
import glob, sys
from PIL import Image, ImageChops
out, tag, st = sys.argv[1:]
def load(n):
    im = Image.open("%s/pg-%s-%s-%s.png" % (out, tag, st, n)).convert("RGB")
    w, h = im.size
    return im.crop((0, int(h * 0.17), w, int(h * 0.87)))     # without the clock and the top bar
def diff(a, b):
    d = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
    return d.histogram()[255], d.getbbox()
try:
    ref = load("settled-0")
    away, _ = diff(ref, load("away-0"))
    res = [diff(ref, load("settled-%d" % i)) for i in range(1, 5)]
    early = [diff(ref, load("early-%d-%d" % (i, k)))[0] for i in range(1, 5) for k in range(1, 6)]
except Exception as e:
    print("%s %s: no result (%s)" % (tag, st, e)); sys.exit(1)
moved = away > 2000                                       # the page really changed
print("%s %s: page moved %s; settled differs from the first by %s px; early frames differ by %s px"
      % (tag, st, moved, [r[0] for r in res], early), "where", [r[1] for r in res if r[0]][:2])
sys.exit(0 if moved and max(r[0] for r in res) <= 20 else 1)
PY
done
exit $BAD
