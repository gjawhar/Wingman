"""Prepares the simulator card the README's screenshots are taken from.

    python3 qa/readme_shots/make.py <dist/Wingman> <card folder> <flight|alarm|settings>

Writes a copy of the built app with the made-up flight of demo.lua wired in where the
sensors, switches and the timer come in (settings: real switches only), made-up history for
three planes dated up to today, and the plane's picture. Every value is made up.
"""
import os, random, shutil, struct, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
app, card, mode = sys.argv[1:4]
dst = os.path.join(card, "scripts", "Wingman")
shutil.rmtree(dst, ignore_errors=True)
shutil.copytree(app, dst)


def patch(name, pairs):
    p = os.path.join(dst, name)
    s = open(p, encoding="utf-8").read()
    for old, new in pairs:
        if s.count(old) != 1:
            sys.exit("%s: expected once, found %d times: %s" % (name, s.count(old), old))
        s = s.replace(old, new)
    open(p, "w", encoding="utf-8", newline="\n").write(s)


if mode == "settings":
    sw = "(function() local ok, s = pcall(system.getSource, %s) return ok and s or nil end)()"
    patch("cnt_core.lua", [("return { switch = nil, delay = 0,", "return { switch = %s, delay = 60," % (sw % '{ category = CATEGORY_SWITCH_POSITION, member = 2 }'))])
    patch("wm_host.lua", [("return { on = true, kill = nil,", "return { on = true, kill = %s," % (sw % '{ category = CATEGORY_SWITCH_POSITION, member = 15 }')),
                          ("timer = 0, fuel = nil,", "timer = 1, fuel = nil,")])
else:
    demo = open(os.path.join(HERE, "demo.lua"), encoding="utf-8").read().replace("@MODE@", mode)
    patch("wm_host.lua", [
        ("return function(M)\n", "return function(M)\n" + demo),
        ("sensors[k] = { src = nil, on = true, filled = false }", "sensors[k] = { src = M.demo.sensor[k], on = true, filled = true }"),
        ("return { on = true, kill = nil,", "return { on = true, kill = M.demo.kill,"),
        ("timer = 0, fuel = nil, tank = 0,", "timer = 1, fuel = M.demo.fuel, tank = 500,"),
        ('local st = storage.read("wmAt")', "local st = nil"),
        ("local ok, st = pcall(S.telSrc.state, S.telSrc)", "local ok, st = pcall(M.demo.telemetry.state)"),
        ("  if not S.sticks then\n    S.sticks = {}\n", "  if not S.sticks then\n    S.sticks, S.thrIdx = M.demo.sticks, 2\n    if true then return sticks() end\n"),
        ("local function sticks()", "local sticks\nfunction sticks()"),
    ])
    patch("cnt_core.lua", [("return { switch = nil, delay = 0,", "return { switch = M.demo and M.demo.count, delay = 20,"),
                           ("if stored.switch == nil and stored.at == nil then return false end", "if true then return false end")])
    p = os.path.join(dst, "wm_phase.lua")
    s = open(p, encoding="utf-8").read()
    assert s.count("model.getTimer") == 4
    open(p, "w", encoding="utf-8", newline="\n").write(s.replace("model.getTimer", "M.demo.getTimer"))

# ---- history: flights over the year, two of them today, the last twelve judged
rng = random.Random(4)
now = int(time.time())
DAY = 86400
data = os.path.join(card, "scripts", "FlightCountData")
shutil.rmtree(data, ignore_errors=True)
os.makedirs(data)
date = lambda ts: time.strftime("%Y-%m-%d", time.gmtime(ts))
names = [("M1", "AJ SLICK 103", 0), ("M2", "EXTRA 330", -11), ("M3", "EDGE 540", 8)]
index = ["# Flight Counter 2 models: key,file,rxid,name,created,v1"]
for key, name, off in names:
    index.append("%s,%s,%s,%s,%s," % (key, "model00.bin" if key == "M1" else key.lower() + ".bin",
                                    "0|0" if key == "M1" else "1|" + key[1], name, date(now - 330 * DAY)))
    days = sorted(rng.sample(range(2, 320), 34))[::-1]
    flights = [now - d * DAY + k * 2400 for d in days for k in range(rng.choice((2, 2, 3)))]
    if key == "M1":
        midnight = now - now % DAY
        flights += [max(midnight + 60, now - 5400), max(midnight + 120, now - 2700)]
    open(os.path.join(data, key + ".csv"), "w", newline="\n").write(
        "".join("%d,%s,f,1,\n" % (t, date(t)) for t in flights))
    rows = ["%d,sensor,ftRpm,4.0 full-throttle rule" % (flights[-14])]
    for i, t in enumerate(flights[-13:]):
        t1 = 219 + off + (i * 5) % 7
        t2 = 264 + off + (i * 7) % 11
        vals = [t1, t2, t2 - t1, 6280 + off * 9 + (i * 37) % 70, 6750 + off * 11 + (i * 53) % 80, "%.2f" % (0.05 + (i % 4) / 100),
                94 + i % 4, 95 + i % 4, -61 + i % 5, -56 + i % 5]
        rows.append("%d,flight,1,%d,%s,,,kill,%d,0," % (t, 400 + (i * 41) % 90, ",".join(map(str, vals)), 60 + i))
    open(os.path.join(data, key + "_wm.csv"), "w", newline="\n").write("\n".join(rows) + "\n")
open(os.path.join(data, "models.csv"), "w", newline="\n").write("\n".join(index) + "\n")

# ---- the picture, as Ethos keeps it: 16 bits a pixel, 565, bottom row first
from PIL import Image
im = Image.open(os.path.join(HERE, "plane.png")).convert("RGB")
w, h = im.size
px = im.load()
raw = b"".join(struct.pack("<%dH" % w, *[(r >> 3) << 11 | (g >> 2) << 5 | b >> 3 for r, g, b in (px[x, y] for x in range(w))])
               for y in range(h - 1, -1, -1))
os.makedirs(os.path.join(card, "bitmaps", "models"), exist_ok=True)
open(os.path.join(card, "bitmaps", "models", "slick.bmp"), "wb").write(
    b"BM" + struct.pack("<IHHI", 66 + len(raw), 0, 0, 66) + struct.pack("<IiiHHIIiiII", 40, w, h, 1, 16, 3, len(raw), 14524, 14524, 0, 0)
    + struct.pack("<III", 0xF800, 0x7E0, 0x1F) + raw)
print("card ready: %s, %s" % (card, mode))
