"""Renders design's extra 3.1.0 shots (design/render-extra-shots.lua: the live screen,
a standard-layout detail page and the Flight Count pages at both layouts) into
harness/out/, so qa/snapshots holds every 3.1.0 screen in one checked set.

    python3 harness/render.py && python3 qa/render_extra.py && python3 qa/snapshot_check.py
"""
import os, sys
try:
    import lupa.lua54 as lupa
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "harness", "out")
os.makedirs(OUT, exist_ok=True)
# --dist renders the built 4.x app (python3 tools/build.py wingman) into harness/out-dist
DIST = "--dist" in sys.argv
if DIST:
    sys.argv.remove("--dist")
    OUT = os.path.join(ROOT, "harness", "out-dist") if len(sys.argv) < 2 else OUT
    os.makedirs(OUT, exist_ok=True)
os.chdir(os.path.join(ROOT, "dist", "Wingman") if DIST else os.path.join(ROOT, "Wingman"))
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
src = open(os.path.join(ROOT, "design", "render-extra-shots.lua"), encoding="utf-8").read()
try:
    lua.eval('function(s, out) return assert(load(s, "render-extra-shots.lua"))(out) end')(src, OUT)
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
