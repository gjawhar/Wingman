"""Renders Flight Count's BUILT folder with the counter part of harness/render.lua
(scenes A-I: idle, counting, just logged, counted, no switch, unreadable log,
install day, months later, v1 pre-fill, settings page) to harness/out-fc/.

    python3 tools/build.py flightcount && python3 harness/fc_render.py
    python3 harness/fc_render.py --ref wingman    # same scenes from Wingman/ (3.1.0, assistant off)
    python3 harness/fc_render.py --ref fc2 DIR     # same scenes from Flight Counter 2.0.1 sources in DIR

The scenes and the lcd mock are render.lua's own, so the SVGs compare byte for byte
with qa/snapshots/wingman-3.1.0 (qa/snapshot_check.py --set flightcount-4.0.0).
"""
import os
import sys

import lupa.lua54 as lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(ROOT, "harness", "render.lua"), encoding="utf-8").read()
cut = src.index("-- W: Wingman on")
tail = src[src.index("-- index page"):]
src = src[:cut] + tail
src = src.replace('assert(REG and REG.key == "flcnt20", "widget not registered")',
                  'assert(REG and REG.key, "widget not registered")')
src = src.replace("  CORE = m.core\n", "  CORE = m.core or (m.M and m.M.core)\n")
assert "m.M and m.M.core" in src

args = sys.argv[1:]
if args[:2] == ["--ref", "wingman"]:
    app_dir, out = os.path.join(ROOT, "Wingman"), os.path.join(ROOT, "harness", "out-ref-wingman")
elif args[:2] == ["--ref", "fc2"]:
    app_dir, out = os.path.abspath(args[2]), os.path.join(ROOT, "harness", "out-ref-fc2")
else:
    app_dir, out = os.path.join(ROOT, "dist", "FlightCount4"), os.path.join(ROOT, "harness", "out-fc")
os.makedirs(out, exist_ok=True)
for f in os.listdir(out):
    if f.endswith(".svg"):
        os.remove(os.path.join(out, f))
os.chdir(app_dir)
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
try:
    lua.eval('function(s, out) return assert(load(s, "render.lua"))(out) end')(src, out)
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
