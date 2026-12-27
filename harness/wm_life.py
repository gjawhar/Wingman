"""Whole days with Wingman on one card (harness/wm_life.lua): counts, plane changes, card trouble.

    python3 tools/build.py wingman && python3 harness/wm_life.py
"""
import os
import sys

os.environ["TZ"] = "UTC"
import lupa.lua54 as lupa   # the radio runs Lua 5.4

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(os.path.dirname(HERE), "dist", "Wingman", "")
if not os.path.isdir(DIST):
    sys.exit("no dist/Wingman: run python3 tools/build.py wingman first")
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
lua.globals().DIST = DIST
try:
    lua.execute(open(os.path.join(HERE, "wm_life.lua"), encoding="utf-8").read())
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
