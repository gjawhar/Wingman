-- Flight Count 4.0.0 family tests: two apps on one card. Runs Flight Count's built
-- cnt_core.lua (twice, as a stand-in for the family Wingman) and Wingman 3.1.0's real
-- core.lua side by side on one fake file system, as one radio runs both widgets.
-- Run with: python3 harness/fc_run.py (the fake world below is copied from test.lua).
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

local function loadCore()
  local chunk = assert(loadfile("core.lua"))
  return chunk()
end


local DATA = "SCRIPTS:/FlightCountData/"
local IDX = DATA .. "models.csv"
local WM_INSTALLED = false

-- Flight Count (the built family core) and Wingman 3.1.0 (the released core)
local function fc()
  local core = loadCoreModule()
  core.yieldNewModel = function() return WM_INSTALLED end
  return core
end
local function wm31()
  local core = assert(realLoadfileForWingman(WINGMAN_CORE))()
  assert(core.APP == "wingman", "not Wingman 3.1.0's core")
  return core
end
local function start(core) core.init(); core.service(); return core end
local function tickAll(apps, s)
  for _ = 1, s or 1 do
    tick(1)
    for _, a in ipairs(apps) do a.service(); a.checkModel() end
  end
end
local function setSwitch(core)
  local c = core.cfg()
  c.switch, c.delay, c.onePerCycle = switch, 0, false
