"""Wingman's side of the FlightCountData contract (QA, 2026-12-21).

Runs qa/contract/family.lua: Wingman's built counter (dist/Wingman) beside Flight Count
4.0.0 exactly as released (qa/fixtures/FlightCount-4.0.0) on one fake card. The mirror of
the FlightCount repo's harness/fc_family.lua. Contract: FLIGHTCOUNTDATA_SPEC.md.

    python3 tools/build.py wingman && python3 qa/contract/run.py
"""
import json
import os
import sys

import lupa.lua54 as lupa   # the radio runs Lua 5.4

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WM = os.path.join(ROOT, "dist", "Wingman")
FC = os.path.join(ROOT, "qa", "fixtures", "FlightCount-4.0.0")
if not os.path.isfile(os.path.join(WM, "cnt_core.lua")):
    sys.exit("no dist/Wingman: run python3 tools/build.py wingman first")
version = json.load(open(os.path.join(ROOT, "apps", "wingman", "app.json")))["version"]

lua = lupa.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.WM_DIR, g.FC_DIR, g.WM_VERSION = WM, FC, version
try:
    lua.execute(open(os.path.join(ROOT, "qa", "contract", "family.lua")).read())
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
