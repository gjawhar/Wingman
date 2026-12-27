"""Usual ranges with the trimmed fold equal the keep-everything fold, exactly.

    python3 harness/wm_range_equiv.py

harness/fixtures/wm_history_keepall.lua is wm_history.lua as it was before the memory trim
(Gihad, 2026-12-22: keep only the entries a range can still read). Both are fed the same
rows (60 random logs with flags both ways, adopts, sensor resets, incomplete flights, plus
QA's datasets) and every rangesAll(i) is compared, in order and out of order.
"""
import glob, os, sys
import lupa.lua54 as lupa
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
files = sorted(glob.glob("qa/datasets/out/*/scripts/FlightCountData/M*_wm.csv"))
L = lupa.LuaRuntime()
f = L.eval('function(src, ...) return assert(load(src, "wm_range_equiv.lua"))(...) end')
res = f(open("harness/wm_range_equiv.lua").read(), "harness/fixtures/wm_history_keepall.lua", "apps/wingman/wm_history.lua", *[open(x, encoding="utf-8").read() for x in files])
