"""Renders every Flight Counter 2 layout/state to harness/out/*.svg + index.html.

    python3 harness/render.py
    (serve harness/out over http to view; the Browser pane can't screenshot file://)
"""
import os
import sys

try:
    import lupa.lua54 as lupa   # the radio runs Lua 5.4; plain `import lupa` is 5.5
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "harness", "out")
os.makedirs(OUT, exist_ok=True)
# --dist renders the built 4.x app (python3 tools/build.py wingman) into harness/out-dist
DIST = "--dist" in sys.argv
if DIST:
    sys.argv.remove("--dist")
    OUT = os.path.join(ROOT, "harness", "out-dist") if len(sys.argv) < 2 else OUT
    os.makedirs(OUT, exist_ok=True)
os.chdir(os.path.join(ROOT, "dist", "Wingman") if DIST else os.path.join(ROOT, "Wingman"))
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
src = open(os.path.join(ROOT, "harness", "render.lua"), encoding="utf-8").read()
try:
    lua.eval('function(s, out) return assert(load(s, "render.lua"))(out) end')(src, OUT)
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
