-- Loads one generated dataset with the REAL 3.1.0 core.lua (and wm_history.lua)
-- and checks every model shows what expected.json says. Also measures the
-- instructions the counter spends loading each model (create + first wakeups).
-- Driven by verify.py: ROOT (dataset folder), EXP (decoded expected.json),
-- APPDIR (folder holding core.lua). Returns a list of result lines and failures.
local ROOT, EXP, APPDIR = ...
local results, failures = {}, 0
local function check(ok, what, got)
  if ok then results[#results + 1] = "  ok   " .. what
  else failures = failures + 1; results[#results + 1] = "  FAIL " .. what .. "  (got " .. tostring(got) .. ")" end
end

local realOpen, realTime = io.open, os.time
local NOW = EXP.now

-- SCRIPTS:/x and /scripts/x both map to ROOT/scripts/x; /models/<file> exists for the bound model.
local MODEL = { file = "x.bin", name = "X", rxid = "0|1" }
local function map(p)
  local rest = p:match("^SCRIPTS:/(.*)$") or p:match("^/scripts/(.*)$")
  if rest then return ROOT .. "/scripts/" .. rest end
  return nil
end
io.open = function(p, mode)
  local real = map(p)
  if not real then return nil, p .. ": No such file or directory" end
  return realOpen(real, mode)
end
os.stat = function(p)
  if p == "/models/" .. MODEL.file then return { mode = 0, size = 4 } end
  local real = map(p)
  if not real then return nil, "no" end
  local f = realOpen(real, "rb")
  if f then
    local size = f:seek("end"); f:close()
    if size == nil then return { mode = 16, size = 4096 } end   -- a directory opens on Linux
    return { mode = 0, size = size }
  end
  return nil, p .. ": No such file or directory"
end
os.mkdir = function(p)
  local real = map(p .. "/")
  if real then os.execute('mkdir -p "' .. real .. '"') return true end
  return nil, "no"
end
os.remove = function(p) local r = map(p) if r then return realOpen and os.execute('rm -f "' .. r .. '"') end end
os.rename = function(a, b)
  local ra, rb = map(a), map(b)
  if ra and rb then return os.execute('mv "' .. ra .. '" "' .. rb .. '"') end
  return nil, "no"
end
local clock = NOW
os.time = function(t) if t then return realTime(t) end return clock end
model = {
  name = function() return MODEL.name end,
  path = function() return MODEL.file end,
  id = function()
    local ids = {}
    for x in MODEL.rxid:gmatch("[^|]+") do ids[#ids + 1] = tonumber(x) end
    return ids
  end,
}
system = { getVersion = function() return { simulation = true } end }

local function count(fn)
  local n = 0
  debug.sethook(function() n = n + 100 end, "", 100)
  local ok, err = pcall(fn)
  debug.sethook()
  return n, ok, err
end

local worst = 0
for _, m in ipairs(EXP.models) do
  MODEL.file, MODEL.name, MODEL.rxid = m.file, m.name, m.rxid or "0|1"
  clock = NOW
  local core = assert(loadfile(APPDIR .. "/core.lua"))()
  local n, ok, err = count(function()
    core.init()
    for _ = 1, 3 do clock = clock + 1; core.service() end
  end)
  if n > worst then worst = n end
  check(ok, m.key .. " loads without error", err)
  local v = core.view(clock)
  check(v.ready, m.key .. " ready (not an error state)", v.error)
  check(core.S.key == m.key, m.key .. " binds to its own record", core.S.key)
  for _, f in ipairs({ "lifetime", "logged", "before", "today", "month", "year" }) do
    check(v[f] == m[f], string.format("%s %s = %s", m.key, f, tostring(m[f])), v[f])
  end
  if m.wm_rows_min then
    local H = assert(loadfile(APPDIR .. "/wm_history.lua"))()
    local f = realOpen(ROOT .. "/scripts/FlightCountData/" .. m.key .. "_wm.csv", "r")
    local text = f:read(10 * 1024 * 1024); f:close()
    local kept, skipped, total = H.load(text)
    check(total >= m.wm_rows_min and kept > 0, string.format("%s Wingman history parses (%d lines, %d kept, %d skipped)", m.key, total, kept, skipped), kept)
  end
end
results[#results + 1] = string.format("       worst load of one model: ~%d instructions (init + 3 service ticks)", worst)
io.open, os.time = realOpen, realTime
return results, failures, worst
