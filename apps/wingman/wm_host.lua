-- Wingman host: the glue between Ethos and the two pure modules.
--   wm_flight.lua  the tracker (states, sampling, limits)
--   wm_history.lua the flight log and the usual ranges
-- This file owns everything that touches Ethos or the card for Wingman:
-- settings (shared per model like the counter's), sensor lookup by name,
-- the readings table handed to the tracker on every wakeup, the flight log
-- and trace files beside the counter's own files, the post-flight dialog,
-- speech, the result mark and the status-line messages.
-- Design: docs/WINGMAN_DESIGN.md.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Wingman 4.0.0.
return function(M)

local core, F, H = M.core, M.wmf, M.wmh
local wm = {}

wm.SLOTS = 6                       -- trace files per model: the last 5 flights and one spare, so a run
                                   -- that is never counted replaces only another such run (4.3)
local TRACE_LINE_CAP = 2000        -- about 66 minutes at one row per 2 s
local GROUND_LINE_CAP = 600        -- ground rows at the start of a file written before 4.3 (20 min)
local DETAIL_KEEP = 3              -- details cached at once (one per screen that can show one)
local REPLAY_FILES = { "SCRIPTS:/Wingman/replay.csv", "SCRIPTS:/FlightCount2/replay.csv",
                       "/scripts/Wingman/replay.csv", "/scripts/FlightCount2/replay.csv" }

-- Ethos default names first, then the names seen on Gihad's radio.
local NAMES = {
  rpm    = { "RPM", "ENGINE RPM", "Rpm" },
  t1     = { "Temp1", "LEFT TEMP", "CHT1", "Cyl1" },
  t2     = { "Temp2", "RIGHT TEMP", "CHT2", "Cyl2" },
  volt   = { "RxBatt", "Rx Batt", "RxBt" },
  vfr24  = { "VFR 2.4G", "VFR" },
  vfr9   = { "VFR 900M" },
  rssi24 = { "RSSI 2.4G", "RSSI" },
  rssi9  = { "RSSI 900M" },
}
wm.SENSORS = { "rpm", "t1", "t2", "volt", "vfr24", "vfr9", "rssi24", "rssi9" }
wm.SAMPLE_SEC = 0.2        -- seconds between sensor samples (see wm.wakeup)
wm.SENSOR_LABEL = { rpm = "RPM, ground and air", t1 = "Cylinder 1 temp", t2 = "Cylinder 2 temp", volt = "Voltage sag",
                    vfr24 = "VFR 2.4G", vfr9 = "VFR 900M", rssi24 = "RSSI 2.4G", rssi9 = "RSSI 900M" }

local resetTracker, counted   -- defined with the wakeup helpers below; used by erase and onTrace

local S = {
  cfgByModel = {},
  needNl = false,       -- true while the log's last line lacks a newline (see appendLine)
  loadedKey = nil, loadError = nil,
  pending = {}, retryAt = 0,
  slot = nil, slotTs = {}, slotMarker = {}, traceLines = 0, countedMarked = false,
  lastResult = nil, lastSummary = nil, lastRow = nil,
  wantView = nil,
  sticks = nil, thrIdx = 2, telSrc = false,
  formOpen = false,
  replay = nil,
  diagOnce = {},
}
wm.S = S

-- ---------------------------------------------------------------- settings

local function defaultCfg()
  local sensors = {}
  for _, k in ipairs(wm.SENSORS) do sensors[k] = { src = nil, on = true, filled = false } end
  -- 4.0 (W-01): plane health is always on; `on` stays in the table so the code that
  -- reads it needs no second path, and is written as true so a 3.1.0 downgrade keeps it on
  -- 4.1 (W-25 to W-29): the flight screen's rows. show 1 = Timer, 2 = Fuel; timer 0 = not
  -- set (the block shows the flight time); points in minutes left (timer) or ml left (fuel,
  -- 0 = the default 30% / 15% of the tank); up to three tuning modes (switch + text)
  return { on = true, kill = nil, live = nil, tempLimit = nil, voltLimit = 72, sensors = sensors,
           power = nil, show = 1, layout = 1, timer = 0, fuel = nil, tank = 0, timY = 1, timR = 0, fuelY = 0, fuelR = 0,
           modes = { { sw = nil, text = "" }, { sw = nil, text = "" }, { sw = nil, text = "" } },
           at = nil, adoptedAt = nil }
end

function wm.cfg()
  local k = core.S.path
  if not k then                       -- counter not bound yet: the model's own path, asked once a second
    local t = os.time()
    if S.cfgKeyAt ~= t then
      S.cfgKeyAt = t
      local ok, pth = pcall(model.path)
      S.cfgKey = (ok and type(pth) == "string" and pth ~= "") and pth or "?"
    end
    k = S.cfgKey or "?"
  end
  local c = S.cfgByModel[k]
  if not c and k ~= "?" and S.cfgByModel["?"] then     -- a copy read before the model path was known is ours
    c = S.cfgByModel["?"]; S.cfgByModel["?"] = nil; S.cfgByModel[k] = c
  end
  if not c then c = defaultCfg(); S.cfgByModel[k] = c end
  return c
end

local function safe(fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

-- Source calls go through pcall directly: a closure per call, 22 times a second
-- for a dozen sources, was most of the garbage this widget made.
-- A stored or picked value counts as a source only if it is one (userdata, or a table in
-- the harness). Ethos 26.2.1 hands back a boolean from storage.read for a slot stored
-- empty, and src.unit on a boolean faults before any pcall can catch it (QA sim, 2026-12-21).
local function asSrc(v)
  local t = type(v)
  return (t == "userdata" or t == "table") and v or nil
end
wm.asSrc = asSrc

local function srcName(src)
  src = asSrc(src)
  if not src then return nil end
  local ok, n = pcall(src.name, src)
  return (ok and n ~= nil) and tostring(n) or nil
end

local function srcValue(src)
  src = asSrc(src)
  if not src then return nil end
  local ok, v = pcall(src.value, src)
  if ok and type(v) == "number" then return v end
  return nil
end
wm.srcValue = srcValue

function wm.tempIsCelsius()
  local now = os.time()
  if S.tempCAt == now then return S.tempC end     -- asked many times a second; answered once a second
  local c = wm.cfg()
  local src = asSrc(c.sensors.t1.src) or asSrc(c.sensors.t2.src)
  local isC = false
  if src and UNIT_CELSIUS then
    local ok, u = pcall(src.unit, src)
    isC = ok and u == UNIT_CELSIUS
  end
  S.tempC, S.tempCAt = isC, now
  return isC
end

function wm.tempLimit()
  local c = wm.cfg()
  if c.tempLimit then return c.tempLimit end
  return wm.tempIsCelsius() and F.CFG.tempLimit.C or F.CFG.tempLimit.F
end

function wm.voltLimit() return (wm.cfg().voltLimit or 72) / 10 end

-- Every telemetry sensor on the model, grouped by name. Models accumulate dead
-- duplicates (the Skywing has two "VFR 2.4G"), and a lookup by name returns the
-- first one, which may be the dead one. Enumerating lets us prefer the one that
-- is sending. Falls back to the plain name lookup where enumeration is missing.
-- The telemetry list is walked in slices across wakeups (rule 4e): up to 200 members
-- with a pcall'd getSource each was one wakeup of ~9k instructions on its own.
-- S.find = { kind = "find" | "recheck", m, misses, byName, ki, ... }
local ENUM_STEP, PICK_STEP = 10, 2           -- members per wakeup; sensor rows per wakeup

-- One slice of the walk: true once the list is done (12 empty members in a row end it).
local function enumStep(job)
  if not CATEGORY_TELEMETRY_SENSOR then return true end
  local out = job.byName
  for _ = 1, ENUM_STEP do
    local m = job.m
    if m > 199 or job.misses >= 12 then return true end
    job.m = m + 1
    local src = safe(system.getSource, { category = CATEGORY_TELEMETRY_SENSOR, member = m })
    local n = src and srcName(src)
    if n == "---" or n == "" then n = nil end     -- an empty slot can come back as a "---" Source (timers do on 26.x)
    if n then
      job.misses = 0
      out[n] = out[n] or {}; table.insert(out[n], src)
    else
      job.misses = job.misses + 1
    end
  end
  return job.m > 199 or job.misses >= 12
end

local function pickSource(name, byName)
  local list = byName[name]
  if not list or #list == 0 then return safe(system.getSource, name), false end
  for i = #list, 1, -1 do
    if srcValue(list[i]) ~= nil then return list[i], #list > 1 end   -- the one that is sending, newest first
  end
  return list[#list], #list > 1                                      -- else the newest, as the logs show
end

-- Find sensors: fills only the rows that are Not set and not emptied by the pilot (decision, part 2; 4.6.0).
-- Marks every row as tried, so the wakeup does not repeat the lookups until the
-- next retry window (sensors discovered later are picked up within a minute).
local function pickStep(job)
  local c = wm.cfg()
  local stop = math.min(#wm.SENSORS, job.ki + PICK_STEP - 1)
  for i = job.ki, stop do
    local k = wm.SENSORS[i]
    local s = c.sensors[k]
    if s.on and (job.force or not s.src) then     -- off = left empty by the pilot (4.6.0): his choice stays
      for _, name in ipairs(NAMES[k]) do
        local src, dup = pickSource(name, job.byName)
        if src then
          s.src, s.auto = src, true
          job.found = job.found + 1
          if dup then core.diag("wm_dup_sensor", k .. " " .. name) end
          break
        end
      end
    end
    s.filled = true
    job.ki = i + 1
  end
  if job.ki <= #wm.SENSORS then return false end
  -- a model without some sensors (no 900M, say) is re-enumerated less and less often
  if not job.force and not job.fromForm then S.prefillGap = math.min((S.prefillGap or 30) * 2, 600) end   -- automatic retries back off
  S.prefillAt = os.time() + (S.prefillGap or 60)
  if job.fromForm and form and form.invalidate then pcall(form.invalidate) end
  return true
end

-- With the plane on: an auto-filled sensor that has never sent a value while a
-- same-named duplicate has, is swapped for the live one.
local function recheckFinish(job)
  local c, byName = wm.cfg(), job.byName
  for _, k in ipairs(wm.SENSORS) do
    local s = c.sensors[k]
    if s.on and s.auto and s.src and not (S.sawValue or {})[k] then
      local name = srcName(s.src)
      local list = name and byName[name]
      if list and #list > 1 then
        for i = #list, 1, -1 do
          if srcValue(list[i]) ~= nil then
            s.src = list[i]
            core.diag("wm_sensor_swap", k .. " " .. name)
            break
          end
        end
      end
    end
  end
end

local function startFind(kind, force, fromForm)
  S.find = { kind = kind, force = force, fromForm = fromForm, m = 0, misses = 0, byName = {}, ki = 1, found = 0,
             enumDone = false }
end

-- One slice of the search or the duplicate check (wakeup work only).
local function findStep()
  local job = S.find
  if not job.enumDone then
    job.enumDone = enumStep(job)
    return
  end
  if job.kind == "recheck" then
    S.find = nil
    recheckFinish(job)
  elseif pickStep(job) then
    S.find = nil
  end
end

-- The settings page asks; the next wakeups search (wakeup has the instruction budget
-- a form callback lacks), then ask Ethos to redraw the open page.
function wm.requestFind() S.findAsked = true end

-- Checked every 30 s with the plane on, only while an auto-filled sensor has never sent.
local function recheckDuplicates(c, tel)
  local t = os.time()
  if not tel or (t < (S.recheckAt or 0) and t > (S.recheckAt or 0) - 35) then return end
  S.recheckAt = t + 30
  if S.find then return end
  for _, k in ipairs(wm.SENSORS) do
    local s = c.sensors[k]
    if s.on and s.auto and s.src and not (S.sawValue or {})[k] then startFind("recheck") return end
  end
end

local function needPrefill(c)
  local anyMissing = false
  for _, k in ipairs(wm.SENSORS) do
    local s = c.sensors[k]
    if not s.filled then return true end
    if s.on and not s.src then anyMissing = true end
  end
  local t = os.time()
  return anyMissing and (t >= (S.prefillAt or 0) or t < (S.prefillAt or 0) - 65)
end

-- Read one widget's saved copy (read callback); the newest stamp wins, as the counter does.
function wm.adoptStored()
  local st = storage.read("wmAt")
  if st == nil then return false end
  -- read() runs for the model being loaded; the counter's remembered path can still be the
  -- PREVIOUS model's for a second or two after a switch (seen 2026-11-23: the Skywing's copy
  -- was filed under the CARF's path, and the Skywing came up with every Wingman setting gone)
  local pth = safe(function() return model.path() end)
  local k = (type(pth) == "string" and pth ~= "") and pth or "?"
  local cur = S.cfgByModel[k]
  local at = tonumber(st) or 0
  if cur and cur.adoptedAt ~= nil and at <= cur.adoptedAt then return false end
  local c = defaultCfg()
  -- Ethos storage is POSITIONAL: read() returns values in write order and ignores the key
  -- (QA sim 26.2.1, 2026-12-21). Every key wm.store writes is read here in the same order,
  -- wmOn included, or each setting after it lands in the wrong field.
  storage.read("wmOn")                       -- always on (W-01): a stored 3.x "off" is ignored
  c.on = true
  c.kill = asSrc(storage.read("wmKill"))      -- switches too: a boolean comes back for an empty slot
  c.live = asSrc(storage.read("wmLive"))
  local tl = tonumber(storage.read("wmTempLimit"))
  c.tempLimit = (tl and tl > 0) and tl or nil
  c.voltLimit = tonumber(storage.read("wmVoltLimit")) or 72
  for _, key in ipairs(wm.SENSORS) do
    c.sensors[key].src = asSrc(storage.read("wmSrc_" .. key))
    c.sensors[key].on = storage.read("wmOnS_" .. key) ~= false
    c.sensors[key].filled = false   -- pre-fill is per power-up, never persisted: rows still Not set get another try
  end
  -- 4.1 rows, after every 4.0 key (a 4.0 copy has none of these: the reads come back
  -- empty and the defaults stay)
  c.power = asSrc(storage.read("wmPower"))    -- 4.5.0: unused (Start follows the telemetry), kept in place
  c.show = (tonumber(storage.read("wmShow")) == 2) and 2 or 1
  c.timer = math.floor(tonumber(storage.read("wmTimer")) or 0)
  c.fuel = asSrc(storage.read("wmFuel"))
  c.tank = math.max(0, math.floor(tonumber(storage.read("wmTank")) or 0))
  c.timY = math.max(0, math.floor(tonumber(storage.read("wmTimY")) or 1))
  c.timR = math.max(0, math.floor(tonumber(storage.read("wmTimR")) or 0))
  c.fuelY = math.max(0, math.floor(tonumber(storage.read("wmFuelY")) or 0))
  c.fuelR = math.max(0, math.floor(tonumber(storage.read("wmFuelR")) or 0))
  for i = 1, 3 do
    local sw = asSrc(storage.read("wmModeSw" .. i))
    local tx = storage.read("wmModeTx" .. i)
    c.modes[i].sw = sw
    c.modes[i].text = type(tx) == "string" and string.sub(tx, 1, 12) or ""
  end
  c.lowIdle = asSrc(storage.read("wmLowIdle"))     -- 4.1.1, after every 4.1 key (4.2.0: unused, kept in place)
  c.layout = (tonumber(storage.read("wmLayout")) == 2) and 2 or 1   -- 4.4.0, after every 4.3 key; a number, so an empty slot's boolean reads as 1
  c.at, c.adoptedAt = st, at
  S.cfgByModel[k] = c
  return true
end

-- Write order is the read order (wm.adoptStored, after the counter's five keys in
-- W.write): never reorder, drop or insert a key without changing both, and keep 3.1.0's
-- order so an upgrade reads its stored copy correctly.
function wm.store(now)
  local c = wm.cfg()
  c.at = now or os.time()
  c.adoptedAt = c.at
  local function put(k, v) pcall(storage.write, k, v) end
  put("wmAt", c.at)
  put("wmOn", c.on == true)
  put("wmKill", c.kill)
  put("wmLive", c.live)
  put("wmTempLimit", c.tempLimit or 0)       -- 0 = use the default for the sensor's unit
  put("wmVoltLimit", c.voltLimit or 72)
  for _, key in ipairs(wm.SENSORS) do
    put("wmSrc_" .. key, c.sensors[key].src)
    put("wmOnS_" .. key, c.sensors[key].on ~= false)
  end
  -- 4.1: appended after every 4.0 key (positional storage: never move these up). The
  -- live switch is gone (W-23) but its slot above is still written as read, so a 4.0
  -- copy reads back in place and a downgrade keeps it.
  put("wmPower", c.power)
  put("wmShow", c.show or 1)
  put("wmTimer", c.timer or 0)
  put("wmFuel", c.fuel)
  put("wmTank", c.tank or 0)
  put("wmTimY", c.timY or 1)
  put("wmTimR", c.timR or 0)
  put("wmFuelY", c.fuelY or 0)
  put("wmFuelR", c.fuelR or 0)
  for i = 1, 3 do
    local m = c.modes and c.modes[i] or {}
    put("wmModeSw" .. i, m.sw)
    put("wmModeTx" .. i, m.text or "")
  end
  put("wmLowIdle", c.lowIdle)                       -- 4.1.1 (W-25); 4.2.0 has no setting, the slot stays (positional)
  put("wmLayout", c.layout or 1)                    -- 4.4.0: the Flight screen, 1 = big timer, 2 = split
end

-- A sensor picked by hand restarts that metric's history (one `sensor` row per real change).
-- The picker's setter fires on every wheel step; the sensor row (which starts that
-- metric's history over) is written once, when the form is saved, and only when
-- the sensor really differs from the one the form opened with.
-- 4.6.0 (Gihad 2026-12-27): no on/off switch per sensor. A row set to none is `on` = false in
-- its old storage slot (so a sensor switched off before 4.6.0 stays off): it reads as Not set
-- and the search never fills it. The sensor the form opened with is kept behind it, so
-- picking the same one again later does not restart its history.
function wm.sensorChanged(key, src)
  local s, snap = wm.cfg().sensors[key], S.sensorsAtOpen or {}
  S.sensorsAtOpen = snap
  if snap[key] == nil then snap[key] = asSrc(s.src) or false end
  local n = srcName(src)
  s.on = n ~= nil and n ~= "" and n ~= "---"          -- none can come as nil or as a "---" Source
  s.src, s.auto = s.on and src or snap[key] or nil, false     -- hand-picked: never swapped automatically
end

-- The metrics each sensor feeds (a sensor change restarts these).
local SENSOR_METRICS = { rpm = { "runup", "ftRpm" }, t1 = { "t1max", "spread" }, t2 = { "t2max", "spread" },
                         volt = { "sag" }, vfr24 = { "vfr24" }, vfr9 = { "vfr9" }, rssi24 = { "rssi24" }, rssi9 = { "rssi9" } }
wm.SENSOR_METRICS = SENSOR_METRICS

function wm.commitSensorChanges()
  local snap = S.sensorsAtOpen
  if not snap then return end
  S.sensorsAtOpen = nil
  local c = wm.cfg()
  -- 4.0 (Gihad 2026-12-21, card): the row names the METRICS the sensor feeds; 3.1.0
  -- wrote the sensor key (rpm, t1, t2, volt), which matches no metric, so those changes
  -- never restarted anything. Old rows stay as written (spec 1.0 frozen).
  local done, t = {}, os.time()
  for _, key in ipairs(wm.SENSORS) do
    local old = snap[key]
    local oldName = old ~= nil and (srcName(old) or "")
    local new = oldName and (srcName(c.sensors[key].src) or "")
    if oldName and new ~= oldName and S.loadedKey then
      for _, m in ipairs(SENSOR_METRICS[key] or { key }) do
        if not done[m] then
          done[m] = true
          local line = H.sensorLine(t, m, new)
          wm.appendLog(line)
          H.addRow(line)
        end
      end
    end
  end
end

function wm.cylinders()
  local c = wm.cfg()
  return (c.sensors.t2.on and c.sensors.t2.src) and 2 or 1
end

local function hasTable()
  local now = os.time()
  if S.hasAt == now and S.has then return S.has end    -- asked every tick; settings change slowly
  local c, has = wm.cfg(), S.has or {}
  for _, k in ipairs(wm.SENSORS) do has[k] = (c.sensors[k].on and c.sensors[k].src) and true or false end
  if wm.cylinders() == 1 then has.t2 = false end
  S.has, S.hasAt = has, now
  return has
end
wm.has = hasTable

-- ---------------------------------------------------------------- files

local function dir() return core.S.dir end
local function key() return core.S.key end
local function logPath() return dir() .. key() .. "_wm.csv" end
local function tracePath(slot) return dir() .. key() .. "_t" .. slot .. ".csv" end
local function tidxPath() return dir() .. key() .. "_tidx.csv" end   -- slot,start,counted per marker

-- verify: success means the file grew (a full card looks like success otherwise)
local function appendLine(path, line, verify)
  local before = nil
  if verify then
    local _, st = core.exists(path)
    before = (st and type(st.size) == "number") and st.size or nil
  end
  local f = io.open(path, "a")
  if not f then return false end
  local text = line .. "\n"
  if verify and S.needNl then text = "\n" .. text end     -- the last line lost its newline: fresh line first
  local ok = pcall(function() f:write(text) end)
  pcall(function() f:close() end)
  if not ok then return false end
  if before then
    local _, after = core.exists(path)
    if after and type(after.size) == "number" then
      if after.size >= before + #text then S.needNl = false return true end
      if after.size > before then S.needNl = true end        -- part of the row landed
      return false
    end
  end
  if verify then S.needNl = false end
  return true
end

local function queue(path, line)
  S.pending[#S.pending + 1] = { path = path, line = line }
  if #S.pending > 400 then table.remove(S.pending, 1) end   -- a dead card must not eat memory
end

function wm.appendLog(line)
  if not (dir() and key()) or not appendLine(logPath(), line, true) then
    queue((dir() and key()) and logPath() or "?", line)
    core.diag("wm_append_fail", "log")
    return false
  end
  return true
end

-- Writes the queued rows in order, once a second; the first failure ends the pass
-- (a full card fails them all, at ~12 ms a try).
function wm.flush()
  local kept, failed = {}, false
  for _, p in ipairs(S.pending) do
    if p.path == "?" and dir() and key() then p.path = logPath() end   -- queued before the model was bound
    if failed or not (p.path ~= "?" and appendLine(p.path, p.line, true)) then
      failed = true
      kept[#kept + 1] = p
    end
  end
  S.pending = kept
  return #kept
end


-- First line of each trace file: "#flight,<os.time>,<clock>"; since 4.3 a "#takeoff" line
-- follows it: the file holds the flight only, from the takeoff. pickSlot says which is reused.
local markerIn   -- defined below

-- Start time and counted marker of every trace slot, once per model load; onTrace
-- and startTrace keep them current, so no later lookup reads a trace file for them.
-- The trace index: one "slot,start,counted" line per marker written, so a model
-- load learns every slot's flight from a 200-byte file instead of scanning five
-- trace files. A slot whose index line does not match its header is scanned.
local function readTidx()
  local map, n = {}, 0
  local content = core.readFile(tidxPath())
  for line in (content or ""):gmatch("[^\r\n]+") do
    local slot, start, counted = string.match(line, "^(%d+),(%d+),(%d+)$")
    if slot then map[tonumber(slot)] = { start = tonumber(start), counted = tonumber(counted) } n = n + 1 end
  end
  S.tidxLines = n
  return map
end

local function noteMarker(slot, counted)
  S.slotMarker[slot] = counted
  if not (dir() and key()) then return end
  S.tidxLines = (S.tidxLines or 0) + 1
  if S.tidxLines > 40 then                 -- rewrite small: the current slots only
    local f = io.open(tidxPath(), "w")
    if f then
      pcall(function()
        for s2 = 1, wm.SLOTS do
          if S.slotMarker[s2] and S.slotTs[s2] then f:write(s2 .. "," .. S.slotTs[s2] .. "," .. S.slotMarker[s2] .. "\n") end
        end
      end)
      pcall(function() f:close() end)
      S.tidxLines = wm.SLOTS
    end
  else
    appendLine(tidxPath(), slot .. "," .. tostring(S.slotTs[slot] or 0) .. "," .. counted)
  end
end

local function scanSlots()
  S.slotTs, S.slotMarker = {}, {}
  local idx = readTidx()
  for slot = 1, wm.SLOTS do
    local f = io.open(tracePath(slot), "r")
    if f then
      local line = safe(function() return f:read(64) end)
      pcall(function() f:close() end)
      local ts = line and tonumber(string.match(line, "^#flight,(%d+)"))
      S.slotTs[slot] = ts or 0
      local e = idx[slot]
      if e and e.start == S.slotTs[slot] then S.slotMarker[slot] = e.counted
      else S.slotMarker[slot] = markerIn(slot) end
    end
  end
end

-- An empty slot, else a run that was never counted, else the oldest flight.
local function pickSlot()
  local best, bestTs = 1, nil
  for slot = 1, wm.SLOTS do
    if S.slotTs[slot] == nil then return slot end
  end
  for slot = 1, wm.SLOTS do
    if S.slotMarker[slot] == nil then return slot end
  end
  for slot = 1, wm.SLOTS do
    local ts = S.slotTs[slot]
    if bestTs == nil or ts < bestTs then best, bestTs = slot, ts end
  end
  return best
end

local function startTrace(now)
  if S.loadedKey ~= key() then scanSlots() end   -- the history can't be read: the files still say what they hold
  S.slot = pickSlot()
  S.traceLines, S.countedMarked = 0, false
  local path = tracePath(S.slot)
  pcall(os.remove, path)
  local names = {}
  local c = wm.cfg()
  for _, k in ipairs(wm.SENSORS) do names[#names + 1] = k .. "=" .. (srcName(c.sensors[k].src) or "") end
  appendLine(path, "#flight," .. os.time() .. "," .. string.format("%.2f", now) .. "," .. table.concat(names, ";") .. "\n#takeoff")
  S.slotTs[S.slot] = os.time()
  S.slotMarker[S.slot] = nil
end

local function fmt(v)
  if v == nil then return "" end
  if v == math.floor(v) then return tostring(math.floor(v)) end
  return string.format("%.2f", v)
end

local function markCounted()
  if S.countedMarked or not S.slot then return end
  local last = core.lastFlight()
  if last and last.ts then
    appendLine(tracePath(S.slot), "#counted," .. tostring(math.floor(last.ts)))
    S.countedMarked = true
    noteMarker(S.slot, math.floor(last.ts))
  end
end

local function onTrace(row)
  if not (dir() and key()) then return end
  local fl = F.current()
  if fl and fl.traceN == 1 then startTrace(os.clock()) end   -- the first sample after a takeoff
  if not S.slot then return end
  -- The "#counted" marker names the flight row this trace belongs to, so it can
  -- only be written once the counter has logged the flight (its delay runs for
  -- minutes after the takeoff that starts the tracker's flight). Written at the
  -- takeoff it carried the PREVIOUS flight's time (radio, 2026-11-22 flights).
  if fl and fl.countedAt and counted() then markCounted() end
  if S.traceLines >= TRACE_LINE_CAP then return end
  local line = table.concat({ fmt(row.t), fmt(row.rpm), fmt(row.t1), fmt(row.t2), fmt(row.volt), fmt(row.vfr24),
                              fmt(row.vfr9), fmt(row.rssi24), fmt(row.rssi9), fmt(row.thr), fmt(row.tel), fmt(row.eng) }, ",")
  if appendLine(tracePath(S.slot), line) then S.traceLines = S.traceLines + 1 end
end

-- The counted marker of a trace file, found by reading lines until it appears (it
-- sits a few minutes in), without loading the file. nil when there is none.
local FILE_COL = { t = 1, rpm = 2, t1 = 3, t2 = 4, volt = 5, vfr24 = 6, vfr9 = 7, rssi24 = 8, rssi9 = 9, eng = 12 }
markerIn = function(slot)
  local f = io.open(tracePath(slot), "r")
  if not f then return nil end
  local found = nil
  pcall(function()
    -- the marker lands within the ground rows plus the counter's delay (a few minutes);
    -- a trace with none (a ground-only session) must not be read to its end.
    -- 4.0: numeric 2 KB reads searched with string.find (C side, a few VM instructions
    -- per chunk), the tail of each chunk carried so a marker split across two is found.
    local carry, bytes, limit = "", 0, (GROUND_LINE_CAP + 200) * 60
    while bytes < limit do
      local s = f:read(2048)
      if s == nil or s == "" then break end
      bytes = bytes + #s
      local buf = carry .. s
      local m = string.match(buf, "\n#counted,(%d+)\r?\n")
      if m then found = tonumber(m) break end
      carry = string.sub(buf, -40)
    end
  end)
  pcall(function() f:close() end)
  return found
end

-- Read a trace file back as columns (t, eng and the fields asked for; false for a
-- missing value), at most traceKeep rows: every k-th line is parsed and the rest
-- skipped, so a 2000-line file costs one pass and a few KB, not a megabyte of row tables.
-- Streamed: a trace file can be 120 KB, and reading it whole kept two copies plus
-- a string per line alive at once. Pass one counts the lines, pass two parses
-- every step-th one; one line is in memory at a time.
-- Trace reading (4.0): a resumable job that reads numeric 2 KB chunks (BEST_PRACTICES 3a),
-- so the Detail of an older flight fills over a few wakeups instead of one ~14k tick.
-- wm.readTrace runs the same job to the end for the callers that need it at once.
local TRACE_CHUNKS = 1              -- chunks per wakeup
local TRACE_CHUNK = 640              -- bytes: a short flight keeps every row (~430 instr each, all fields); 1 KB of short rows was 12.9k (4f)

local function traceClose(job)
  if job and job.f then pcall(function() job.f:close() end) job.f = nil end
end

local function traceBegin(slot, fields)
  if not (dir() and key()) then return nil end
  local path = tracePath(slot)
  fields = fields or { "rpm", "t1", "t2", "volt", "vfr24", "vfr9", "rssi24", "rssi9" }
  -- the step comes from the file size (a row is ~55 bytes); the last line is always
  -- kept, so the plot always ends at the ignition-off moment
  local _, st = core.exists(path)
  local est = (st and type(st.size) == "number") and math.floor(st.size / 55) or (TRACE_LINE_CAP + GROUND_LINE_CAP)
  local f = io.open(path, "r")
  if not f then return nil end
  local want = { { "t", 1 }, { "eng", 12 } }
  for _, k in ipairs(fields) do if FILE_COL[k] then want[#want + 1] = { k, FILE_COL[k] } end end
  return { f = f, buf = "", pos = 1, lines = 0, lineNo = 0, size = TRACE_CHUNK,
           step = math.max(1, math.ceil(est / F.CFG.traceKeep)), want = want,
           out = { trace = F.newTrace(), n = 0 } }
end

local function traceLineIn(job, line)
  job.lines = job.lines + 1
  if string.sub(line, 1, 1) == "#" then
    local out = job.out
    if string.sub(line, 1, 8) == "#flight," then out.ts = tonumber(string.match(line, "^#flight,(%d+)"))
    elseif line == "#takeoff" then out.air = true
    elseif string.sub(line, 1, 9) == "#counted," then out.counted = tonumber(string.match(line, "^#counted,(%d+)")) end
  else
    job.lineNo = job.lineNo + 1
    if job.lineNo % job.step == 0 then wm.traceLine(job.out.trace, line, job.want) job.lastLine = nil
    else job.lastLine = line end
  end
end

local function traceFinish(job)
  traceClose(job)
  if job.lastLine then wm.traceLine(job.out.trace, job.lastLine, job.want) job.lastLine = nil end
  job.out.n = job.out.trace.n
  return "done"
end

-- Reads up to `chunks` chunks; returns "more" or "done". The chunk joins job.buf before
-- any line is parsed, and job.pos moves per line, so a slice cut short resumes cleanly.
local function traceStep(job, chunks)
  local cap = TRACE_LINE_CAP + GROUND_LINE_CAP + 10
  local find, sub, byte = string.find, string.sub, string.byte
  local tr, want, step = job.out.trace, job.want, job.step
  for _ = 1, chunks do
    local s = job.f:read(job.size)
    if s == nil or s == "" then
      local rest = sub(job.buf, job.pos)
      job.buf, job.pos = "", 1
      if rest ~= "" then traceLineIn(job, (string.gsub(rest, "\r$", ""))) end
      return traceFinish(job)
    end
    local buf = sub(job.buf, job.pos) .. s
    job.buf, job.pos = buf, 1
    local pos, ls, le = 1, nil, nil
    while true do
      local nl = find(buf, "\n", pos, true)
      if not nl then break end
      local e = nl - 1
      if byte(buf, e) == 13 then e = e - 1 end
      if byte(buf, pos) == 35 then                -- "#": a marker line
        traceLineIn(job, sub(buf, pos, e))
        ls = nil
      else
        -- a data line: only every step-th one is cut out and parsed; the rest are
        -- only counted (the last skipped one is kept as text at the chunk's end)
        job.lines = job.lines + 1
        local no = job.lineNo + 1
        job.lineNo = no
        if no % step == 0 then wm.traceLine(tr, sub(buf, pos, e), want) ls = nil job.lastLine = nil
        else ls, le = pos, e end
      end
      pos = nl + 1
      job.pos = pos
      if job.lines >= cap then
        if ls then job.lastLine = sub(buf, ls, le) end
        return traceFinish(job)
      end
    end
    if ls then job.lastLine = sub(buf, ls, le) end
  end
  return "more"
end

function wm.readTrace(slot, fields)
  local job = traceBegin(slot, fields)
  if not job then return nil end
  local ok, res = pcall(function()
    local r = "more"
    while r == "more" do r = traceStep(job, 8) end
    return r
  end)
  traceClose(job)
  if not ok then return nil end
  return job.out
end

-- One data line into the columns; a merged or short line (12 fields exactly) is skipped.
local BOUNDS = {}      -- field start positions of the line being parsed, reused
function wm.traceLine(tr, line, want)
  local n, pos = 0, 1
  BOUNDS[1] = 1
  while true do
    local c = string.find(line, ",", pos, true)
    n = n + 1
    if not c then BOUNDS[n + 1] = #line + 2 break end
    BOUNDS[n + 1] = c + 1
    pos = c + 1
  end
  if n ~= 12 then return end
  local i = tr.n + 1
  tr.n = i
  for _, w in ipairs(want) do
    local col = w[2]
    local v = tonumber(string.sub(line, BOUNDS[col], BOUNDS[col + 1] - 2))
    if v == nil then v = false end
    tr[w[1]][i] = v
  end
end

-- The trace of the flight the counter logged at ts. The "#counted" marker is
-- written when the count happens, minutes into the file, so the whole file is
-- searched (wakeup work only: the Detail is built in precompute, never in paint).
-- Until 2026-11-23 only the first 200 bytes were read and no trace was ever found.
local function slotFor(ts)
  if not (dir() and key()) then return nil end
  ts = math.floor(ts or 0)
  for slot = 1, wm.SLOTS do
    if S.slotMarker[slot] == ts then return slot end
  end
  -- No marker names this flight (traces written 2026-11-20 to 11-23 carry the previous
  -- flight's time): take the trace whose engine start is the latest one within the hour
  -- before the count, which is this flight's.
  scanSlots()
  for slot = 1, wm.SLOTS do                    -- the files may have been unreadable at power-up
    if S.slotMarker[slot] == ts then return slot end
  end
  -- a marker that names another flight on record makes the file that flight's: never show
  -- it here (this flight's own file may be missing). The latest rows are enough.
  local taken, rows = {}, H.rows()
  for i = #rows, math.max(1, #rows - 40), -1 do
    if rows[i].kind == "flight" then taken[rows[i].ts] = true end
  end
  local best, bestTs = nil, nil
  for slot = 1, wm.SLOTS do
    local start = S.slotTs[slot]
    if taken[S.slotMarker[slot] or 0] then start = nil end
    if start and start > 0 and start <= ts and ts - start <= 3600 and (bestTs == nil or start > bestTs) then
      best, bestTs = slot, start
    end
  end
  return best
end

function wm.traceFor(ts, fields)
  local slot = slotFor(ts)
  return slot and wm.readTrace(slot, fields) or nil
end

-- The Detail's timeline for the flight at ts, one slice per call (wakeup only).
-- Returns true once S.traceCache holds it (or false: no timeline kept).
local function dropTrace()
  traceClose(S.trJob)
  S.trJob, S.traceCache = nil, nil
end
wm.dropTrace = dropTrace

local function traceTick(ts)
  local tc = S.traceCache
  if tc and tc.ts == ts then return true end
  if S.orphans then return false end            -- a power-loss flight is being read: one file job at a time (4f)
  local job = S.trJob
  if job and job.ts ~= ts then traceClose(job) job = nil S.trJob = nil end
  if not job then
    job = traceBegin(slotFor(ts) or 0, nil)
    if not job then S.traceCache = { ts = ts, trace = false } return true end
    job.ts = ts
    S.trJob = job
    return false                                -- finding the file was this tick's work
  end
  local ok, res = pcall(traceStep, job, TRACE_CHUNKS)
  if not ok then
    if string.find(tostring(res), "instruction", 1, true) and job.size > 256 then
      job.size = math.floor(job.size / 2)       -- too big a slice for this radio: smaller reads
      return false
    end
    traceClose(job)
    S.trJob, S.traceCache = nil, { ts = ts, trace = false }
    core.diag("wm_traceerr", tostring(res))
    return true
  end
  if res == "more" then return false end
  local o = job.out
  S.trJob, S.traceCache = nil, { ts = ts, trace = o.trace, air = o.air,
                                 countedIn = (o.counted and o.ts) and (o.counted - o.ts) or nil }
  return false                                  -- build the Detail next tick (keeps this one light)
end

-- ---------------------------------------------------------------- history load and boot check

-- lines; only the last ~100 rows are judged. 4.0: 600/300 (was 400/200) because each flight
-- now has an fsetup line too, so Compare still reaches ~150 flights back (spec 1.1)
local HISTORY_TRIM_AT, HISTORY_TRIM_TO = 600, 300

-- Rewrites the history file to its tail, through a temp file (adopted at the next
-- load if power is lost between the remove and the rename).
local function trimHistoryFile(lines, total)
  local tmp = dir() .. key() .. "_wm.tmp"
  local text = table.concat(lines, "\n") .. "\n"
  local f = io.open(tmp, "w")
  if not f then return end
  local ok = pcall(function() f:write(text) end)
  pcall(function() f:close() end)
  if not ok or not os.rename then pcall(os.remove, tmp) return end
  pcall(os.remove, logPath())
  local rok, rres = pcall(os.rename, tmp, logPath())
  if not (rok and rres) then
    -- no working rename: write the tail straight into the log (the temp stays
    -- behind and is adopted at the next load if even this fails)
    local g = io.open(logPath(), "w")
    if g then
      local wok = pcall(function() g:write(text) end)
      pcall(function() g:close() end)
      if wok then pcall(os.remove, tmp) end
    end
  end
  core.diag("wm_trim", tostring(total) .. " to " .. tostring(HISTORY_TRIM_TO))
end

-- The history loads in slices across wakeups (rule 4e; 3.1.0 did it in one wakeup of
-- ~120k instructions at 400 lines): read 2 KB chunks keeping the last lines, parse a
-- few lines a tick, fold the ranges up to the last flight a few rows a tick, then finish.
-- Until it is done the Report says "Loading..." and the mark is blank, as at power-up.
local READ_CHUNKS, PARSE_STEP, FOLD_STEP = 3, 5, 9    -- per wakeup: 6 KB, 5 lines (~500 instr each), 9 rows (4f, 1k headroom)

local function closeLoad()
  local ld = S.ld
  S.ld = nil
  if ld and ld.f then pcall(function() ld.f:close() end) end
end

local function loadFailed(err)
  closeLoad()
  -- nothing of another model may stay live while this one cannot be read
  H.reset()
  S.loadError, S.loadedKey, S.lastRow, S.lastResult, S.lastSummary = err, nil, nil, nil, nil
  S.reportCache, S.detailCache, S.traceCache = nil, nil, nil
  dropTrace()
end

local function startLoad()
  closeLoad()
  if not (dir() and key()) then return end
  H.reset()
  S.loadedKey, S.lastRow, S.lastResult, S.lastSummary = nil, nil, nil, nil
  S.detailCache = nil
  dropTrace()
  if S.orphans then
    for _, o in ipairs(S.orphans) do if o.job then traceClose(o.job) end end
    S.orphans = nil
  end
  if not S.loadError then S.reportCache = nil end   -- after a failed read the counter page stays up while it retries
  local path, tmp = logPath(), dir() .. key() .. "_wm.tmp"
  local ld = { key = key(), path = path, phase = "read", keep = HISTORY_TRIM_TO, ring = {}, n = 0, sumLen = 0,
               carry = "", scale = 1 }
  local src = nil
  if core.exists(path) then src = path
  elseif core.exists(tmp) then src, ld.tmp = tmp, tmp     -- a trim interrupted by power loss
  else ld.phase = "lines" end
  if src then
    local f = io.open(src, "r")
    if not f then loadFailed("open failed") return end
    ld.f = f
  end
  S.ld = ld
end

-- 4.0 full-throttle rule (drop each run's first second, Gihad 2026-12-21): the FT RPM row
-- learns again once per model. The marker is a `sensor` row for the ftRpm metric (spec:
-- ts,sensor,metric,name), which starts that metric's range over; 3.1.0 reads it the same way.
local FT_MARK = ",sensor,ftRpm,"
local FT_NAME = "4.0 full-throttle rule"

local function addLine(ld, line)
  if string.find(line, FT_MARK, 1, true) then ld.ftLine = line end
  local n = ld.n + 1
  ld.n, ld.sumLen = n, ld.sumLen + #line
  ld.ring[((n - 1) % ld.keep) + 1] = line
end

-- One chunk: false at the end of the file. Lines are cut out of the chunk, never the file.
local function readChunk(ld)
  local chunk = ld.f:read(2048)
  if chunk == nil or chunk == "" then return false end
  local text = ld.carry .. chunk
  local pos = 1
  while true do
    local e = string.find(text, "\n", pos, true)
    if not e then break end
    addLine(ld, string.sub(text, pos, e - 1))
    pos = e + 1
  end
  ld.carry = string.sub(text, pos)
  return #chunk >= 2048
end

-- ---------------------------------------------------------------- plane setups (spec 1.1, W-20)

-- M<n>_setups.csv: ts,setup,id,engine,dia,pitch,note, append only; the highest id is the
-- current setup. Each flight row is followed by `<ts>,fsetup,<id>` in M<n>_wm.csv.
wm.ENGINES = { "DA-35", "DA-50", "DA-60", "DA-70", "DA-85", "DA-100L", "DA-120", "DA-150L", "DA-170",
  "DA-200L", "DA-215", "DLE-20", "DLE-35RA", "DLE-40", "DLE-55RA", "DLE-60", "DLE-65", "DLE-111",
  "DLE-120", "DLE-130", "DLE-170", "DLE-222", "GP-38", "GP-61", "GP-76", "GP-123" }

local function setupsPath(k) return dir() .. (k or key()) .. "_setups.csv" end
wm.setupsPath = setupsPath

-- Engines compare with case, spaces and hyphens ignored; a typed name that matches a
-- listed engine IS that engine (its listed spelling).
local function engKey(n) return string.lower((string.gsub(n or "", "[%s%-]", ""))) end
function wm.engineName(n)
  n = wm.cleanText(n)
  if n == "" then return "" end
  local k = engKey(n)
  for _, e in ipairs(wm.ENGINES) do if engKey(e) == k then return e end end
  return n
end

-- Commas and newlines become spaces; leading and trailing spaces go (the note and a typed engine).
function wm.cleanText(t)
  t = string.gsub(tostring(t or ""), "[,\r\n]", " ")
  return (string.gsub(t, "^%s+", ""):gsub("%s+$", ""))
end

-- Prop sizes are kept in tenths of an inch (245 = 24.5 in); 0 or nil = not set.
local function inches(tenths)
  if not tenths or tenths <= 0 then return "" end
  if tenths % 10 == 0 then return tostring(math.floor(tenths / 10)) end
  return string.format("%d.%d", math.floor(tenths / 10), tenths % 10)
end
wm.inches = inches

function wm.parseSetup(line)
  local f, pos = {}, 1
  while true do
    local c = string.find(line, ",", pos, true)
    if not c then f[#f + 1] = string.sub(line, pos) break end
    f[#f + 1] = string.sub(line, pos, c - 1)
    pos = c + 1
  end
  if f[2] ~= "setup" then return nil end
  local id = tonumber(f[3] or "")
  if not id then return nil end
  local function tenths(v) v = tonumber(v or "") return v and math.floor(v * 10 + 0.5) or 0 end
  return { ts = tonumber(f[1]) or 0, id = id, engine = wm.engineName(f[4]), dia = tenths(f[5]),
           pitch = tenths(f[6]), note = f[7] or "" }
end

-- The current setup of this model: the last valid row of its setups file, read in
-- 2 KB chunks over the wakeups after the history load (the file is small).
local function setupStep()
  local job = S.sj
  if not job then
    S.sj = { key = key(), carry = "", last = nil }
    job = S.sj
    job.f = io.open(setupsPath(), "r")
    if not job.f then S.sj, S.setup, S.setupKey = nil, nil, job.key return end
    return
  end
  if job.key ~= key() then pcall(function() job.f:close() end) S.sj = nil return end
  local s = job.f:read(2048)
  if s and s ~= "" then
    local buf = job.carry .. s
    local pos = 1
    while true do
      local nl = string.find(buf, "\n", pos, true)
      if not nl then break end
      local r = wm.parseSetup((string.gsub(string.sub(buf, pos, nl - 1), "\r$", "")))
      if r and (not job.last or r.id > job.last.id) then job.last = r end
      pos = nl + 1
    end
    job.carry = string.sub(buf, pos)
    return
  end
  if job.carry ~= "" then
    local r = wm.parseSetup((string.gsub(job.carry, "\r$", "")))
    if r and (not job.last or r.id > job.last.id) then job.last = r end
  end
  pcall(function() job.f:close() end)
  S.sj, S.setup, S.setupKey = nil, job.last, job.key
end

function wm.setup() return S.setupKey == key() and S.setup or nil end

-- The settings rows edit a copy; leaving settings (the first paint after the form)
-- appends a row when anything differs from the current setup.
function wm.setupEdit()
  if S.setupEditing then return S.setupEditing end
  local cur = wm.setup() or { engine = "", dia = 0, pitch = 0, note = "" }
  local listed = false
  for _, e in ipairs(wm.ENGINES) do if e == cur.engine then listed = true end end
  S.setupEditing = { key = key(), engine = listed and cur.engine or (cur.engine ~= "" and "Other" or ""),
                     other = listed and "" or cur.engine, dia = cur.dia or 0, pitch = cur.pitch or 0,
                     note = cur.note or "" }
  return S.setupEditing
end

function wm.setupLine(ts, r)
  return string.format("%d,setup,%d,%s,%s,%s,%s", ts, r.id, r.engine, inches(r.dia), inches(r.pitch), r.note)
end

local function setupCommit()
  local e = S.setupEditing
  S.setupEditing = nil
  -- the edit belongs to the model whose settings were open: it is written there, never to
  -- a model switched to since (build); dropped if that model's setup is not known
  local k = e and e.key
  if not (k and dir()) or S.setupKey ~= k then return end
  local engine = (e.engine == "Other") and wm.engineName(e.other) or e.engine
  local new = { engine = engine or "", dia = e.dia or 0, pitch = e.pitch or 0, note = wm.cleanText(e.note) }
  local cur = S.setup
  if cur then
    if cur.engine == new.engine and cur.dia == new.dia and cur.pitch == new.pitch and cur.note == new.note then return end
  elseif new.engine == "" and new.dia == 0 and new.pitch == 0 and new.note == "" then
    return                                       -- nothing entered, nothing to record
  end
  new.id = (cur and cur.id or 0) + 1
  new.ts = os.time()
  if appendLine(setupsPath(k), wm.setupLine(new.ts, new), true) then
    S.setup = new
    core.diag("wm_setup", k .. " " .. new.id)
  else
    core.diag("wm_append_fail", "setups")
  end
end
wm.setupCommit = setupCommit

-- The flight's fsetup row, straight after its flight row (in the same queue when the
-- card is refusing writes, so the two stay in order).
local function writeFsetup(ts, id)
  if not id then return end
  local line = H.fsetupLine(ts, id)
  if #S.pending > 0 then queue(logPath(), line) else wm.appendLog(line) end
  H.addRow(line)
end

local function finishLoad(ld)
  local path, lines, total, sumLen = ld.path, ld.lines, ld.n, ld.sumLen
  -- the last line lost its newline exactly when the size is one short of the lines plus a newline each
  local _, st = core.exists(path)
  local size = st and type(st.size) == "number" and st.size or nil
  S.needNl = (size ~= nil and total > 0 and size == sumLen + total - 1)
  if total > HISTORY_TRIM_AT then
    local keep = lines
    if ld.ftLine and lines[1] and not string.find(table.concat(lines, "\n"), ld.ftLine, 1, true) then
      keep = { ld.ftLine }                       -- the marker outlives the trim (else the row relearns)
      for i = 1, #lines do keep[i + 1] = lines[i] end
    end
    trimHistoryFile(keep, total)
  end
  S.loadedKey, S.loadError = key(), nil
  if not ld.ftLine then
    local line = H.sensorLine(os.time(), "ftRpm", FT_NAME)
    wm.appendLog(line)
    H.addRow(line)
    core.diag("wm_ftrule", key())
  end
  if S.deferred and #S.deferred > 0 then          -- flights closed while the history was unreadable
    local list = S.deferred
    S.deferred = nil
    for _, sum in ipairs(list) do
      sum.needsPopup = false                      -- too late for a pop-up: the mark and the Report carry it
      pcall(wm.judge, sum)
    end
  end
  S.reportCache, S.reportStamp, S.detailCache, S.detailKey, S.traceCache = nil, nil, nil, nil, nil
  dropTrace()
  S.lastResult, S.lastSummary, S.lastRow = nil, nil, nil
  scanSlots()
  -- a trace with a counted marker but no flight row = power lost mid-flight last time.
  -- Only a marker NEWER than the newest flight row qualifies: an older orphan (a flight
  -- missed two days ago) written now would become the "last flight" the home screen judges
  -- (seen 2026-11-23: the Skywing's mark said Not tracked for a two-day-old incomplete row)
  local newest = H.lastFlight()
  for slot = 1, wm.SLOTS do
    if S.slotTs[slot] then
      do
        local counted = S.slotMarker[slot]
        if counted and newest and counted < newest.ts then counted = nil end
        -- a flight the counter no longer has (erased by an older version, which leaves the
        -- sixth file behind) is not a lost one
        if counted and not newest and not core.flightNumberAt(counted) then counted = nil end
        if counted then
          local known = false
          for _, r in ipairs(H.rows()) do
            if r.kind == "flight" and r.ts == counted then known = true break end
          end
          if not known then
            -- read over the next wakeups (orphanStep), not in this tick (4c)
            S.orphans = S.orphans or {}
            S.orphans[#S.orphans + 1] = { slot = slot, counted = counted, key = key() }
          end
        end
      end
    end
  end
end

-- One flight row per counted flight (spec: no double count). A second close, or a
-- recovered power-loss flight, carrying a counted flight's time that already has its row
-- is dropped with a diag line (the QA simulator's replay ran on past the kill and closed
-- a 17 s ghost with the same time). Looks in the loaded rows only, never the file.
local function hasFlightRow(ts)
  local rows = H.rows()
  for i = #rows, 1, -1 do
    local r = rows[i]
    if r.kind == "flight" and r.ts == ts then return true end
  end
  return false
end

-- A flight whose power was lost mid-air (a counted marker, no flight row): its trace is
-- read in slices like the Detail's, then the incomplete row is written (once per boot).
local function orphanSum(o, tr)
  local sum = { ts = o.counted, complete = false, endReason = "incomplete", dur = 0, seen = {} }
  if tr and tr.n > 0 then
    sum.dur = math.floor((tr.t[tr.n] or 0) - (tr.t[1] or 0) + 0.5)
    for i = 1, tr.n do
      local a, b = tr.t1[i], tr.t2[i]
      if a then sum.t1max = math.max(sum.t1max or a, a) end
      if b then sum.t2max = math.max(sum.t2max or b, b) end
    end
  end
  return sum
end

local function orphanWrite(o, sum)
  if hasFlightRow(o.counted) then
    core.diag("wm_dupe", tostring(o.counted) .. " incomplete")
    return
  end
  local res = H.evaluate(sum, { has = hasTable(), cylinders = wm.cylinders() })
  local line = H.flightLine(sum, res)
  wm.appendLog(line)
  H.addRow(line)
  local su = wm.setup()
  writeFsetup(o.counted, su and su.id or nil)
  core.diag("wm_incomplete", tostring(o.counted))
end

local function orphanStep()
  local o = S.orphans[1]
  if not o.job and not o.read then
    o.job = traceBegin(o.slot, { "t1", "t2" }) or false
    if o.job then return end
  end
  if o.job then
    local ok, res = pcall(traceStep, o.job, TRACE_CHUNKS)
    if ok and res == "more" then return end
    traceClose(o.job)
    o.tr, o.job = ok and o.job.out.trace or nil, false
    o.read = true
    return                                      -- its figures, then its row: a turn each (4f)
  end
  if not o.sum then o.sum, o.tr = orphanSum(o, o.tr), nil return end
  table.remove(S.orphans, 1)
  if #S.orphans == 0 then S.orphans = nil end
  orphanWrite(o, o.sum)
end

local function loadStep()
  local ld = S.ld
  local phase = ld.phase
  if phase == "read" then
    local more = true
    for _ = 1, READ_CHUNKS do
      more = readChunk(ld)
      if not more then break end
    end
    if more then return end
    if ld.carry ~= "" then addLine(ld, ld.carry) end
    ld.carry = ""
    pcall(function() ld.f:close() end)
    ld.f = nil
    ld.phase = "lines"
    return
  elseif phase == "lines" then
    local out, n, keep = {}, ld.n, ld.keep
    local count = math.min(n, keep)
    for i = 1, count do out[i] = ld.ring[((n - count + i - 1) % keep) + 1] end
    ld.ring, ld.lines = nil, out
    if ld.tmp then pcall(os.rename, ld.tmp, ld.path) end
    ld.job = H.loadBegin(out)
    ld.phase = "parse"
  elseif phase == "parse" then
    if not H.loadStep(ld.job, math.max(1, math.floor(PARSE_STEP * ld.scale))) then return end
    H.loadEnd(ld.job)
    ld.job = nil
    -- the Report shows the newest flight against the ranges just before it
    local last = H.lastFlight()
    ld.target = last and (H.indexOf(last) or 1) - 1 or 0
    ld.phase = "fold"
  elseif phase == "fold" then
    if H.advance(ld.target, math.max(1, math.floor(FOLD_STEP * ld.scale))) then ld.phase = "finish" end
  elseif phase == "finish" then
    S.ld = nil
    finishLoad(ld)
  end
end

-- One slice of the load, under pcall. A slice that runs out of instructions is retried
-- smaller next tick; any other fault is a failed read (dashes and a retry, never zeros).
local function loadSlice()
  local ld = S.ld
  local ok, err = pcall(loadStep)
  if ok then return end
  err = tostring(err)
  if S.ld == ld and string.find(err, "instruction", 1, true) and ld.scale > 0.1 and (ld.phase == "parse" or ld.phase == "fold") then
    ld.scale = ld.scale / 2
    if ld.phase == "fold" then H.resetFold() end    -- a row may be half folded
    core.diag("wm_slice", ld.phase .. " " .. err)
    return
  end
  core.diag("wm_loaderr", err)
  loadFailed("read failed")
end

-- Erase in the counter wipes Wingman too (decision, part 3).
function wm.erase()
  if not (dir() and key()) then return end
  pcall(os.remove, logPath())
  for slot = 1, wm.SLOTS do pcall(os.remove, tracePath(slot)) end
  pcall(os.remove, tidxPath())
  pcall(os.remove, dir() .. key() .. "_wm.tmp")
  if S.ld then closeLoad() S.loadedKey = key() S.loadError = nil end   -- nothing left to load
  H.reset()
  S.markCache = nil
  S.reportCache, S.reportStamp, S.detailCache, S.detailKey, S.traceCache = nil, nil, nil, nil, nil
  dropTrace()
  S.slotTs, S.slotMarker, S.slot, S.pending, S.needNl = {}, {}, nil, {}, false
  S.lastResult, S.lastSummary, S.lastRow = nil, nil, nil
  resetTracker()
  core.diag("wm_erase", key())
end

-- ---------------------------------------------------------------- sources

-- The telemetry link: true, false, or nil when the radio gives no way to know. The Plane
-- power button (4.5.0) never takes nil as on; the flight tracker assumes the link is there.
local telTriedAt
function wm.telemetry()
  if not S.telSrc and telTriedAt ~= os.time() then     -- a lookup that failed at boot is tried again, once a second
    telTriedAt = os.time()
    S.telSrc = nil
    if CATEGORY_SYSTEM_EVENT and TELEMETRY_ACTIVE then
      S.telSrc = safe(system.getSource, { category = CATEGORY_SYSTEM_EVENT, member = TELEMETRY_ACTIVE })
    end
  end
  if not S.telSrc then return nil end
  local ok, st = pcall(S.telSrc.state, S.telSrc)
  return ok and st == true
end

local function sticks()
  if not S.sticks then
    S.sticks = {}
    if CATEGORY_ANALOG then
      for m = 0, 3 do
        local src = safe(system.getSource, { category = CATEGORY_ANALOG, member = m })
        S.sticks[m + 1] = src
        if src and srcName(src) == "Throttle" then S.thrIdx = m end
      end
    end
  end
  local out = S.stickVals or {}
  S.stickVals = out
  for i = 1, 4 do out[i] = S.sticks[i] and srcValue(S.sticks[i]) or nil end
  return out, out[S.thrIdx + 1]
end

local function switchOn(src)
  src = asSrc(src)
  if not src then return nil end
  local ok, st = pcall(src.state, src)
  return ok and st == true
end
wm.switchOn = switchOn

-- ---------------------------------------------------------------- replay (simulator only)

-- The replay code is its own file, loaded only in the simulator (4.1.1: ~7 KB the radio
-- never holds).
local function loadReplay()
  if S.replay ~= nil then return end
  S.replay = false
  local okv, ver = pcall(system.getVersion)
  if not (okv and type(ver) == "table" and ver.simulation) then return end   -- a stray file on a radio is ignored
  if M.need("wm_replay.lua") and M.wmrep then M.wmrep.load(S, core, REPLAY_FILES) end
end

local function replayValues(now)
  if not (S.replay and M.wmrep) then return nil end
  return M.wmrep.values(S, now)
end

-- ---------------------------------------------------------------- the wakeup

-- The counter logged a flight since the tracker last started over. (countedThisPower
-- is never cleared with one-count-per-cycle off, so it cannot be the signal: every
-- flight after the first would have begun "airborne" on the ground.)
counted = function()
  return core.S.lastLoggedAt ~= nil and core.S.lastLoggedAt ~= S.resetLoggedAt
end

resetTracker = function()
  S.resetLoggedAt = core.S.lastLoggedAt
  S.sawValue = {}                 -- which sensors have sent anything is per plane
  F.reset({ cylinders = wm.cylinders() })
  S.slot = nil
end

-- The pilot's takeoff signal: the counter's trigger switch is on (its delay is
-- running, or already ran out). Gihad, 2026-11-20: "the takeoff happens once
-- that logic switch flips; the 180-second delay only decides whether it counts".
local function airborne()
  local c = core.counter()
  return (c and c.startAt ~= nil) or counted()
end

local function buildInput(now)
  local c = wm.cfg()
  local has = hasTable()
  local inp = S.inp or {}          -- one table, refilled: every field is set below
  S.inp = inp
  inp.now, inp.on, inp.has, inp.tempC, inp.cylinders = now, c.on, has, wm.tempIsCelsius(), wm.cylinders()
  inp.tempLimit, inp.voltLimit = wm.tempLimit(), wm.voltLimit()
  for _, k in ipairs(wm.SENSORS) do inp[k] = nil end
  inp.tel, inp.counted, inp.airborne, inp.kill, inp.sticks, inp.thr = nil, nil, nil, nil, nil, nil
  local rp = replayValues(now)
  if rp then
    for k, v in pairs(rp) do inp[k] = v end
    inp.sticks = nil
    return inp
  end
  inp.tel = wm.telemetry() ~= false
  inp.counted = counted()
  inp.airborne = airborne()
  inp.kill = switchOn(c.kill)
  S.sawValue = S.sawValue or {}
  for _, k in ipairs(wm.SENSORS) do
    if has[k] then
      inp[k] = srcValue(c.sensors[k].src)
      if inp[k] ~= nil then S.sawValue[k] = true end
    end
  end
  recheckDuplicates(c, inp.tel)
  local st, thr = sticks()
  inp.sticks, inp.thr = st, thr
  return inp
end

function wm.init()
  -- a model renamed while the widget runs keeps its assistant settings (core moves its own)
  core.onPathChanged = function(old, new)
    if S.cfgByModel[old] and not S.cfgByModel[new] then S.cfgByModel[new] = S.cfgByModel[old] end
  end
  F.env.appendTrace = onTrace
  F.env.onFlightClosed = function(sum) wm.onFlightClosed(sum) end
  F.env.popup = function(sum) wm.popup(sum) end
  F.env.speak = function(v, unit) wm.speak(v, unit) end
  F.env.log = function(msg) core.diag("wm", msg) end
end

function wm.wakeup(now)
  -- Every widget instance calls this each tick; the tracker and sources are shared,
  -- so one run per tick is enough (the per-instance precompute stays in main.lua).
  -- Sampling runs five times a second, not on every ~22 Hz tick: each tick costs about
  -- fifteen source reads through the firmware (measured 20 ms a tick on the X20RS,
  -- 2026-11-25, a third of the processor all day). The tracker measures everything in
  -- seconds, with 2-second windows, and the replay harness proves it at 0.27 s spacing.
  -- The history load runs a slice on the ticks between samples, so it is done in a
  -- fraction of a second; a model switch mid-load starts over.
  local k = key()
  if S.ld and S.ld.key ~= k then closeLoad() end
  -- A file slice (the history, or a power-loss flight) and a sample never share a tick
  -- (4f: 10.8k and 11.6k, tester 2026-12-25). They take turns, so neither starves however
  -- far apart the wakeups are; the page's own preparation waits too (S.loadedAt).
  local due = not (S.lastTick and now >= S.lastTick and now - S.lastTick < wm.SAMPLE_SEC)
  local sliceTurn = not (due and S.sliced)
  local pageTurn = S.sampled and not due         -- the tick after a sample is the page's: its readings stay live
  S.sliced, S.sampled = false, false
  if k and k ~= S.loadedKey and dir() then
    if S.resetKey ~= k then                       -- a new model: the tracker starts over, once
      resetTracker()
      S.resetKey = k
    end
    if core.S.job then
      -- the counter's log is loading: one slice of that per tick is enough (4f: the two
      -- together were 14k on the boot tick). The history waits a tick or two.
    elseif S.ld and sliceTurn then
      loadSlice()
      S.sliced = true
      -- the last slice is a tick of its own: the sensors and the page's own preparation
      -- (which builds the Report) wait (4f: together they were 10,068 on an 80-flight
      -- history whose file predates the full-throttle rule)
      if not S.ld then S.lastTick, S.loadedAt = now, now end
      return
    elseif not S.ld and sliceTurn then           -- a file that never reads must not take the sampling's turns
      local t = os.time()
      if S.loadTriedAt ~= t then                  -- a failing load is retried once a second, not 22 times
        S.loadTriedAt = t
        startLoad()
        if S.ld then
          loadSlice()
          S.sliced = true
          return
        end
      end
    end
  end
  if S.setupEditing and (not S.formOpen or S.setupEditing.key ~= k) then setupCommit() end   -- settings were left (or the model changed)
  if not S.ld and k and S.loadedKey == k and (S.sj or S.setupKey ~= k) then setupStep() end
  if S.orphans and not S.ld then
    if S.orphans[1].key ~= nil and S.orphans[1].key ~= k then S.orphans = nil
    elseif sliceTurn and not pageTurn then
      orphanStep()
      S.sliced, S.loadedAt = true, now
      return
    end
  end
  if S.lastTick and now >= S.lastTick and now - S.lastTick < wm.SAMPLE_SEC then
    if S.find and wm.cfg().on then findStep() end   -- a running sensor search uses the ticks between samples
    return
  end
  S.lastTick, S.sampled = now, true
  if S.oldFolder == nil then wm.oldFolderPresent() end      -- two stats, once per power-up, never in paint
  local c = wm.cfg()
  local t = os.time()
  if t >= S.retryAt or t < S.retryAt - 70 then        -- a clock set back must not silence the retries
    S.retryAt = t + 1
    if #S.pending > 0 then wm.flush() end
  end
  if not c.on then
    if F.state() ~= "idle" and F.state() ~= "closed" then F.wakeup({ now = now, on = false }) end
    return
  end
  if S.findAsked then
    S.findAsked = nil
    if not (S.find and S.find.fromForm) then startFind("find", false, true) end   -- the page's ask wins over a background walk
    findStep()
  elseif S.find then
    findStep()
  elseif needPrefill(c) then
    startFind("find", false, false)
    findStep()
  end
  -- Closed lasts until the next power-up (the counter's memory is empty again) or,
  -- with one count per power cycle off, until the counter logs another flight.
  if F.state() == "closed" then
    local newCount = core.S.lastLoggedAt ~= nil and core.S.lastLoggedAt ~= S.lastLoggedSeen
    local triggerOff = not core.cfg().onePerCycle and core.counter().latched == false and core.counter().startAt == nil
    if not counted() or newCount or triggerOff then resetTracker() end
  end
  S.lastLoggedSeen = core.S.lastLoggedAt
  loadReplay()
  F.wakeup(buildInput(now))
  -- W-23: "after the flight" lasts until the engine starts again
  local eng = F.engineRunning() and true or false
  if S.afterFlight and S.engPrev == false and eng then S.afterFlight = nil end
  S.engPrev = eng
end

-- ---------------------------------------------------------------- callbacks

function wm.onFlightClosed(sum)
  S.justClosed = true            -- the Report is rebuilt next tick, not on top of this one (4f)
  if not sum.confirmed then
    -- the counter never logged it (assistant switched off during a ground run or
    -- before the count): there is no flight row to describe, so nothing is written
    core.diag("wm", "buffer dropped: " .. tostring(sum.endReason))
    return
  end
  local last = core.lastFlight()
  sum.ts = math.floor((last and last.ts) or os.time())
  markCounted()                  -- counted since the last timeline row: an unmarked file would be reused (4.3)
  -- settings left while this widget was off screen leave the edit uncommitted (no paint
  -- came to say the form closed); a flight means the form is long closed (build, step 5)
  if S.setupEditing then S.formOpen = false setupCommit() end
  local su = wm.setup()
  sum.setupId = su and su.id or nil            -- spec 1.1: the setup on the plane for this flight
  S.afterFlight, S.engPrev = true, F.engineRunning()   -- W-23: the live switch shows the report now
  if S.loadedKey ~= key() then
    -- the history could not be read (card hiccup): judged now, this flight would be
    -- "Learning 1 of 5" for ever. It waits until the history is back.
    sum.trace = nil                   -- the Detail can read the trace file; nothing pinned meanwhile
    S.deferred = S.deferred or {}
    S.deferred[#S.deferred + 1] = sum
    if #S.deferred > 5 then table.remove(S.deferred, 1) end
    core.diag("wm_deferred", tostring(sum.ts))
    return
  end
  wm.judge(sum)
end

-- Evaluates a closed flight against the history and writes its row.
function wm.judge(sum)
  if sum.ts and hasFlightRow(sum.ts) then
    core.diag("wm_dupe", tostring(sum.ts) .. " " .. tostring(sum.endReason) .. " " .. tostring(sum.dur))
    return
  end
  local res = H.evaluate(sum, { has = hasTable(), cylinders = wm.cylinders() })
  local line = H.flightLine(sum, res)
  wm.appendLog(line)
  S.lastRow = H.addRow(line)
  writeFsetup(sum.ts, sum.setupId)
  S.lastResult, S.lastSummary = res, sum
  if sum.trace then S.traceCache = { ts = sum.ts, trace = sum.trace, air = true } end  -- the one timeline kept in memory
  sum.trace = nil
  F.setNeedsPopup(sum, res.popup and not S.formOpen)
  -- Every widget shows the Report of this flight next, change or no change; Return
  -- goes back to the counter (Gihad, 2026-11-23). The pop-up, if any, opens over it.
  S.wantView = "report"
  S.wantId = (S.wantId or 0) + 1
  core.diag("wm_flight", tostring(sum.ts) .. " " .. tostring(sum.endReason) .. " changes=" .. res.nChanges)
end

local function unitWord(k)
  for _, m in ipairs(H.METRICS) do if m.key == k then return m.unit end end
end

function wm.fmtValue(k, v)
  if v == nil then return "--" end
  local u = unitWord(k)
  if u == "temp" then return string.format("%d°", math.floor(v + 0.5)) end
  if u == "rpm" then
    local n = math.floor(v + 0.5)
    if n >= 1000 then return string.format("%d,%03d", math.floor(n / 1000), n % 1000) end
    return tostring(n)
  end
  if u == "V" then return string.format("%.2f V", v) end
  if u == "%" then return string.format("%d%%", math.floor(v + 0.5)) end
  if u == "dB" then return string.format("%d dB", math.floor(v + 0.5)) end
  return tostring(v)
end

function wm.fmtRange(k, r, sep)
  if not r then return "--" end
  local u = unitWord(k)
  local function one(v)
    if u == "V" then return string.format("%.2f", v) end
    if u == "rpm" then return wm.fmtValue(k, v) end
    return tostring(math.floor(v + 0.5))
  end
  return one(r.lo) .. (sep or "-") .. one(r.hi)
end

function wm.popup(sum)
  local res = S.lastResult
  if not res or not res.popup then return end
  local lines, n = {}, 0
  for _, m in ipairs(H.METRICS) do
    local st = res.status[m.key]
    if st and (st.colour == "yellow" or st.colour == "red") then
      n = n + 1
      if n <= 3 then
        local rng = res.ranges[m.key]
        local detail
        if st.word == "Limit reached" then
          detail = "limit reached, " .. wm.fmtValue(m.key, sum[m.key])
        elseif st.word == "No data" then
          detail = "no data this flight"
        else
          detail = wm.fmtValue(m.key, sum[m.key]) .. (rng and (", usual " .. wm.fmtRange(m.key, rng, " to ")) or "")
            .. ", " .. string.lower(st.word)
        end
        lines[#lines + 1] = m.label
        lines[#lines + 1] = detail
      end
    end
  end
  if n > 3 then lines[#lines + 1] = "and " .. (n - 3) .. " more, see Show details" end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Keep watching: warn again if it repeats next flight."
  lines[#lines + 1] = "New normal: treat these values as usual from now on."
  local title = "Flight " .. tostring(core.view().lifetime or "") .. ": " .. n .. (n == 1 and " change" or " changes")
  local ts = sum.ts
  local buttons = {
    { label = "Keep watching", action = function() return true end },
    { label = "New normal", action = function()
        local metrics = {}
        for k, st in pairs(res.status) do
          if (st.colour == "yellow" or st.colour == "red") and sum[k] ~= nil then metrics[#metrics + 1] = k end
        end
        table.sort(metrics)
        local line = H.adoptLine(ts, metrics)
        wm.appendLog(line)
        H.addRow(line)
        return true
      end },
    { label = "Show details", action = function() S.wantView = "report" S.wantId = (S.wantId or 0) + 1 return true end },
  }
  pcall(system.playHaptic, "- . -")
  pcall(system.playTone, 1500, 150, 50)
  local ok, err = pcall(form.openDialog, { title = title, message = table.concat(lines, "\n"), buttons = buttons,
                                           width = 540, options = TEXT_LEFT, wakeup = function() end,
                                           paint = function() end, closeWhenClickOutside = false })
  if not ok then
    core.diag("wm_dialog_fail", tostring(err))
  else
    local shown = H.shownLine(ts)      -- recorded only for a pop-up that was really shown
    wm.appendLog(shown)
    H.addRow(shown)
  end
end

function wm.speak(v, unit)
  if unit == "V" then
    pcall(system.playNumber, v, UNIT_VOLT, 1)
  else
    pcall(system.playNumber, math.floor(v + 0.5), wm.tempIsCelsius() and UNIT_CELSIUS or UNIT_FAHRENHEIT, 0)
  end
end

-- ---------------------------------------------------------------- what the screens ask for

-- For the Live view: a metric's usual range and status word, from the report cache
-- (so it costs nothing in a paint). Returns range, word.
function wm.usual(k)
  local rep = wm.report()
  if not rep then return nil, nil end
  for _, r in ipairs(rep.rows) do if r.key == k then return r.range, r.word end end
  return nil, nil
end

-- Called from wakeup so the first paint of a view finds everything cached.
function wm.precompute(view, detailKey)
  if not wm.cfg().on then S.markCache = nil return end
  if S.justClosed then S.justClosed = nil return end
  local before = S.reportCache
  if view == "report" or view == "detail" or view == "live" or view == "home" then wm.report() end
  -- a Report rebuilt this tick leaves the Detail to the next one (each is a few k; 4f)
  if view == "detail" and detailKey and S.reportCache == before then wm.detail(detailKey) end
  -- the mark is pure over these; rebuilt only when one of them changes
  local st = F.state()
  if S.markVer ~= H.version or S.markRow ~= S.lastRow or S.markCount ~= core.S.version
     or S.markState ~= st or S.markKey ~= S.loadedKey then
    S.markVer, S.markRow, S.markCount, S.markState, S.markKey = H.version, S.lastRow, core.S.version, st, S.loadedKey
    S.markCache = wm.buildMark()
  end
end


function wm.formOpened() S.formOpen = true end
function wm.painted() S.formOpen = false end

-- 4.1: the live switch is gone (W-23); the phases move on their own (wm_phase.lua)
function wm.liveOn() return false end
-- The flight phase ("start", "flight", "report"; 4.2.0 has no "warm"), for the harness and QA's probes.
function wm.phase() return M.wmph and M.wmph.phase() or nil end

function wm.live() return F.live() end
-- From the flight's report until the next engine start (W-23, Gihad 2026-12-21).
function wm.afterFlight() return S.afterFlight == true end
-- 4.1.1: the counter has logged this flight (the phase hands a timer-started Flight over only then)
function wm.flightCounted() return counted() end
function wm.rows() return H.rows() end     -- harness only
function wm.state() return F.state() end

-- The home-screen result mark: text and colour name, or nil for no mark.
-- Paint reads the mark built by the last precompute; it never walks the history itself.
function wm.mark() return S.markCache end

function wm.buildMark()
  local c = wm.cfg()
  if not c.on or S.loadedKey == nil then return nil end
  local row = S.lastRow or H.lastFlight()
  if not row then return nil end
  -- the counter's latest flight has no Wingman row (flown with the assistant off,
  -- or still in the air): say so rather than show an older flight's verdict
  local last = core.lastFlight()
  if last and last.ts and math.floor(last.ts) ~= row.ts then
    local st = F.state()
    if st == "flight" or st == "ended" then return { text = "Tracking", colour = "grey" } end
    return { text = "Not tracked", colour = "grey" }
  end
  return wm.verdictFor(row)
end

-- One flight's verdict, in the words the mark and the Report headline share.
function wm.verdictFor(row)
  if not row.complete then return { text = "Not compared", colour = "grey" } end
  -- The mark is about the flight as a whole. "Learning" only while NO metric could be
  -- compared yet (a new plane); one row still learning is the report's business
  -- (Gihad, 2026-11-20: the mark gave no context for which metric was learning).
  local n, red, compared, learning = 0, false, false, nil
  for _, m in ipairs(H.METRICS) do
    local st = row.status and row.status[m.key]
    if st then
      if st.colour == "yellow" or st.colour == "red" then n = n + 1 end
      if st.colour == "red" then red = true end
      if st.colour == "green" then compared = true end
      if string.sub(st.word, 1, 8) == "Learning" then
        local k = tonumber(string.match(st.word, "Learning (%d+)")) or 0
        if not learning or k > learning.n then learning = { n = k, word = st.word } end
      end
    end
  end
  if n > 0 then return { text = n .. (n == 1 and " change" or " changes"), colour = red and "red" or "yellow" } end
  if compared or not learning then return { text = "All clear", colour = "green" } end
  return { text = learning.word, colour = "grey" }
end

-- The install folder is Wingman now; an old FlightCount2 folder beside it would
-- register the same widget twice. Checked once per power-up.
function wm.oldFolderPresent()
  if S.oldFolder == nil then
    S.oldFolder = false
    for _, p in ipairs({ "SCRIPTS:/FlightCount2/main.lua", "/scripts/FlightCount2/main.lua" }) do
      local ok, present = pcall(core.exists, p)
      if ok and present then S.oldFolder = true end
    end
  end
  return S.oldFolder
end

-- Status-line message, most important first, or nil.
function wm.status()
  local c = wm.cfg()
  if S.oldFolder then return "bad", "Delete the old FlightCount2 folder from scripts", "Delete old folder" end   -- copy H31 short form
  if not c.on then return nil end
  if #S.pending > 0 then return "bad", "Can't write flight data - retrying" end
  if S.loadError then return "bad", "Can't read flight data - retrying" end
  if not c.kill then return "warn", "Set the ignition switch in widget settings", "Set ignition" end   -- copy H31 short form
  return nil
end

-- Everything the Report needs for the last flight. Cached: walking the history
-- is wakeup work, never paint work (the 1.6 radio's paint budget is small).
function wm.report()
  local ver, cfgAt = (H.version or 0), wm.cfg().at
  -- the flight number comes from the counter's log, which may still be loading (4.0 slices)
  local cready = core.ready() == true
  if S.reportCache ~= nil and S.reportVer == ver and S.reportKey == S.loadedKey and S.reportRow == S.lastRow
     and S.reportCfgAt == cfgAt and S.reportCready == cready then
    return S.reportCache or nil
  end
  -- inside a paint or an event we only ever serve what is cached; the next wakeup rebuilds.
  -- While the history loads there is nothing to build from yet ("Loading...").
  if S.inPaint or S.ld then return S.reportCache or nil end
  S.reportCache, S.reportVer, S.reportKey, S.reportRow, S.reportCfgAt = wm.buildReport() or false, ver, S.loadedKey, S.lastRow, cfgAt
  S.reportCready = cready
  S.detailCache, S.detailKey = nil, nil
  return S.reportCache or nil
end

-- "loading" until the first build, then "ready" or "none" (no flight row on this model).
function wm.reportState()
  if S.reportCache == nil then return "loading" end
  return S.reportCache and "ready" or "none"
end

-- The row label for a metric, as the Report names it on this model.
local function rowLabel(m, cyl, has)
  local k, label = m.key, m.label
  if cyl == 1 and k == "t1max" then label = "Cylinder max temp" end
  if not has.vfr9 and k == "vfr24" then label = "VFR low" end
  if not has.rssi9 and k == "rssi24" then label = "RSSI low" end
  return label
end

local function tracked(k, has, cyl)
  return has[H.SENSOR_OF[k]] and not (cyl == 1 and (k == "t2max" or k == "spread"))
end

-- 4.0 (W-10): the Report is home before the first flight too, with dashes in every
-- row the model tracks (no rows at all = no sensors chosen, W-22). Words: copy H32.
local function emptyReport()
  local rows, has, cyl = {}, hasTable(), wm.cylinders()
  for _, m in ipairs(H.METRICS) do
    if tracked(m.key, has, cyl) then
      rows[#rows + 1] = { key = m.key, label = rowLabel(m, cyl, has), value = "--", usual = "--", word = "--", colour = "grey" }
    end
  end
  local bad = S.loadError ~= nil
  return {
    empty = true, number = nil, rows = rows, changes = {},
    result = bad and "Can't read flight data" or "No report yet",   -- copy H32 (ea2b37e)
    landed = "", learning = bad and "" or ("Learning 0 of " .. H.LEARNING),
    tempLimit = wm.tempLimit(), voltLimit = wm.voltLimit(), tempC = wm.tempIsCelsius(),
  }
end

function wm.buildReport()
  local row = S.lastRow or H.lastFlight()
  if not row then return emptyReport() end
  local adopted = H.adoptedFor(row)
  local rows, changes = {}, {}
  local has, cyl = hasTable(), wm.cylinders()
  -- ranges as they were before this flight: the row index minus one, one pass for all metrics
  local idx = nil
  for i, r in ipairs(H.rows()) do if r == row then idx = i break end end
  local before, seen = {}, {}
  if idx then before, seen = H.rangesAll(idx - 1) end
  local v = core.view()
  for _, m in ipairs(H.METRICS) do
    local k = m.key
    if tracked(k, has, cyl) then
      local st = row.status and row.status[k] or { word = "Not compared", colour = "grey" }
      if adopted[k] then st = { word = "Adopted", colour = "grey" } end
      -- flights before 3.1 said "Not compared" for a missing run-up; it was no run-up
      if k == "runup" and row.complete and st.word == "Not compared" then st = { word = "No run-up", colour = "grey" } end
      -- and under 10 s at full throttle in the air, now "Not enough data"
      if k == "ftRpm" and row.complete and st.word == "Not compared" and (row.ftSec or 0) < 10 then
        st = { word = "Not enough data", colour = "grey" }
      end
      local rng = before[k]
      local label = rowLabel(m, cyl, has)
      rows[#rows + 1] = { key = k, label = label, value = wm.fmtValue(k, row.v[k]), usual = wm.fmtRange(k, rng),
                          word = st.word, colour = st.colour, raw = row.v[k], range = rng, seen = seen[k] or 0 }
      if st.colour == "yellow" or st.colour == "red" then changes[#changes + 1] = k end
    end
  end
  local result = row.complete and wm.verdictFor(row).text or "Incomplete"   -- the same words as the mark
  return {
    ts = row.ts, number = core.flightNumberAt(row.ts) or v.lifetime, dur = row.dur, complete = row.complete, result = result, rows = rows,
    changes = changes, limitTemp = row.limitTemp, limitVolt = row.limitVolt,
    tempLimit = wm.tempLimit(), voltLimit = wm.voltLimit(), tempC = wm.tempIsCelsius(),
    reason = row.reason,
  }
end

-- Everything the Detail needs for one metric of the last flight. Cached per metric
-- alongside the report; the trace file read for an older flight happens once.
function wm.detail(k)
  local rep = wm.report()
  if not rep then return nil end
  local cache = S.detailCache
  if cache and cache[k] then return cache[k] end
  if S.inPaint then return nil end          -- in a paint or an event: the wakeup's precompute fills it
  if not M.wmdet then return nil end        -- 4.1.1: the Detail's file plans the plot; wakeup loads it first
  if rep.ts and k ~= "runup" and not traceTick(rep.ts) then return nil end   -- the timeline is still being read ("Loading...")
  local d = wm.buildDetail(k, rep)
  if not cache then cache = { order = {} } S.detailCache = cache end
  cache[k] = d
  local order = cache.order
  order[#order + 1] = k
  if #order > DETAIL_KEEP then cache[table.remove(order, 1)] = nil end   -- a few screens, not every metric
  return d
end

-- The first timeline row of the flight itself (4.3). Files written before 4.3 begin at the
-- engine start: the flight is their last `dur` seconds. ("#counted" is when the counter
-- logged it, its delay after the takeoff, so it can't be the takeoff.) A flight cut short
-- by a power loss has no such length: there it is the count less the delay in the settings.
local function flightFrom(tc, rep)
  local tr = tc.trace
  if not tr or tr.n < 1 or tc.air then return 1 end
  local T, from = tr.t, nil
  if rep.complete and (rep.dur or 0) > 0 then from = (T[tr.n] or 0) - rep.dur
    -- a file cut at its row limit ends before the flight did, so this lands too early:
    -- the count less the delay is the better guide there
    if from < -10 or (T[tr.n] or 0) >= TRACE_LINE_CAP * F.CFG.window then from = nil end
  end
  if not from and tc.countedIn then from = tc.countedIn - (tonumber(core.cfg().delay) or 0) end
  if not from then return 1 end
  local lo, hi = 1, tr.n                       -- times only grow: halve, don't walk
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if (T[mid] or 0) < from then lo = mid + 1 else hi = mid end
  end
  return lo
end

function wm.buildDetail(k, rep)
  local info
  for _, r in ipairs(rep.rows) do if r.key == k then info = r end end
  if not info then return nil end
  -- one timeline in memory at a time: the flight just flown (all columns), or the
  -- one read from its file (only the columns the Detail draws)
  local field = ({ t1max = "t1", t2max = "t2", spread = nil, ftRpm = "rpm", sag = "volt",
                   vfr24 = "vfr24", vfr9 = "vfr9", rssi24 = "rssi24", rssi9 = "rssi9" })[k]
  -- every column is read the first time (300 rows x 10 columns is small), so the
  -- next metric of the same flight costs no file access at all
  -- the timeline comes only from S.traceCache, filled in slices by traceTick (wm.detail);
  -- no cache = not read yet ("Loading..."); a harness fills it with wm.traceFor itself
  local tc = S.traceCache
  if k == "runup" then tc = { trace = false }        -- a ground reading: bars only, no graph (4.3)
  elseif not (tc and tc.ts == rep.ts) then
    if rep.ts then return nil end
    tc = { trace = false }
  end
  local trace = tc.trace or nil
  local first = flightFrom(tc, rep)
  -- two plain arrays, no table per point (a long flight's Detail was a ~10k tick, 4f)
  local pt, pv, np = {}, {}, 0
  if trace and field then
    local T, V = trace.t, trace[field]
    for i = first, trace.n do
      local v = V[i]
      if v then np = np + 1 pt[np] = T[i] pv[np] = v end
    end
  elseif trace and k == "spread" then
    local T, A, B = trace.t, trace.t1, trace.t2
    for i = first, trace.n do
      local a, b = A[i], B[i]
      if a and b then np = np + 1 pt[np] = T[i] pv[np] = (b > a) and (b - a) or (a - b) end
    end
  end
  local limit, other = nil, nil
  if k == "t1max" or k == "t2max" then
    limit = rep.tempLimit
    for _, r in ipairs(rep.rows) do                  -- the other cylinder: a limit it reached colours both
      if (r.key == "t1max" or r.key == "t2max") and r.key ~= k then other = r.raw end
    end
  end
  if k == "sag" then limit = rep.voltLimit end
  local idx = 0
  for i, c in ipairs(rep.changes) do if c == k then idx = i end end
  -- why a run-up or full-throttle RPM has no value, and what makes one count (Gihad,
  -- 2026-12-14). The seconds come from the flight just landed; older rows say the rule.
  local hint = nil
  local sum = S.lastSummary and S.lastSummary.ts == rep.ts and S.lastSummary or nil
  if k == "runup" and info.raw == nil and (info.word == "No run-up" or info.word == "Short run-up") then
    if sum and sum.runupShort then
      hint = string.format("Full throttle held %d s on the ground. Hold it for 4 s to compare.", math.floor(sum.runupShort))
    elseif sum and sum.runupRoll then
      hint = string.format("Full throttle ended %d s before takeoff, so it counted as the takeoff roll. Wait 10 s.", sum.runupRoll)
    else
      hint = "Hold full throttle on the ground for 4 s, at least 10 s before takeoff, to compare."
    end
  elseif k == "ftRpm" and info.raw == nil and info.word == "Not enough data" then
    hint = "Under 10 s at full throttle in the air, so no comparison."
  end
  -- the bars' flight numbers (a flight with no value leaves a gap in the numbers, so they
  -- are looked up, not counted back) and whether the last bar is this flight
  local trend = H.trend(k, 12)
  -- no bars: one line where they go, saying why (design; copy D12, D13)
  local noBars = nil
  if #trend == 0 then
    if trend.stop == FT_NAME then noBars = "Relearning. Bars start with the next flight."
    elseif trend.stop then noBars = "Sensor changed. Bars start with the next flight."
    elseif k == "runup" then noBars = "No run-ups recorded yet." end
  end
  for _, t in ipairs(trend) do
    t.num = core.flightNumberAt(t.ts)
    t.this = (t.ts == rep.ts)
  end
  local d = { key = k, label = info.label, hint = hint, value = info.value, usual = info.usual, word = info.word, colour = info.colour,
           range = info.range, pt = pt, pv = pv, np = np, limit = limit, trend = trend, noBars = noBars, raw = info.raw,
           seen = info.seen, other = other,
           changeIndex = idx, changeCount = #rep.changes, changes = rep.changes, number = rep.number, complete = rep.complete }
  if wm.preparePlot then wm.preparePlot(d) end   -- the screen's plot, built here so paint only draws
  return d
end

M.wm = wm
end
