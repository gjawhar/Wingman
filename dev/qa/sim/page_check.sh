#!/usr/bin/env bash
# Paging check (4.2.1; Gihad's X20RS, 2026-12-25): page away from Wingman and back, several
# times, and compare the settled Start screen with the first one, pixel by pixel. 4.2.0 drew
# Start too big for a moment on coming back and left a line under the plane's picture.
# Uses a made-up picture and model. The simulator must be running (called by the upgrade run).
#   qa/sim/page_check.sh <ethos-tools> <port> <radio root> <model.json> <out dir> <tag>
# Prints one line per layout set; exit 1 when a settled page differs from its first time.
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
d.rectangle((130, 330, 350, 470), fill=(255, 160, 40)); 
# written as Ethos keeps a model's picture: 16 bits a pixel, 565, bottom row first
import struct
w, h = im.size; px = im.load()
raw = b"".join(struct.pack("<%dH" % w, *[(r >> 3) << 11 | (g >> 2) << 5 | b >> 3 for r, g, b in (px[x, y] for x in range(w))])
               for y in range(h - 1, -1, -1))
open(sys.argv[4], "wb").write(b"BM" + struct.pack("<IHHI", 66 + len(raw), 0, 0, 66)
    + struct.pack("<IiiHHIIiiII", 40, w, h, 1, 16, 3, len(raw), 14524, 14524, 0, 0) + struct.pack("<III", 0xF800, 0x7E0, 0x1F) + raw)
m = json.load(open(sys.argv[1])); m = m.get("model", m)
m["bitmap"] = "qaplane.bmp"
wm = {"key": "flcnt20", "title": False}
first = ({"key": "full_screen", "widgets": []} if sys.argv[3] == "other-page"
         else {"key": "full_screen_borderless", "widgets": [wm]})
m["screens"] = [first, {"key": "full_screen", "widgets": [dict(wm)]}]
json.dump(m, open(sys.argv[2], "w"))
PY
  $RUN applyModelJson "$OUT/model-page-$SET.json" --port $PORT > "$OUT/apply-page.json" 2>&1
  $RUN wait 3000 --port $PORT > /dev/null 2>&1
  # Wingman looks for the picture once: restart it now that the model has one
  $RUN reload all --port $PORT > /dev/null 2>&1; $RUN wait 3000 --port $PORT > /dev/null 2>&1
  $RUN press ENTER --port $PORT > /dev/null 2>&1; sleep 1; $RUN press RTN --port $PORT > /dev/null 2>&1; sleep 1
  $RUN wait 9000 --port $PORT > /dev/null 2>&1
  grab() { $RUN resetBacklightTimer --port $PORT > /dev/null 2>&1; $RUN screenshot "$OUT/pg-$TAG-$SET-$1.png" --port $PORT > /dev/null 2>&1; }
  differ() { python3 - "$OUT/pg-$TAG-$SET-$1.png" "$OUT/pg-$TAG-$SET-$2.png" <<'PY'
import sys
from PIL import Image, ImageChops
a, b = [Image.open(f).convert("L") for f in sys.argv[1:]]
w, h = a.size; box = (0, int(h * 0.17), w, int(h * 0.87))      # without the clock and the top bar
d = ImageChops.difference(a.crop(box), b.crop(box)).point(lambda v: 255 if v > 24 else 0)
print(d.histogram()[255])
PY
  }
  go() { $RUN $1 --port $PORT > "$OUT/page-key.txt" 2>&1; }
  if [ $SET = other-page ]; then      # without the picture the check would prove little: red
    mkdir -p "$ST/macros"; cp qa/sim/macros/qa_picture.lua "$ST/macros/"
    $RUN startMacro /macros/qa_picture.lua 10000 --port $PORT > "$OUT/pic.json" 2>&1
    echo "$(grep -oE 'QA PICTURE[^"]*' "$OUT/pic.json" | tail -1)"
    grep -oE 'QA PICTURE[^"]*' "$OUT/pic.json" | grep -q 'file,480' || { echo "$TAG: the picture did not load"; BAD=1; }
  fi
  # a = the page shown first, b = the other one. Use the first way that turns the page and back.
  grab a-0; KEY=""; TRIED=""
  for PAIR in "press PAGE 100|press PAGE 100" "press PAGE 100|press PAGE 700" "press PAGE 700|press PAGE 100" \
              "swipe 100 240 700 240|swipe 700 240 100 240" "swipe 700 240 100 240|swipe 100 240 700 240" \
              "swipe 20 300 780 300|swipe 780 300 20 300" "swipe 780 300 20 300|swipe 20 300 780 300"; do
    grab a-0; go "${PAIR%|*}"; R1=$(tr '\n' ' ' < "$OUT/page-key.txt" | head -c 200)
    $RUN wait 5000 --port $PORT > /dev/null 2>&1; grab b-0; D1=$(differ a-0 b-0)
    go "${PAIR#*|}"; $RUN wait 5000 --port $PORT > /dev/null 2>&1; grab back; D2=$(differ b-0 back)
    TRIED="$TRIED [$PAIR: $D1, $D2 px, $R1]"
    [ "${D1:-0}" -gt 2000 ] && [ "${D2:-0}" -gt 2000 ] && { KEY="$PAIR"; break; }
  done
  [ -n "$KEY" ] || { echo "$TAG $SET: nothing turns the page; tried$TRIED"; BAD=1; continue; }
  A=""; B=""; E=""; WORST=0
  for i in 1 2 3 4; do
    for side in b a; do
      [ $side = b ] && go "${KEY%|*}" || go "${KEY#*|}"
      for k in 1 2 3; do grab "$side-early-$i-$k"; E="$E $(differ $side-0 $side-early-$i-$k)"; done
      $RUN wait 5000 --port $PORT > /dev/null 2>&1; grab "$side-$i"; D=$(differ $side-0 $side-$i)
      [ $side = a ] && A="$A $D" || B="$B $D"
      [ "${D:-99999}" -gt "$WORST" ] && WORST=${D:-99999}
    done
  done
  echo "$TAG $SET: page turned by '$KEY'; settled pages differ from the first time by: a$A, b$B px; right after turning (b, a, three frames each):$E px"
  [ "$WORST" -le 20 ] || BAD=1
  # the full screen page must be laid out for the full screen: 4.2.0 left its lower part empty,
  # because the smaller page's layout was drawn on it
  if [ $SET = two-wingman ]; then
    python3 - "$OUT" "$TAG" <<'PY' || BAD=1
import sys
from PIL import Image
out, tag = sys.argv[1:]; low = []
for n in ["b-0"] + ["b-%d" % i for i in range(1, 5)] + ["b-early-%d-1" % i for i in range(1, 5)]:
    im = Image.open("%s/pg-%s-two-wingman-%s.png" % (out, tag, n)).convert("L")
    w, h = im.size
    band = im.crop((0, int(h * 0.70), w, int(h * 0.80))); bg = im.getpixel((w - 2, h - 2))
    low.append(round(100 * sum(abs(v - bg) > 8 for v in band.getdata()) / (band.size[0] * band.size[1])))
print("%s two-wingman: lower part of the full screen page in use: %s %%" % (tag, low))
sys.exit(0 if min(low) >= 40 else 1)
PY
  fi
done
exit $BAD
