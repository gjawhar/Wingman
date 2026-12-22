"""Runs harness/wm_smoke.lua (the whole widget under a fake Ethos) with a real Lua.

    pip3 install lupa
    python3 harness/wm_smoke.py
"""
import os
import sys

try:
    import lupa.lua54 as lupa   # the radio runs Lua 5.4; plain `import lupa` is 5.5
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# --dist runs the same checks against the built 4.x app (python3 tools/build.py wingman)
DIST = "--dist" in sys.argv
os.chdir(os.path.join(ROOT, "dist", "Wingman") if DIST else os.path.join(ROOT, "Wingman"))
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
if DIST:
    lua.execute("DIST_MODE = true")
test = open(os.path.join(ROOT, "harness", "wm_smoke.lua"), encoding="utf-8").read()
try:
    lua.execute(test)
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
