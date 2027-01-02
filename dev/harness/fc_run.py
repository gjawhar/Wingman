"""Runs the counter harness (harness/test.lua, the 3.1.0 core tests) and the
cross-app tests (harness/fc_family.lua) against Flight Count's BUILT folder.

    python3 tools/build.py flightcount && python3 harness/fc_run.py

test.lua loads "core.lua"; here that name is served by dist/FlightCount4/cnt_core.lua,
called the way the template loader calls it (a module function given the app table).
"""
import os
import sys

import lupa.lua54 as lupa   # the radio runs Lua 5.4

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST = os.path.join(ROOT, "dist", "FlightCount4")
if not os.path.isdir(DIST):
    sys.exit("no dist/FlightCount4: run python3 tools/build.py flightcount first")

SHIM = r"""
local dist = ...
local realLoadfile = loadfile
CORE_FILE = dist .. "/cnt_core.lua"
DIST_DIR = dist
WINGMAN_CORE = select(2, ...) .. "/Wingman/core.lua"   -- Wingman 3.1.0, as released
function loadCoreModule()
  local f = assert(realLoadfile(CORE_FILE))
  local M = { app = { id = "flightcount", name = "Flight Count", version = "4.0.0" } }
  f()(M)
  return M.core
end
realLoadfileForWingman = realLoadfile
loadfile = function(p, ...)
  if p == "core.lua" then return function() return loadCoreModule() end end
  return realLoadfile(p, ...)
end
"""

failed = False
for name in ("test.lua", "fc_family.lua"):
    print("== " + name)
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(SHIM, DIST, ROOT)
    src = open(os.path.join(ROOT, "harness", name), encoding="utf-8").read()
    try:
        lua.execute(src)
    except lupa.LuaError as e:
        print(e)
        failed = True
sys.exit(1 if failed else 0)
