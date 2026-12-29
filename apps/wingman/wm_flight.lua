-- Wingman flight tracker: follows the plane from engine start to engine kill,
-- samples the sensors, speaks the two in-flight limits, and hands a finished
-- flight summary to whoever registered for it.
--
-- Pure logic. It never touches Ethos directly: the widget (or the replay
-- harness) builds one `inp` table per wakeup from the sources and passes it to
-- F.wakeup(inp). Everything the tracker wants to do in the outside world goes
-- through F.env callbacks. That is what makes it testable on a Mac against the
-- real telemetry logs before it ever runs on the radio.
--
-- inp fields (nil = no data for that reading):
--   now       seconds, fractional (os.clock on the radio)
--   on        Wingman assistant switched on
--   tel       telemetry link currently active (true/false)
--   airborne  the counter's trigger is on (the pilot's takeoff signal) or the flight is counted
--   counted   the counter has counted a flight this power-up (the trigger stayed on for the delay)
--   kill      ignition kill position active (true/false), nil = no switch set
--   rpm, t1, t2, volt, vfr24, vfr9, rssi24, rssi9   sensor values
--   thr       throttle stick, -1024..1024
--   sticks    { a, e, t, r } stick values, -1024..1024
--   tempC     true when the temperature sensors report Celsius
--   has       { rpm=bool, t1=bool, t2=bool, volt=bool, vfr24=bool, ... } sensor configured
--   cylinders 1 or 2 (from settings; 2 when absent)
--
-- Design: docs/WINGMAN_DESIGN.md part 1 (states), part 3 section 18 (numbers).

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Wingman 4.0.0.
return function(M)

local F = {}

F.CFG = {
  rpmRun = 1000,      -- RPM above this ...
  runHold = 2,        -- ... for this many seconds = engine running
  stopHold = 3,       -- RPM exactly zero for this long = engine stopped
  telLost = 10,       -- telemetry gone this long in Flight = flight ended
  dropSettle = 2,     -- ignore samples this long after telemetry returns
  thrFull = 973,      -- 95 % of +1024
  ftQualify = 10,     -- seconds at full throttle needed for a full-throttle RPM value
  ftSettle = 1,       -- 4.0: the first second of each in-air full-throttle run is dropped (Gihad,
                      -- 2026-12-21: it reads 200-350 RPM low while the engine clears); it does
                      -- not count toward ftQualify either
  runupHold = 4,      -- full throttle held this long on the ground = a run-up (Gihad, 2026-11-20: 4 s)
  runupTail = 2,      -- the value is the median of the hold's last seconds
  runupBeforeTakeoff = 10, -- a hold that ended closer to the trigger than this is the takeoff roll
  runupTry = 1,       -- a shorter full-throttle hold on the ground is a "Short run-up" (2026-12-14)
  stillSec = 2,       -- sticks still this long before the beep after a landing
  stillDead = 20,     -- per-wakeup movement below this counts as still
  window = 2,         -- sample window, seconds
  traceKeep = 300,    -- in-memory timeline rows before it is thinned (10 min at 2 s; the Detail draws 150)
  voltKeep = 600,     -- sag windows kept before thinning (20 min at 2 s)
  rpmEvery = 0.5,     -- collect at most one RPM reading per this interval
  vMin = 3.7,         -- voltage below this is not a reading
  tLo = { F = 0, C = -20 }, tHi = { F = 600, C = 320 },
  tempLimit = { F = 375, C = 190 },
  voltLimit = 7.2,
  limitHold = 3,      -- condition must hold this long before it speaks
  limitRepeat = 5,    -- and repeats every this many seconds
  sagWindow = 5,      -- samples each side of the low for the sag reference
  sagMinSamples = 5,
  rpmBucket = 10,     -- histogram bucket for the full-throttle median
}

