-- Wingman contract test: Wingman (this repo, built dist/Wingman counter) beside Flight Count
-- 4.0.0 exactly as released (qa/fixtures/FlightCount-4.0.0, frozen) on one fake card.
-- The mirror of FlightCount repo's harness/fc_family.lua (FC beside frozen Wingman 3.1.0).
-- Contract: FLIGHTCOUNTDATA_SPEC.md. Run: python3 tools/build.py wingman && python3 qa/contract/run.py
local failures, checks = 0, 0
local function check(label, cond, detail)
  checks = checks + 1
  if cond then print("OK   " .. label)
  else failures = failures + 1; print("FAIL " .. label .. (detail and (" -- " .. tostring(detail)) or "")) end
end

-- ---------------------------------------------------------------- fake world

local realDate = os.date
local BASE = os.time({ year = 2026, month = 9, day = 26, hour = 12, min = 0, sec = 0 })
local clock = BASE
local function tick(s) clock = clock + s end

local FS, DIRS = {}, {}
local glitch = {}           -- pattern -> { mode = "open"|"short"|"append"|"stat"|"full", left = n }

local function dirOf(p) return p:match("^(.*)/[^/]*$") end
local function glitchFor(p, mode)
  for pat, g in pairs(glitch) do
    if g.mode == mode and p:find(pat, 1, true) and g.left > 0 then g.left = g.left - 1 return true end
  end
  return false
end