end
-- one activation of the trigger, seen by the apps in the given order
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
local function indexKeys()
  local keys = {}
  for k in (FS[IDX] or ""):gmatch("\n(M%d+),") do keys[#keys + 1] = k end
  return table.concat(keys, " ")
end
local function newModel(name, file)
  MODEL.name, MODEL.path = name, file
  putModelFile(file)
end

-- 1 same model, Wingman 3.1.0 counts first: Flight Count adopts its row
reset()
local a, w = start(fc()), start(wm31())
activation({ w, a })
check("Wingman first: one flight row in the log", fRows("M1") == 1, fRows("M1"))
check("Wingman first: Flight Count shows the flight", life(a) == 1, life(a))
check("Wingman first: Wingman shows the flight", life(w) == 1, life(w))

-- 2 same model, Flight Count counts first: Wingman 3.1.0 cannot see it (known, notes say one app per model)
reset()
a, w = start(fc()), start(wm31())
activation({ a, w })
print("KNOWN Flight Count first, then Wingman 3.1.0: " .. fRows("M1") .. " flight rows (3.1.0 has no cross-app check)")
check("Flight Count first: Flight Count shows what the log holds", life(a) == fRows("M1"), life(a) .. " vs " .. fRows("M1"))

-- 3 two family cores (Flight Count + the family Wingman to come), either order: one row
for _, order in ipairs({ "ab", "ba" }) do
  reset()
  local x, y = start(fc()), start(fc())
  activation(order == "ab" and { x, y } or { y, x })
  check("two family apps (" .. order .. "): one flight row", fRows("M1") == 1, fRows("M1"))
  check("two family apps (" .. order .. "): both show it", life(x) == 1 and life(y) == 1, life(x) .. "/" .. life(y))
end

-- 4 Flight Count shows a model that Wingman counts: its counts follow within a second
reset()
a, w = start(fc()), start(wm31())
activation({ w })
activation({ w })
tickAll({ a }, 1)
check("display follows the other app's flights", life(a) == 2, life(a))
w.undo()
tickAll({ a }, 1)
check("display follows the other app's undo", life(a) == 1, life(a))

-- 5 a new model with Wingman 3.x installed: Wingman files it, Flight Count takes that record
reset()
WM_INSTALLED = true
local w0 = start(wm31())          -- both running on the first model (M1)
a = start(fc())
newModel("Skywing", "skywing.bin")
tickAll({ a, w0 }, 12)            -- Flight Count sees each second first
check("new model, Wingman installed: one record for the model", select(2, (FS[IDX] or ""):gsub("skywing.bin", "")) == 1, FS[IDX])
check("new model, Wingman installed: same key in both apps", a.S.key ~= nil and a.S.key == w0.S.key, tostring(a.S.key) .. " vs " .. tostring(w0.S.key))
WM_INSTALLED = false

-- 6 PM risk: Wingman 3.1.0 rewrites models.csv from a stale copy and drops Flight Count's
-- record (different models over one power-up). No count is lost: the record comes back.
reset()
w = start(wm31())                  -- Wingman reads the index with M1 only
a = start(fc())
newModel("Carf Edge", "carf edge.bin")
a.checkModel(); tickAll({ a }, 5)  -- Wingman not installed on this model's screen: Flight Count files it
local carfKey = a.S.key
activation({ a }); activation({ a })
check("Flight Count filed the new model", carfKey == "M2" and life(a) == 2, tostring(carfKey) .. " " .. tostring(life(a)))
-- back on the first model, Wingman renames it: its rewrite drops M2
newModel("Extra 330SC", "extra 330sc.bin")
MODEL.name = "Extra 330 Blue"
w.checkModel(); tickAll({ w }, 1)
local dropped = not (FS[IDX] or ""):find("carf edge.bin", 1, true)
print("KNOWN Wingman 3.1.0 rewrite dropped Flight Count's record: " .. tostring(dropped) .. " (index: " .. indexKeys() .. ")")
-- next power-up on the Carf
newModel("Carf Edge", "carf edge.bin")
a = start(fc())
check("dropped record: the Carf gets its own log back", a.S.key == carfKey and life(a) == 2, tostring(a.S.key) .. " " .. tostring(life(a)))
check("dropped record: models.csv names it again", (FS[IDX] or ""):find("carf edge.bin", 1, true) ~= nil)
-- and Wingman, on its next new model, never takes M2
newModel("Third plane", "third.bin")
local w2 = start(wm31())
check("Wingman's next new model skips M2", w2.S.key ~= "M2" and w2.S.key ~= nil, w2.S.key)

-- 7 Flight Count's rewrite keeps a record Wingman added after Flight Count read the index
reset()
a = start(fc())
w = start(wm31())
newModel("Skywing", "skywing.bin")
w.checkModel(); tickAll({ w }, 5)  -- Wingman files the Skywing (Flight Count's copy has M1 only)
newModel("Extra 330SC", "extra 330sc.bin")
MODEL.name = "Extra Renamed"
a.checkModel()                     -- Flight Count renames M1: rewrites the index
check("Flight Count's rewrite keeps Wingman's record", (FS[IDX] or ""):find("skywing.bin", 1, true) ~= nil, FS[IDX])

-- 8 build B1: Wingman appends, then Flight Count appends before its next sync: still seen
reset()
a, w = start(fc()), start(wm31())
activation({ w })                  -- Wingman's flight; Flight Count has not ticked since
a.setBefore(10)                    -- Flight Count's own row from settings, same second
tickAll({ a }, 1)
check("B1: a row from the other app before our own append still syncs", life(a) == 11, life(a))

-- 9 PM: a trigger whose delay ends inside the 3 s new-model wait counts exactly once
reset()
a = start(fc())                    -- filed on the Extra (M1)
WM_INSTALLED = true
newModel("Quick plane", "quick.bin")
for _ = 1, 6 do                    -- past the model-switch settle; then the new model waits for Wingman
  tickAll({ a }, 1)
  if a.S.key == nil then break end
end
check("new-model wait: Flight Count is waiting", a.S.key == nil, a.S.key)
setSwitch(a); SW.on = false; a.poll(clock)
SW.on = true; a.poll(clock)        -- delay 0: due now, but there is no record yet
for _ = 1, 5 do tick(1); a.service(); a.checkModel(); a.poll(clock) end
SW.on = false; a.poll(clock); tickAll({ a }, 10)
check("new-model wait: the flight counts once the record exists", a.S.key ~= nil and life(a) == 1 and fRows(a.S.key) == 1,
  tostring(a.S.key) .. " " .. tostring(a.S.key and life(a)))
WM_INSTALLED = false

-- 10 build: a settings write before the first wakeup keeps "Flights before" and applies it
-- on the first wakeup after the log is read (configure and write never read the log)
reset()
do
  storage = { read = function() return nil end, write = function() end }
  lcd = setmetatable({ getWindowSize = function() return 388, 152 end, getTextSize = function(t) return #tostring(t) * 8, 18 end,
                       RGB = function() return 0 end }, { __index = function() return function() end end })
  form = setmetatable({}, { __index = function() return function() return setmetatable({}, { __index = function() return function() end end }) end end })
  local M = { app = { id = "flightcount", name = "Flight Count", version = "4.0.0" } }
  for _, f in ipairs({ "cnt_core.lua", "ui_draw.lua", "cnt_screen.lua", "cnt_config.lua", "fc_widget.lua" }) do
    assert(realLoadfileForWingman(DIST_DIR .. "/" .. f))()(M)
  end
  local widget = {}
  M.widget.create(widget)
  M.widget.configure(widget)
  check("configure before the first wakeup reads no log", not M.core.ready())
  widget.pending.before = 150
  M.widget.write(widget)
  check("write before the first wakeup: not applied yet, kept", not M.core.ready() and widget.applyLater == true)
  M.widget.wakeup(widget)
  check("first wakeup applies the kept Flights before", M.core.ready() and M.core.view(clock).before == 150, M.core.view(clock).before)
  check("the applied row is on the card", (FS[DATA .. "M1.csv"] or ""):find(",b,150,", 1, true) ~= nil)
end

-- 11 diag rows name the app (S-27)
check("diag.csv rows name the app", (FS[DATA .. "diag.csv"] or ""):find(",Flight Count 4.0.0\n", 1, true) ~= nil)

print(string.format("\n%d checks, %d failed", checks, failures))
if failures > 0 then error(failures .. " TEST(S) FAILED") end
print("ALL TESTS PASSED")