-- callbacks the host fills in
F.env = {
  appendTrace = function(row) end,        -- one 2-second sample, as a table
  onFlightClosed = function(summary) end, -- the finished (or abandoned) flight
  popup = function(summary) end,          -- beep and vibrate: this flight has something to look at
  speak = function(value, unit) end,      -- unit = "V" or "temp"
  log = function(msg) end,                -- diagnostics
}

local S -- module state, shared by every widget instance

local function plausibleTemp(v, tempC)
  if type(v) ~= "number" then return nil end
  local u = tempC and "C" or "F"
  if v < F.CFG.tLo[u] or v > F.CFG.tHi[u] then return nil end
  return v
end

local function plausibleVolt(v)
  if type(v) ~= "number" or v < F.CFG.vMin then return nil end
  return v
end

local function num(v) if type(v) == "number" then return v end return nil end

-- The in-memory timeline is stored as columns (one array per field, false for a
-- missing value): a row table per sample cost ~570 bytes, a column slot ~16.
F.TRACE_COLS = { "t", "rpm", "t1", "t2", "volt", "vfr24", "vfr9", "rssi24", "rssi9", "eng" }
local function newTrace()
  local tr = { n = 0 }
  for _, c in ipairs(F.TRACE_COLS) do tr[c] = {} end
  return tr
end
F.newTrace = newTrace

local function newFlight(now)
  return {
    startAt = now, countedAt = nil, endedAt = nil, endReason = nil,
    t1max = nil, t2max = nil, runup = nil, runupSec = 0,
    ftHist = {}, ftN = 0, ftSec = 0, lastRpmAt = nil,
    volts = {},            -- window minima, in order, for the sag
    vfr24 = nil, vfr9 = nil, rssi24 = nil, rssi9 = nil,
    dropouts = 0, limitTemp = false, limitVolt = false, engineStopAt = nil,
    trace = newTrace(),    -- in-memory samples for the detail view (columns)
    seen = {},             -- metric -> true once any data arrived
  }
end

function F.reset(opts)
  opts = opts or {}
  S = {
    state = "idle", flight = nil, closedSummary = nil,
    engine = false, rpmHighSince = nil, rpmZeroSince = nil,
    telLostAt = nil, telBackAt = nil, lastTel = nil,
    win = nil, winAt = nil,
    thrFullSince = nil, runupReadings = nil, runupLastAt = nil,
    sticks = nil, stillSince = nil,
    tempOverSince = nil, voltUnderSince = nil, lastSpokeAt = nil, lastSpoke = nil,
    killPrev = nil, countedPrev = false, airPrev = false, flightCounted = false,
    live = {},
    cylinders = opts.cylinders or 2,
  }
end
F.reset()

function F.state() return S.state end
-- 4.1.1 (W-25): telemetry now (true/false, nil before the first sample) and since when it is gone
function F.telemetry() return S.lastTel, S.telLostAt end
function F.engineRunning() return S.engine end
function F.live() return S.live end
function F.current() return S.flight end

-- ---------------------------------------------------------------- helpers

-- One step of the timeline thinning started in sampleWindow: keeps every second row,
-- `cols` columns at a time; tr.n drops to the new length once every column is done. One a
-- sample: two cost 6.4k of the wakeup's 10k and went over it when other work fell on the
-- same wakeup (4.6.0 too, found in 4.6.1). Ten columns take 2 s; the next row comes after 4.
local THIN_COLS = 1
-- 4.3: the timeline is the flight only (Gihad, 2026-12-25): it starts empty at the takeoff
-- and its times count from there. A ground run keeps none.
local function takeoff(fl, now)
  fl.countedAt = now
  fl.trace, fl.traceN, fl.traceEvery, fl.thin = newTrace(), 0, 1, nil
end