local function handle(p, mode)
  local buf = (mode == "w") and "" or (FS[p] or "")
  local pos = 1
  local short = (mode == "r") and glitchFor(p, "short")
  local full = (mode == "a") and glitchFor(p, "full")     -- card full: the write "works", nothing lands
  local h = {}
  function h:write(v) if not full then buf = buf .. tostring(v) end end
  function h:read(n)
    if type(n) ~= "number" then error("bad argument #1 to 'read'") end
    local limit = short and math.floor(#buf / 2) or #buf
    if pos > limit then return nil end
    local chunk = string.sub(buf, pos, math.min(limit, pos + n - 1))
    pos = pos + #chunk
    return chunk
  end
  function h:close() if mode ~= "r" then FS[p] = buf end end
  return h
end

io.open = function(p, mode)
  mode = mode or "r"
  if mode == "r" then
    if glitchFor(p, "open") then return nil, "I/O error" end
    if FS[p] == nil then return nil, p .. ": No such file or directory" end
    return handle(p, "r")
  end
  if mode == "a" and glitchFor(p, "append") then return nil, "I/O error" end
  if not DIRS[dirOf(p)] then return nil, p .. ": No such file or directory" end
  return handle(p, mode)
end
os.stat = function(p)
  if glitchFor(p, "stat") then return nil, "I/O error" end
  if FS[p] then return { mode = 0, size = #FS[p] } end
  if DIRS[p] or DIRS[(p:gsub("/$", ""))] then return { mode = 16, size = 4096 } end
  return nil, p .. ": No such file or directory"
end
os.mkdir = function(p)
  if DIRS[p] then return nil, "File exists" end
  DIRS[p] = true
  return true
end
os.remove = function(p) FS[p] = nil return true end
os.rename = function(a, b)
  if FS[a] == nil then return nil, "missing" end
  FS[b] = FS[a]; FS[a] = nil
  return true
end
local realTime = os.time
os.time = function(t) if t then return realTime(t) end return clock end

local MODEL = { name = "Extra 330SC", path = "extra 330sc.bin", ids = { 0, 1 } }
model = {
  name = function() return MODEL.name end,
  path = function() return MODEL.path end,
  id = function() return MODEL.ids end,
}
local function putModelFile(file) FS["/models/" .. file] = "FRSK" end
local function dropModelFile(file) FS["/models/" .. file] = nil end

local SW = { on = false }
local switch = { state = function() return SW.on end }

local function reset()
  FS, DIRS, glitch = {}, {}, {}
  DIRS["SCRIPTS:"] = true
  DIRS["/models"] = true
  DIRS["SCRIPTS:/FlightCount/Files"] = true
  clock = BASE
  MODEL.name, MODEL.path, MODEL.ids = "Extra 330SC", "extra 330sc.bin", { 0, 1 }
  putModelFile(MODEL.path)
  SW.on = false
end

local DATA = "SCRIPTS:/FlightCountData/"
local IDX = DATA .. "models.csv"
local WM_ON_SCREEN = false   -- Flight Count 4.0.0 waits 3 s for Wingman to file a new model

-- the two apps: each loaded the way its own template loader calls a module
local function loadCounter(file, app)
  local M = { app = app }
  assert(loadfile(file))()(M)
  return M.core
end
local function fc()          -- Flight Count 4.0.0, frozen
  local core = loadCounter(FC_DIR .. "/cnt_core.lua", { id = "flightcount", name = "Flight Count", version = "4.0.0" })
  core.yieldNewModel = function() return WM_ON_SCREEN end
  return core
end
local function wm()          -- Wingman, this repo's build
  return loadCounter(WM_DIR .. "/cnt_core.lua", { id = "wingman", name = "Wingman", version = WM_VERSION })
end
-- init, then service until the (possibly sliced) log load finishes
local function start(core)
  core.init()
  for _ = 1, 400 do core.service(); if core.ready() then break end end
  return core
end
local function settle(apps)
  for _ = 1, 400 do
    local busy = false
    for _, a in ipairs(apps) do a.service(); if not a.ready() then busy = true end end
    if not busy then return end
  end
end
local function tickAll(apps, s)
  for _ = 1, s or 1 do
    tick(1)
    for _, a in ipairs(apps) do a.service(); a.checkModel() end
    settle(apps)
  end
end
local function setSwitch(core)
  local c = core.cfg()
  c.switch, c.delay, c.onePerCycle = switch, 0, false
end
local function activation(apps)
  for _, a in ipairs(apps) do setSwitch(a); SW.on = false; a.poll(clock) end
  SW.on = true
  for _, a in ipairs(apps) do a.poll(clock) end
  tick(1)
  for _, a in ipairs(apps) do a.poll(clock) end
  SW.on = false
  for _, a in ipairs(apps) do a.poll(clock) end
  tickAll(apps, 30)
end
local function fRows(key)
  local n = 0
  for _ in (FS[DATA .. key .. ".csv"] or ""):gmatch("[^\n]*,f,1,[^\n]*") do n = n + 1 end
  return n
end
local function life(core) return core.view(clock).lifetime end
local function newModel(name, file)
  MODEL.name, MODEL.path = name, file
  putModelFile(file)
end
local function records(file) return select(2, (FS[IDX] or ""):gsub(file:gsub("%.", "%%."), "")) end

-- C1 same model, either app counts first: one flight row, both show it
for _, order in ipairs({ "wm first", "fc first" }) do
  reset()
  local a, w = start(fc()), start(wm())
  activation(order == "wm first" and { w, a } or { a, w })
  check(order .. ": one flight row in the log", fRows("M1") == 1, fRows("M1"))
  check(order .. ": both apps show it", life(a) == 1 and life(w) == 1, life(a) .. "/" .. life(w))
end

-- C2 each display follows the other app's flights and undo
reset()
local a, w = start(fc()), start(wm())
activation({ w }); activation({ w })
tickAll({ a }, 1)
check("Flight Count follows Wingman's flights", life(a) == 2, life(a))
w.undo(); tickAll({ a }, 1)
check("Flight Count follows Wingman's undo", life(a) == 1, life(a))
activation({ a }); tickAll({ w }, 1)
check("Wingman follows Flight Count's flight", life(w) == 2, life(w))
a.undo(); tickAll({ w }, 1)
check("Wingman follows Flight Count's undo", life(w) == 1, life(w))

-- C3 a new model with both installed: Wingman files it, Flight Count takes that record
reset()
WM_ON_SCREEN = true
w = start(wm()); a = start(fc())
newModel("Skywing", "skywing.bin")
tickAll({ a, w }, 12)
check("new model: one record in models.csv", records("skywing.bin") == 1, FS[IDX])
check("new model: same key in both apps", a.S.key ~= nil and a.S.key == w.S.key, tostring(a.S.key) .. " vs " .. tostring(w.S.key))
WM_ON_SCREEN = false

-- C4 models.csv rewrites keep the other app's records, both directions
reset()
a = start(fc()); w = start(wm())
newModel("Skywing", "skywing.bin")
w.checkModel(); tickAll({ w }, 5)           -- Wingman files the Skywing
newModel("Extra 330SC", "extra 330sc.bin"); MODEL.name = "Extra Renamed"
a.checkModel(); tickAll({ a }, 1)           -- Flight Count renames M1: rewrites the index
check("Flight Count's rewrite keeps Wingman's record", records("skywing.bin") == 1, FS[IDX])
reset()
w = start(wm()); a = start(fc())
newModel("Carf Edge", "carf edge.bin")
a.checkModel(); tickAll({ a }, 5)           -- Flight Count files the Carf (Wingman not on screen)
newModel("Extra 330SC", "extra 330sc.bin"); MODEL.name = "Extra Blue"
w.checkModel(); tickAll({ w }, 1)           -- Wingman renames M1: rewrites the index
check("Wingman's rewrite keeps Flight Count's record", records("carf edge.bin") == 1, FS[IDX])

-- C5 an append from the other app just before our own append is still seen
reset()
a, w = start(fc()), start(wm())
activation({ w })
a.setBefore(10); tickAll({ a }, 1)
check("Flight Count: Wingman's row before its own append still syncs", life(a) == 11, life(a))
reset()
a, w = start(fc()), start(wm())
activation({ a })
w.setBefore(10); tickAll({ w }, 1)
check("Wingman: Flight Count's row before its own append still syncs", life(w) == 11, life(w))

-- C6 diag rows name each app (spec: diag.csv app column); whichever app files the model writes one
for _, first in ipairs({ "fc", "wm" }) do
  reset()
  if first == "fc" then start(fc()); start(wm()) else start(wm()); start(fc()) end
  local name = first == "fc" and "Flight Count 4.0.0" or ("Wingman " .. WM_VERSION)
  check("diag.csv rows name " .. name, (FS[DATA .. "diag.csv"] or ""):find("," .. name .. "\n", 1, true) ~= nil, FS[DATA .. "diag.csv"])
end

print(string.format("\n%d checks, %d failed", checks, failures))
if failures > 0 then error(failures .. " TEST(S) FAILED") end
print("ALL TESTS PASSED")
