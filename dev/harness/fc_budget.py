"""VM instruction counts for Flight Count's BUILT folder on a 1,000-flight log (build's B2).

    python3 tools/build.py flightcount && python3 harness/fc_budget.py [--flights N]

Counts every Lua VM instruction (debug.sethook, count 1) of: the first create (module
load only), a paint before the first wakeup, the first wakeup (binds the model and reads
the whole log, as Flight Counter 2 and Wingman 3.1.0 do in create), a steady wakeup, the wakeup that re-reads the log after another app's
row, and paint in every slot size (full frame, and a lite slide frame at full page).
Prints a table; exits 1 when a figure passes build's limits (BUDGETS.md: create 3k, wakeup 10k steady,
paint 12k; the first wakeup and the re-read wakeup parse the whole log as 3.1.0 does, an
accepted exception recorded in build/BUDGETS.md).
"""
import os
import sys

import lupa.lua54 as lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIST = os.path.join(ROOT, "dist", "FlightCount4")
N = int(sys.argv[sys.argv.index("--flights") + 1]) if "--flights" in sys.argv else 1000

LUA = r"""
local N = ...
local FS, DIRS = {}, { ["SCRIPTS:"] = true, ["SCRIPTS:/FlightCountData"] = true, ["/models"] = true }
local clock = os.time({ year = 2026, month = 12, day = 21, hour = 14 })
local realTime = os.time
os.time = function(t) if t then return realTime(t) end return clock end
local tclock = 100.0
os.clock = function() return tclock end
local function dirOf(p) return p:match("^(.*)/[^/]*$") end
local function handle(p, mode)
  local buf, pos = (mode == "w") and "" or (FS[p] or ""), 1
  return { write = function(_, v) buf = buf .. tostring(v) end,
           read = function(_, n) if pos > #buf then return nil end local c = buf:sub(pos, pos + n - 1) pos = pos + #c return c end,
           close = function() if mode ~= "r" then FS[p] = buf end end }
end
io.open = function(p, mode)
  mode = mode or "r"
  if mode == "r" then if FS[p] == nil then return nil end return handle(p, "r") end
  if not DIRS[dirOf(p)] then return nil end
  return handle(p, mode)
end
os.stat = function(p) if FS[p] then return { size = #FS[p] } end if DIRS[p] then return { size = 0 } end return nil end
os.mkdir = function(p) DIRS[p] = true return true end
os.remove = function(p) FS[p] = nil return true end
os.rename = function(a, b) FS[b] = FS[a]; FS[a] = nil; return true end
model = { name = function() return "Skywing 88" end, path = function() return "skywing.bin" end, id = function() return { 0, 1 } end }
FS["/models/skywing.bin"] = "FRSK"
-- the log: N flights over three years, a flights-before row, a few undos
local rows = { string.format("%d,%s,id,0,Skywing 88 | skywing.bin\n", clock - 3 * 365 * 86400, os.date("%Y-%m-%d", clock - 3 * 365 * 86400)),
               string.format("%d,%s,b,150,\n", clock - 3 * 365 * 86400, os.date("%Y-%m-%d", clock - 3 * 365 * 86400)) }
for i = 1, N do
  local t = clock - 3 * 365 * 86400 + math.floor(i * (3 * 365 * 86400 - 3600) / N)
  rows[#rows + 1] = string.format("%d,%s,f,1,\n", t, os.date("%Y-%m-%d", t))
  if i % 200 == 0 then rows[#rows + 1] = string.format("%d,%s,u,-1,%s\n", t + 60, os.date("%Y-%m-%d", t), os.date("%Y-%m-%d", t)) end
end
FS["SCRIPTS:/FlightCountData/M1.csv"] = table.concat(rows)
FS["SCRIPTS:/FlightCountData/models.csv"] = "# Flight Counter 2 models: key,file,rxid,name,created,v1\nM1,skywing.bin,0|1,Skywing 88,2023-12-21,\n"

FONT_XS, FONT_XS_BOLD, FONT_S, FONT_S_BOLD, FONT_STD, FONT_BOLD, FONT_L, FONT_L_BOLD, FONT_XL, FONT_XXL = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
DOTTED, SOLID = 85, 255
local CW, CH = 784, 294
local H = { 15, 16, 18, 18, 25, 25, 27, 27, 37, 49 }
local cur = 3
local function noop() end
lcd = setmetatable({ RGB = function(r, g, b) return r * 65536 + g * 256 + b end, font = function(f) cur = f end,
  getWindowSize = function() return CW, CH end, darkMode = function() return true end,
  getTextSize = function(t) return #tostring(t) * H[cur] // 2, H[cur] end, hasFocus = function() return false end },
  { __index = function() return noop end })
form = setmetatable({}, { __index = function() return function() return setmetatable({}, { __index = function() return noop end }) end end })
local STORE = { switch = { state = function() return false end, name = function() return "SF" end }, delay = 3, onePerCycle = false }
storage = { read = function(k) return STORE[k] end, write = function(k, v) STORE[k] = v end }
local REG
system = { registerWidget = function(t) REG = t end, getVersion = function() return { board = "X20RS" } end }

local function count(fn, ...)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  local ok, err = pcall(fn, ...)
  debug.sethook()
  if not ok then error(err) end
  return n
end
local out = {}
local function put(name, n) out[#out + 1] = { name, n } end

local m = assert(loadfile("main.lua"))()
m.init()
local W
put("create (module load)", count(function() W = REG.create() end))
REG.read(W)
CW, CH = 784, 294
put("paint before the first wakeup", count(REG.paint, W))
local cv = m.M.core.cachedView(clock)
put("  ...an error after it (1 = yes)", (m.lastError or cv.error) and 1 or 0)
put("  ...log read before the first wakeup (1 = yes)", cv.ready and 1 or 0)
put("first wakeup (binds, reads the whole log)", count(REG.wakeup, W))
local steady = 0
for i = 1, 6 do clock = clock + 1; tclock = tclock + 1; steady = math.max(steady, count(REG.wakeup, W)) end
put("steady wakeup (max of 6)", steady)
FS["SCRIPTS:/FlightCountData/M1.csv"] = FS["SCRIPTS:/FlightCountData/M1.csv"] .. string.format("%d,%s,f,1,\n", clock, os.date("%Y-%m-%d", clock))
clock = clock + 1; tclock = tclock + 1
put("wakeup re-reading the log after another app's row", count(REG.wakeup, W))
for _, sz in ipairs({ { 800, 480 }, { 784, 314 }, { 784, 294 }, { 784, 152 }, { 784, 132 }, { 388, 152 }, { 388, 132 }, { 256, 95 }, { 190, 56 } }) do
  CW, CH = sz[1], sz[2]
  W.wantPaint = true; tclock = tclock + 1
  put(string.format("paint %dx%d", sz[1], sz[2]), count(REG.paint, W))
end
CW, CH = 784, 294
W.wantPaint = true; tclock = tclock + 1; REG.paint(W)
W.createdAt = -100; tclock = tclock + 0.05
put("paint 784x294 lite slide frame", count(REG.paint, W))
local ver = assert(m.M).core.view(clock)
put("lifetime shown", ver.lifetime)
return out
"""

if not os.path.isdir(DIST):
    sys.exit("no dist/FlightCount4: run python3 tools/build.py flightcount first")
os.chdir(DIST)
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
res = lua.execute(LUA, N)
limits = {"steady": 10000, "re-reading": 10000 * 20, "paint": 12000}
bad = []
print("Flight Count %s on a %d-flight log (VM instructions)" % ("4.0.0", N))
for i in range(1, len(res) + 1):
    name, n = res[i][1], res[i][2]
    print("  %-50s %8d" % (name, n))
    if name.startswith("steady") and n > 10000: bad.append(name)
    if name.startswith("paint") and n > 12000: bad.append(name)
    if name.startswith("create") and n > 3000: bad.append(name)
    if name.startswith("  ...") and n != 0: bad.append(name.strip(". "))
if bad:
    print("over budget: " + ", ".join(bad)); sys.exit(1)
print("within build's limits (create 3k, wakeup 10k steady, paint 12k)")