local function thinStep(fl, cols)
  local th, tr = fl.thin, fl.trace
  for _ = 1, cols do
    local c = F.TRACE_COLS[th.ci]
    if not c then break end
    local col = tr[c]
    for i = 1, th.m do col[i] = col[2 * i - 1] end
    for i = th.m + 1, th.n do col[i] = nil end
    th.ci = th.ci + 1
  end
  if not F.TRACE_COLS[th.ci] then tr.n = th.m fl.thin = nil end
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function histMedian(hist, n)
  if n == 0 then return nil end
  local keys = {}
  for k in pairs(hist) do keys[#keys + 1] = k end
  table.sort(keys)
  local target, acc = (n + 1) / 2, 0
  for _, k in ipairs(keys) do
    acc = acc + hist[k]
    if acc >= target then return k * F.CFG.rpmBucket end
  end
  return keys[#keys] * F.CFG.rpmBucket
end

-- The single lowest reading against the voltage in the 20 s around it: the low is
-- the worst value of its 2-second window, the reference the mean of the
-- neighbouring windows (5 each side), so the pack running down is not sag.
local function sagOf(volts)
  local n = #volts
  if n < F.CFG.sagMinSamples + 1 then return nil end
  local mi, mv = 1, volts[1].lo
  for i = 2, n do if volts[i].lo < mv then mi, mv = i, volts[i].lo end end
  local ref = {}
  for i = math.max(1, mi - F.CFG.sagWindow), math.min(n, mi + F.CFG.sagWindow) do
    if i ~= mi then ref[#ref + 1] = volts[i].mean end
  end
  if #ref < F.CFG.sagMinSamples then return nil end
  local m = median(ref)
  local sag = m - mv
  if sag < 0 then sag = 0 end
  return math.floor(sag * 100 + 0.5) / 100
end

local function maxOf(a, b)
  if a == nil then return b end
  if b == nil then return a end
  return a > b and a or b
end

local function minOf(a, b)
  if a == nil then return b end
  if b == nil then return a end
  return a < b and a or b
end

-- ---------------------------------------------------------------- summary

local function summarize(fl, now, reason, complete)
  local s = {
    startAt = fl.startAt, countedAt = fl.countedAt, endedAt = now, endReason = reason,
    confirmed = S.flightCounted and true or false,   -- the counter logged this flight
    complete = complete and true or false,
    dur = fl.countedAt and math.floor(now - fl.countedAt + 0.5) or 0,
    t1max = fl.t1max, t2max = fl.t2max,
    spread = (fl.t1max and fl.t2max) and math.abs(fl.t2max - fl.t1max) or nil,
    runup = fl.runup, runupShort = fl.runupShort and math.floor(fl.runupShort * 10 + 0.5) / 10 or nil,
    runupRoll = fl.runupRoll and math.floor(fl.runupRoll + 0.5) or nil,
    ftRpm = (fl.ftSec >= F.CFG.ftQualify) and histMedian(fl.ftHist, fl.ftN) or nil,
    ftSec = math.floor(fl.ftSec + 0.5),
    sag = sagOf(fl.volts),
    vfr24 = fl.vfr24, vfr9 = fl.vfr9, rssi24 = fl.rssi24, rssi9 = fl.rssi9,
    dropouts = fl.dropouts, limitTemp = fl.limitTemp, limitVolt = fl.limitVolt,
    engineStopAt = fl.engineStopAt and math.floor(fl.engineStopAt - fl.startAt + 0.5) or nil,
    seen = fl.seen,
    -- landed while it was being thinned: finishing it here cost 17k (tester, 4.6.1); the
    -- Detail reads the flight's file instead
    trace = not fl.thin and fl.trace or nil,
  }
  return s
end

local function closeFlight(now, reason, complete)
  local fl = S.flight
  if not fl then return nil end
  local sum = summarize(fl, now, reason, complete)
  S.closedSummary = sum
  S.flight = nil
  local ok, e = pcall(F.env.onFlightClosed, sum)
  if not ok then pcall(F.env.log, "onFlightClosed: " .. tostring(e)) end
  return sum
end

-- ---------------------------------------------------------------- per-wakeup pieces

local function updateTelemetry(inp)
  local tel = inp.tel and true or false
  if S.lastTel == nil then S.lastTel = tel end
  if tel ~= S.lastTel then
    if tel then
      S.telBackAt = inp.now
      S.telLostAt = nil
    else
      S.telLostAt = inp.now
      if S.state == "flight" and S.flight then S.flight.dropouts = S.flight.dropouts + 1 end
    end
    S.lastTel = tel
  end
  if not tel then
    if not S.telLostAt then S.telLostAt = inp.now end
    return false
  end
  if S.telBackAt and inp.now - S.telBackAt < F.CFG.dropSettle then return false end
  return true -- samples usable
end

local function updateEngine(inp, usable)
  local has = inp.has or {}
  if has.rpm then
    local rpm = usable and num(inp.rpm) or nil
    if rpm and rpm > F.CFG.rpmRun then
      S.rpmHighSince = S.rpmHighSince or inp.now
      S.rpmZeroSince = nil
      if not S.engine and inp.now - S.rpmHighSince >= F.CFG.runHold then
        S.engine = true
      end
    elseif rpm == 0 then
      S.rpmHighSince = nil
      S.rpmZeroSince = S.rpmZeroSince or inp.now
      if S.engine and inp.now - S.rpmZeroSince >= F.CFG.stopHold then
        S.engine = false
        if S.flight and not S.flight.engineStopAt then S.flight.engineStopAt = inp.now end
      end
    else
      -- nil (no data) or a low non-zero reading: neither starts nor stops the engine,
      -- except that telLost seconds without data (receiver off, out of range) ends it:
      -- a stall followed by switching the plane off used to leave the engine "running"
      -- for the rest of the session, writing a row to the card every 2 s.
      S.rpmHighSince = nil
      if rpm == nil then
        S.rpmZeroSince = nil
        if S.engine and S.telLostAt and inp.now - S.telLostAt >= F.CFG.telLost then
          S.engine = false
          if S.flight and not S.flight.engineStopAt then S.flight.engineStopAt = inp.now end
        end
      end
    end
    return
  end
  -- no RPM sensor: fall back to the ignition switch, then to flight in progress
  if inp.kill ~= nil then
    S.engine = (inp.kill == false)
  else
    S.engine = (S.state == "flight")
  end
end

local function updateSticks(inp)
  local st = inp.sticks
  if type(st) ~= "table" then
    -- no stick data at all (harness, or analog read failing): count as still
    S.stillSince = S.stillSince or inp.now
    return
  end
  if S.sticks then
    local moved = false
    for i = 1, 4 do
      local a, b = num(st[i]), num(S.sticks[i])
      if a and b and math.abs(a - b) > F.CFG.stillDead then moved = true end
    end
    if moved then S.stillSince = nil else S.stillSince = S.stillSince or inp.now end
  end
  local keep = S.sticks or {}
  keep[1], keep[2], keep[3], keep[4] = st[1], st[2], st[3], st[4]
  S.sticks = keep
end

local function sticksStill(now)
  return S.stillSince ~= nil and now - S.stillSince >= F.CFG.stillSec
end

local function updateLimits(inp, usable)
  if not inp.on then return end
  local has = inp.has or {}
  local unitT = inp.tempC and "C" or "F"
  local tLimit = inp.tempLimit or F.CFG.tempLimit[unitT]
  local vLimit = inp.voltLimit or F.CFG.voltLimit
  local hot = nil
  if usable and S.engine then
    local t1 = has.t1 and plausibleTemp(inp.t1, inp.tempC) or nil
    local t2 = (has.t2 and S.cylinders == 2) and plausibleTemp(inp.t2, inp.tempC) or nil
    hot = maxOf(t1, t2)
  end
  if hot and hot > tLimit then
    S.tempOverSince = S.tempOverSince or inp.now
  else
    S.tempOverSince = nil
  end
  local v = (usable and has.volt) and plausibleVolt(inp.volt) or nil
  if v and v < vLimit then
    S.voltUnderSince = S.voltUnderSince or inp.now
  else
    S.voltUnderSince = nil
  end
  local tempActive = S.tempOverSince and inp.now - S.tempOverSince >= F.CFG.limitHold
  local voltActive = S.voltUnderSince and inp.now - S.voltUnderSince >= F.CFG.limitHold
  if S.flight then
    if tempActive then S.flight.limitTemp = true end
    if voltActive then S.flight.limitVolt = true end
  end
  if not tempActive and not voltActive then S.lastSpokeAt = nil S.lastSpoke = nil return end
  if S.lastSpokeAt and inp.now - S.lastSpokeAt < F.CFG.limitRepeat then return end
  local which
  if tempActive and voltActive then
    which = (S.lastSpoke == "temp") and "V" or "temp"
  else
    which = tempActive and "temp" or "V"
  end
  S.lastSpokeAt, S.lastSpoke = inp.now, which
  if which == "temp" then pcall(F.env.speak, hot, "temp") else pcall(F.env.speak, v, "V") end
end

local function sampleWindow(inp, usable)
  -- running minima inside the current window, plus the window close every 2 s
  local fl = S.flight
  if not fl then return end
  if fl.thin then thinStep(fl, THIN_COLS) end
  local has = inp.has or {}
  if not S.win then S.win, S.winAt = {}, inp.now end
  local w = S.win
  if usable then
    if has.volt then
      local v = plausibleVolt(inp.volt)
      if v then w.volt = minOf(w.volt, v) w.vSum = (w.vSum or 0) + v w.vN = (w.vN or 0) + 1 fl.seen.volt = true end
    end
    if has.vfr24 then local v = num(inp.vfr24) if v then w.vfr24 = minOf(w.vfr24, v) fl.seen.vfr24 = true end end
    if has.vfr9 then local v = num(inp.vfr9) if v then w.vfr9 = minOf(w.vfr9, v) fl.seen.vfr9 = true end end
    if has.rssi24 then local v = num(inp.rssi24) if v then w.rssi24 = minOf(w.rssi24, v) fl.seen.rssi24 = true end end
    if has.rssi9 then local v = num(inp.rssi9) if v then w.rssi9 = minOf(w.rssi9, v) fl.seen.rssi9 = true end end
    if has.t1 then local v = plausibleTemp(inp.t1, inp.tempC) if v then w.t1 = v fl.seen.t1 = true end end
    if has.t2 and S.cylinders == 2 then local v = plausibleTemp(inp.t2, inp.tempC) if v then w.t2 = v fl.seen.t2 = true end end
    if has.rpm then local v = num(inp.rpm) if v then w.rpm = v fl.seen.rpm = true end end
    w.thr = num(inp.thr) or w.thr
  end
  -- temperature maxima and full-throttle readings are per wakeup, while the engine runs
  if usable and S.engine then
    if w.t1 then fl.t1max = maxOf(fl.t1max, w.t1) end
    if w.t2 then fl.t2max = maxOf(fl.t2max, w.t2) end
  end
  if inp.now - S.winAt >= F.CFG.window and S.state ~= "flight" then
    S.win, S.winAt = {}, inp.now            -- on the ground: no timeline (4.3), only the running maxima
  elseif inp.now - S.winAt >= F.CFG.window then
    local row = { t = inp.now - fl.countedAt, rpm = w.rpm, t1 = w.t1, t2 = w.t2, volt = w.volt,
                  vfr24 = w.vfr24, vfr9 = w.vfr9, rssi24 = w.rssi24, rssi9 = w.rssi9, thr = w.thr,
                  tel = usable and 1 or 0, eng = S.engine and 1 or 0 }
    -- The in-memory timeline stays under traceKeep rows: past that it keeps every
    -- second row and samples half as often, so a long session costs no more memory.
    -- The file gets every row (the host caps that separately).
    fl.traceN = (fl.traceN or 0) + 1
    if fl.traceN % (fl.traceEvery or 1) == 0 then
      if fl.thin then thinStep(fl, #F.TRACE_COLS) end   -- never append into a half-thinned timeline
      local tr = fl.trace
      local n = tr.n + 1
      tr.n = n
      for _, c in ipairs(F.TRACE_COLS) do
        local v = row[c]
        if v == nil then v = false end
        tr[c][n] = v
      end
      if n >= F.CFG.traceKeep then
        -- 4.0: thinned a few columns per wakeup (all 12 at once was a ~10k tick, 4f)
        fl.thin = { ci = 1, m = math.floor((n + 1) / 2), n = n }
        fl.traceEvery = (fl.traceEvery or 1) * 2
      end
    end
    local ok, e = pcall(F.env.appendTrace, row)
    if not ok then pcall(F.env.log, "appendTrace: " .. tostring(e)) end
    do
      if w.volt then
        -- bounded like the timeline: past voltKeep windows keep every second one and
        -- record every other window (a bench run with the trigger on must not grow this)
        fl.voltN = (fl.voltN or 0) + 1
        if fl.voltN % (fl.voltEvery or 1) == 0 then
          fl.volts[#fl.volts + 1] = { lo = w.volt, mean = w.vSum / w.vN }
          if #fl.volts >= F.CFG.voltKeep then
            local m = math.floor((#fl.volts + 1) / 2)
            for i = 1, m do fl.volts[i] = fl.volts[2 * i - 1] end
            for i = #fl.volts, m + 1, -1 do fl.volts[i] = nil end
            fl.voltEvery = (fl.voltEvery or 1) * 2
          end
        end
      end
      if w.vfr24 then fl.vfr24 = minOf(fl.vfr24, w.vfr24) end
      if w.vfr9 then fl.vfr9 = minOf(fl.vfr9, w.vfr9) end
      if w.rssi24 then fl.rssi24 = minOf(fl.rssi24, w.rssi24) end
      if w.rssi9 then fl.rssi9 = minOf(fl.rssi9, w.rssi9) end
    end
    S.win, S.winAt = {}, inp.now
  end
end

local function fullThrottle(inp, usable)
  local fl = S.flight
  if not fl then return end
  local thr = num(inp.thr)
  local full = thr ~= nil and thr >= F.CFG.thrFull
  local dt = S.lastWakeAt and (inp.now - S.lastWakeAt) or 0
  if dt > 1 then dt = 1 end
  if S.state ~= "flight" or not full then S.ftRunSince = nil end
  if S.state == "flight" then
    if full then
      -- only the part of the run after its first ftSettle seconds counts
      S.ftRunSince = S.ftRunSince or inp.now
      local settledFor = inp.now - S.ftRunSince - F.CFG.ftSettle
      if settledFor < dt then dt = settledFor end
    end
    if full and dt > 0 then
      fl.ftSec = fl.ftSec + dt
      if usable and S.engine and (inp.has or {}).rpm then
        -- every wakeup counts, so the median is weighted by time at full throttle;
        -- the histogram keeps memory flat however long the flight
        local rpm = num(inp.rpm)
        if rpm and rpm > 0 then
          local k = math.floor(rpm / F.CFG.rpmBucket + 0.5)
          fl.ftHist[k] = (fl.ftHist[k] or 0) + 1
          fl.ftN = fl.ftN + 1
        end
      end
    end
  elseif S.state == "ground" then
    -- Run-up: full throttle held runupHold or more on the ground. The value is the
    -- median of the hold's last 2 s, engine spooled. Holds are remembered; at the
    -- takeoff (the trigger) the one still running or ended less than
    -- runupBeforeTakeoff earlier is the takeoff roll and is dropped, and the last
    -- remaining hold wins (engine warm). Changed 2026-11-20 after the radio traces.
    if full and S.engine then
      S.thrFullSince = S.thrFullSince or inp.now
      S.runupReadings = S.runupReadings or {}
      if usable then
        local rpm = num(inp.rpm)
        if rpm and rpm > 0 and (not S.runupLastAt or inp.now - S.runupLastAt >= F.CFG.rpmEvery) then
          S.runupReadings[#S.runupReadings + 1] = { t = inp.now, v = rpm }
          S.runupLastAt = inp.now
          -- only the last runupTail seconds are ever used: a stick left at full all
          -- day must not grow this list
          while #S.runupReadings > 1 and inp.now - S.runupReadings[1].t > F.CFG.runupTail + 1 do
            table.remove(S.runupReadings, 1)
          end
        end
      end
    elseif S.thrFullSince then
      local held = inp.now - S.thrFullSince
      if held >= F.CFG.runupTry and held < F.CFG.runupHold then
        -- too short to give a value, but the report says "Short run-up" rather than "No run-up"
        fl.shortHolds = fl.shortHolds or {}
        fl.shortHolds[#fl.shortHolds + 1] = { endAt = inp.now, held = held }
        if #fl.shortHolds > 8 then table.remove(fl.shortHolds, 1) end
      end
      if held >= F.CFG.runupHold then
        local last = {}
        for _, r in ipairs(S.runupReadings) do
          if inp.now - r.t <= F.CFG.runupTail then last[#last + 1] = r.v end
        end
        if #last > 0 then
          fl.runupHolds = fl.runupHolds or {}
          fl.runupHolds[#fl.runupHolds + 1] = { value = median(last), endAt = inp.now, held = held }
          if #fl.runupHolds > 8 then table.remove(fl.runupHolds, 1) end
        end
      end
      S.thrFullSince, S.runupReadings, S.runupLastAt = nil, nil, nil
    end
  end
end

-- At the takeoff: pick the run-up from the holds seen on the ground.
-- With no run-up, runupShort is the longest hold that was too short (seconds), so the
-- report can say "Short run-up" instead of "No run-up" (Gihad, 2026-12-14). Any hold
-- that ended closer to the takeoff than runupBeforeTakeoff counts as the takeoff roll;
-- runupRoll keeps how many seconds before takeoff the last such hold ended, so the
-- detail page can say why a real run-up was not used.
local function settleRunup(fl, now)
  fl.runup, fl.runupSec, fl.runupShort, fl.runupRoll = nil, 0, nil, nil
  local function roll(h)
    local gap = now - h.endAt
    if gap < F.CFG.runupBeforeTakeoff and (fl.runupRoll == nil or gap < fl.runupRoll) then fl.runupRoll = gap end
  end
  for i = #(fl.runupHolds or {}), 1, -1 do
    local h = fl.runupHolds[i]
    if now - h.endAt >= F.CFG.runupBeforeTakeoff then
      fl.runup, fl.runupSec, fl.runupRoll = h.value, h.held, nil
      return
    end
    roll(h)
  end
  for _, h in ipairs(fl.shortHolds or {}) do
    if now - h.endAt >= F.CFG.runupBeforeTakeoff then
      if h.held > (fl.runupShort or 0) then fl.runupShort = h.held end
    else
      roll(h)
    end
  end
  if fl.runupShort then fl.runupRoll = nil end   -- the short hold is the story
end

-- ---------------------------------------------------------------- the state machine

function F.wakeup(inp)
  if not S then F.reset() end
  if inp.cylinders then S.cylinders = inp.cylinders end   -- follows the settings, never frozen at reset
  local now = inp.now
  if not inp.on then
    if S.flight then
      S.flight.endedAt = now
      closeFlight(now, "off", false)
    end
    if S.state ~= "idle" then S.state = "closed" end
    S.lastWakeAt = now
    return
  end
  local usable = updateTelemetry(inp)
  updateEngine(inp, usable)
  updateSticks(inp)
  updateLimits(inp, usable)

  local killEdge = (inp.kill == true and S.killPrev == false)
  S.killPrev = inp.kill
  local airborne = inp.airborne
  if airborne == nil then airborne = inp.counted end
  airborne = airborne and true or false
  if inp.counted then S.flightCounted = true end

  local st = S.state
  if st == "idle" then
    if S.engine then
      S.flight = S.flight or newFlight(now)   -- a buffer from an earlier ground run is kept
      S.state = "ground"
    elseif airborne and not S.airPrev then
      -- takeoff signal without an engine signal (no RPM sensor, or an electric test): start anyway
      S.flight = S.flight or newFlight(now)
      takeoff(S.flight, now)
      S.state = "flight"
    end
  elseif st == "ground" then
    if airborne and not S.airPrev then
      takeoff(S.flight, now)              -- the counter's trigger went on
      S.thrFullSince, S.runupReadings, S.runupLastAt = nil, nil, nil   -- a hold still running is the takeoff roll
      settleRunup(S.flight, now)
      S.state = "flight"
    elseif not S.engine and not S.rpmHighSince then
      S.state = "idle"     -- buffer kept in S.flight
    end
  elseif st == "flight" then
    local fl = S.flight
    local confirmed = S.flightCounted or inp.counted
    if not airborne and not confirmed then
      -- the trigger went off before the delay ran out: an aborted takeoff, back to the ground
      fl.countedAt = nil
      fl.runup, fl.runupSec, fl.runupShort, fl.runupRoll = nil, 0, nil, nil
      S.state = S.engine and "ground" or "idle"
    elseif killEdge or (S.telLostAt and not inp.tel and now - S.telLostAt >= F.CFG.telLost) then
      local reason = killEdge and "kill" or "telemetry"
      if reason == "telemetry" and fl.dropouts > 0 then fl.dropouts = fl.dropouts - 1 end
      if confirmed then
        S.state = "ended"
        fl.endedAt = now
        closeFlight(now, reason, true)
      else
        -- never counted: by the counter's rule this was not a flight, nothing is written
        S.flight = nil
        S.state = "idle"
      end
    end
  elseif st == "ended" then
    local sum = S.closedSummary
    if sum and sum.needsPopup == nil then
      -- the host decides whether there is anything to show (history evaluation)
      sum.needsPopup = false
    end
    if not sum or not sum.needsPopup then
      S.state = "closed"
    elseif sticksStill(now) then
      local ok, e = pcall(F.env.popup, sum)
      if not ok then pcall(F.env.log, "popup: " .. tostring(e)) end
      sum.needsPopup = false
      S.state = "closed"
    end
  elseif st == "closed" then
    -- nothing more this power cycle; limits keep working above
  end
  S.countedPrev = inp.counted and true or false
  S.airPrev = airborne

  if S.state == "ground" or S.state == "flight" then
    sampleWindow(inp, usable)
    fullThrottle(inp, usable)
  end

  local lv = S.live or {}          -- one table, refilled: no garbage per tick
  lv.rpm, lv.t1, lv.t2 = num(inp.rpm), plausibleTemp(inp.t1, inp.tempC), plausibleTemp(inp.t2, inp.tempC)
  lv.volt, lv.vfr24, lv.vfr9 = plausibleVolt(inp.volt), num(inp.vfr24), num(inp.vfr9)
  lv.rssi24, lv.rssi9, lv.tel = num(inp.rssi24), num(inp.rssi9), inp.tel and true or false
  lv.engine, lv.state = S.engine, S.state
  S.live = lv
  S.lastWakeAt = now
end

-- The host calls this from onFlightClosed after evaluating the summary against
-- history, so the Ended state knows whether to wait for still sticks and pop up.
function F.setNeedsPopup(summary, needs)
  summary.needsPopup = needs and true or false
end

-- Called at power-up when the boot check finds an unfinished trace.

M.wmf = F
end
