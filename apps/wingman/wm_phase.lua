-- wm_phase.lua: the flight screen by phase (Wingman 4.1.0, W-25 to W-30; Gihad 2026-12-23).
--
-- At full-page sizes the widget follows the flight through four phases, each its own
-- screen under a strip that names all four: Start (right plane, switches, batteries),
-- Warm-up (RPM and cylinder temps), Flight (time or fuel left in green, yellow, red) and
-- Report (the 4.0 report, unchanged, under the strip). The phases replace the 4.0 live
-- screen and its switch (W-03, W-23). Mockups: team/design/wingman-flight-screen/
-- (flight.js is the reference for every shape).
--
-- What moves a phase on (W-25.2 to .5):
--   Start -> Warm-up    the engine runs (the tracker's rule: RPM over 1,000 for 2 s), with
--                       the ignition live when an ignition switch is set
--   Warm-up -> Flight   the counter's trigger turns on (the tracker's takeoff)
--   Flight -> Report    the flight report is written (ignition kill, or telemetry lost)
--   Report -> Start     the ignition goes live again; with no ignition switch, the next
--                       engine start goes straight to Warm-up
-- plus the ways back that the scope leaves open: an aborted takeoff (the trigger off
-- before the counter's delay) goes back to Warm-up or Start, and an engine stopped on the
-- ground in Warm-up goes back to Start. A model switch starts at Start.
--
-- Rule 4e/4f: everything is read and laid out in wakeup (tick); paint only draws. The big
-- digits are capsule segments (a rectangle and two filled circles each, design's Rounded
-- style) worked out in wakeup when the text changes; paint loops over the prepared
-- rectangles and circles. Every reading that may be missing on a radio (the model picture,
-- the radio battery, a timer, a fuel sensor) is read under pcall and falls back to dashes,
-- "Not set" or the name alone; a missing one never stops the rest of the screen.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core, draw, wm, F = M.core, M.draw, M.wm, M.wmf
local ph = {}

local PHASES = { "start", "warm", "flight", "report" }
local NAMES = { start = "Start", warm = "Warm-up", flight = "Flight", report = "Report" }   -- copy, phase strip
local INDEX = { start = 1, warm = 2, flight = 3, report = 4 }
local PEEK_SEC = 10            -- a tap on the strip shows that phase this long (W-25.6)
local PREP_SEC = 0.2           -- the readings behind the phase screens, five times a second
local MODE_MAX = 12            -- tuning-mode text, characters (copy)

local P = { phase = "start", key = nil }
ph.P = P

local function safe(fn, ...)
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end

local function switchOn(src)
  src = wm.asSrc(src)
  if not src then return nil end
  local ok, st = pcall(src.state, src)
  return ok and st == true
end

-- true live, false off, nil not set. The ignition switch is the kill switch: ON kills.
local function ignition()
  local c = wm.cfg()
  local k = switchOn(c.kill)
  if k == nil then return nil end
  return not k
end

local function power()
  return switchOn(wm.cfg().power)
end

-- 4.1.1 (W-25, Gihad 2026-12-23): the low idle switch (true on, false off, nil not set)
local function lowIdle()
  return switchOn(wm.cfg().lowIdle)
end

-- The picked Ethos timer: running (true/false) and reset (stopped at its start), or nil
-- with no timer picked. running() where the radio has it (probe P7, 26.2.1); otherwise the
-- value moving between reads at least a second apart (1.6.6 not probed yet).
local function timerState()
  local idx = tonumber(wm.cfg().timer) or 0
  if idx < 1 or not model.getTimer then P.tmV, P.tmAt = nil, nil return nil end
  local okT, t = pcall(model.getTimer, idx - 1)
  if not okT or not t then return nil end
  local okV, v = pcall(function() return t:value() end)
  if not okV or type(v) ~= "number" then return nil end
  local okR, run = pcall(function() return t:running() end)
  if not okR or type(run) ~= "boolean" then
    local at = os.clock()
    if P.tmAt == nil or at < P.tmAt then P.tmV, P.tmAt, P.tmRun = v, at, nil
    elseif at - P.tmAt >= 1 then P.tmRun, P.tmV, P.tmAt = (v ~= P.tmV), v, at end
    if P.tmRun == nil then return nil end         -- not known before a full second (build)
    run = P.tmRun
  end
  local okD, dir = pcall(function() return t:direction() end)
  local okS, st = pcall(function() return t:start() end)
  local zero = (okD and dir == -1 and okS and type(st) == "number" and st > 0) and st or 0
  return run, (not run and math.abs(v - zero) < 1)
end

-- A flow sensor (ml/min) is added up here, on every tick and in every phase, from the
-- real time since the last reading, while the engine runs (build review: Warm-up burns
-- fuel too, and a screen not shown must not pause the sum). It starts again at zero when
-- the engine starts from Start, and on a model change.
local function fuelTick(now)
  local c = wm.cfg()
  local src = c.show == 2 and wm.asSrc(c.fuel) or nil
  if not src then P.fuelIsFlow, P.fuelAt = nil, nil return end
  local okU, u = pcall(src.unit, src)
  local flowUnit = rawget(_G, "UNIT_MILLILITER_PER_MINUTE")
  P.fuelIsFlow = flowUnit ~= nil and okU and u == flowUnit
  if not P.fuelIsFlow then P.fuelAt = nil return end
  local last = P.fuelAt
  P.fuelAt = now
  if not last or now <= last or not F.engineRunning() then return end
  local ok, v = pcall(src.value, src)
  if ok and type(v) == "number" and v > 0 then
    P.fuelUsed = (P.fuelUsed or 0) + v * math.min(now - last, 60) / 60
  end
end

-- ---------------------------------------------------------------- the phase machine

local function setPhase(to, why)
  if P.phase == to then return end
  pcall(core.diag, "phase", P.phase .. ">" .. to .. " " .. (why or ""))   -- QA reads these (field-test log)
  -- a new run (from the ground into Warm-up or straight into Flight): the fuel used starts
  -- at zero (build: with low idle set and never flipped, Start goes straight to Flight)
  -- From the Report only once the engine was seen stopped in it (build: a Report after a
  -- telemetry loss in the air, the engine still running, is the same tank)
  if (P.phase == "start" or (P.phase == "report" and P.engOffInReport)) and (to == "warm" or to == "flight") then
    P.fuelUsed, P.fuelHist = 0, nil
  end
  P.engOffInReport = nil
  P.phase, P.since, P.lastWhy = to, os.time(), why
  P.ver = (P.ver or 0) + 1
end

function ph.phase() return P.phase end

-- Once per wakeup (any widget): moves the phase on.
function ph.tick(now)
  if not P.strips then
    -- the strip's text positions for Ethos's two full-page sizes, measured once here so
    -- no paint measures them (the Report's first paint is the tightest frame, 4f)
    P.strips = true
    ph.stripLayout(800, true)
    ph.stripLayout(784, false)
    return
  end
  local k = core.S.key
  if k ~= P.key then
    if P.key ~= nil then setPhase("start", "model") end
    P.key, P.pic, P.picTried, P.name = k, nil, nil, nil
    P.fuelUsed, P.fuelAt, P.fuelHist = nil, nil, nil
  end
  local tnow = os.clock()
  if not P.fuelTickAt or tnow < P.fuelTickAt or tnow - P.fuelTickAt >= 0.2 then
    P.fuelTickAt = tnow
    fuelTick(tnow)
  end
  local fst = wm.state()
  local eng = F.engineRunning() and true or false
  local ign = ignition()
  local ignEdge = ign == true and P.ignPrev == false
  local engEdge = eng and P.engPrev == false
  P.ignPrev, P.engPrev = ign, eng
  if eng and (not P.engSince or engEdge) then P.engSince = now end
  if not eng then P.engSince = nil end
  -- 4.1.1 (W-25): the low idle switch turning on, and the picked timer starting. Only an
  -- edge counts: a switch already on or a timer already running at power-up (the first
  -- read) does nothing.
  local li = lowIdle()
  local liEdge = li == true and P.liPrev == false
  P.liPrev = li
  local trun, treset = timerState()
  local tEdge = trun == true and P.tmPrev == false
  P.tmPrev = trun
  local useLi = li ~= nil
  local useTimer = trun ~= nil
  -- telemetry that was present and is gone 10 s (ends a Flight no flight was counted in)
  local tel, telLostAt = F.telemetry()
  if tel == true then P.telSeen = true end
  local telGone = P.telSeen and tel == false and telLostAt and os.clock() - telLostAt >= 10
  local function toWarm(why) setPhase("warm", why) end   -- setPhase starts the fuel at zero
  local p = P.phase
  if p == "report" and not eng then P.engOffInReport = true end
  if p == "start" then
    if useTimer and tEdge then setPhase("flight", "timer")      -- first: the timer owns this Flight
    elseif fst == "flight" then setPhase("flight", "takeoff")
    elseif useLi then
      if liEdge and ign ~= false then toWarm("low idle") end
    elseif eng and ign ~= false then toWarm("engine") end
  elseif p == "warm" then
    if useTimer and tEdge then setPhase("flight", "timer")
    elseif fst == "flight" then setPhase("flight", "takeoff")
    elseif useLi then
      if ign == false then setPhase("start", "ignition off") end
    elseif ign == false and fst ~= "flight" then setPhase("start", "ignition off")
    elseif not eng and fst ~= "flight" then setPhase("start", "engine stopped") end
  elseif p == "flight" then
    if P.byTimer then
      -- entered by the timer and no flight counted yet (a bench run, PM W-25): no report;
      -- Flight holds through a pause and ends on the ignition off, a reset timer or
      -- telemetry (that was there) lost 10 s. A counted flight takes over the usual rules.
      -- Only a flight the counter has logged takes over (radio, 2026-12-24: the count trigger
      -- came on with the timer and went off within a second, an aborted takeoff to the
      -- tracker, which sent this Flight back to Start)
      if fst == "flight" and wm.flightCounted() then P.byTimer = false
      elseif ign == false then setPhase("start", "ignition off")
      elseif treset then setPhase("start", "timer reset")
      elseif telGone then setPhase("start", "telemetry lost") end
    elseif fst == "ended" or fst == "closed" then setPhase("report", "report")
    elseif fst ~= "flight" then
      -- the trigger went off before the counter's delay ran out (an aborted takeoff),
      -- or the flight was never counted: no report, back to the ground
      if wm.afterFlight() then setPhase("report", "report")
      elseif trun then P.byTimer = true            -- the timer still runs: Flight stays, as a bench run
      elseif eng then setPhase("warm", "aborted")
      else setPhase("start", "aborted") end
    end
  elseif p == "report" then
    if useTimer and tEdge then setPhase("flight", "timer")
    elseif fst == "flight" then setPhase("flight", "takeoff")
    elseif ignEdge then setPhase("start", "ignition")
    elseif useLi then
      if liEdge and ign ~= false then toWarm("low idle") end
    elseif engEdge and ign ~= false then toWarm("engine") end
  end
  if P.phase ~= "flight" then P.byTimer = nil
  elseif P.phase ~= p and P.byTimer == nil then P.byTimer = (P.lastWhy == "timer") end
end

-- The phase a widget shows: the live one, or the one tapped on the strip for 10 s.
function ph.shown(widget)
  local pk = widget.peek
  if pk then
    local t = os.clock()
    if t >= pk.at and t - pk.at < PEEK_SEC and pk.phase ~= P.phase then return pk.phase end
    widget.peek = nil
  end
  return P.phase
end

-- ---------------------------------------------------------------- palette (Flat, day redone)

local PAL = {}
local function palette()
  local base = draw.palette()
  local c = PAL[base]
  if c then return c end
  c = {}
  for k, v in pairs(base) do c[k] = v end
  local dark = true
  if lcd.darkMode then local ok, d = pcall(lcd.darkMode) if ok then dark = d and true or false end end
  if not dark then
    -- design (Gihad 2026-12-23: flat "bad in day mode"): grey page, white tiles with a
    -- 1 px edge, a deeper green with white words
    local C = lcd.RGB
    c.bg, c.tile, c.edge, c.bar = C(228, 231, 235), C(255, 255, 255), C(191, 198, 207), C(211, 216, 223)
    c.text, c.sub, c.dim = C(15, 23, 32), C(74, 83, 97), C(154, 163, 173)
    c.acc, c.accInk, c.warn, c.bad = C(21, 128, 61), C(255, 255, 255), C(242, 162, 12), C(198, 40, 40)
    c.info, c.infoInk = C(31, 79, 138), C(255, 255, 255)
  end
  c.warnInk = lcd.RGB(27, 31, 38)
  c.badInk = lcd.RGB(255, 255, 255)
  c.badBlock = lcd.RGB(198, 40, 40)   -- the big red block in both themes (design: white on it reads at night)
  PAL[base] = c
  return c
end
ph.palette = palette

-- A tile: with an edge in day mode (a 1 px darker round under it), plain at night.
local function box(x, y, w, h, r, p, fill)
  if p.edge and (fill == nil or fill == p.tile) then
    draw.round(x, y, w, h, r, p.edge)
    draw.round(x + 1, y + 1, w - 2, h - 2, math.max(0, r - 1), p.tile)
    return
  end
  draw.round(x, y, w, h, r, fill or p.tile)
end

-- ---------------------------------------------------------------- big digits (prepared in wakeup)

local SG = { ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc", ["5"] = "afgcd",
             ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg", ["-"] = "g" }

-- Width of a digit string at height h (as digits() advances).
local function digitsWidth(h, str)
  local w, gap = math.floor(h * 0.5), math.floor(h * 0.16)
  local r = math.max(3, math.floor(h * 0.06))
  local x = 0
  for i = 1, #str do
    local ch = string.sub(str, i, i)
    if ch == ":" or ch == "," then x = x + 2 * r + gap else x = x + w + gap end
  end
  return x - gap
end

-- Rectangles {x, y, w, h ...} and circles {x, y, r ...} for str at (x, y), height h.
-- A circle shared by two segments is drawn once.
local function digits(x, y, h, str)
  local rects, circs = {}, {}
  local w, gap, half = math.floor(h * 0.5), math.floor(h * 0.16), math.floor(h / 2)
  local t2 = math.max(4, math.floor(h * 0.12))
  local r2 = math.floor((t2 - 1) / 2)     -- a filled circle is 2r+1 wide: never wider than the bar
  local seen = {}
  local function circ(cx, cy, r)
    local k = cx * 4096 + cy
    if seen[k] then return end
    seen[k] = true
    local n = #circs
    circs[n + 1], circs[n + 2], circs[n + 3] = cx, cy, r
  end
  local function rect(rx, ry, rw, rh)
    local n = #rects
    rects[n + 1], rects[n + 2], rects[n + 3], rects[n + 4] = rx, ry, rw, rh
  end
  local function cap(x1, y1, x2, y2)
    circ(x1, y1, r2) circ(x2, y2, r2)
    if y1 == y2 then rect(x1, y1 - r2, x2 - x1, t2) else rect(x1 - r2, y1, t2, y2 - y1) end
  end
  for i = 1, #str do
    local ch = string.sub(str, i, i)
    if ch == ":" or ch == "," then
      local r = math.max(3, math.floor(h * 0.06))
      if ch == "," then
        -- a thousands comma, not a decimal point (design): a round dot sitting below the
        -- digits' baseline
        circ(x + r, y + h + math.floor(r / 2), r)
      else circ(x + r, y + math.floor(h * 0.3), r) circ(x + r, y + math.floor(h * 0.7), r) end
      x = x + 2 * r + gap
    else
      local on = SG[ch] or ""
      if ch == "1" then
        cap(x + math.floor(w / 2), y + r2, x + math.floor(w / 2), y + h - r2)   -- centred 1 (design)
      else
        local L, R, T, Mi, B = x + r2, x + w - r2, y + r2, y + half, y + h - r2
        local function has(s) return string.find(on, s, 1, true) ~= nil end
        if has("a") then cap(L, T, R, T) end
        if has("g") then cap(L, Mi, R, Mi) end
        if has("d") then cap(L, B, R, B) end
        if has("f") then cap(L, T, L, Mi) end
        if has("b") then cap(R, T, R, Mi) end
        if has("e") then cap(L, Mi, L, B) end
        if has("c") then cap(R, Mi, R, B) end
      end
      x = x + w + gap
    end
  end
  return { rects = rects, circs = circs, right = x - gap }
end

-- A number that keeps its size while its text stays: rebuilt only when it changes.
local function bigNumber(slot, x, y, h, maxW, str)
  local g = P[slot]
  if g and g.str == str and g.x == x and g.y == y and g.h0 == h and g.maxW == maxW then return g end
  local hh = h
  local dw = digitsWidth(h, str)
  if dw > maxW and dw > 0 then hh = math.floor(h * maxW / dw) end
  local d = digits(x, y + (h - hh), hh, str)
  d.str, d.x, d.y, d.h0, d.maxW, d.hh = str, x, y, h, maxW, hh
  P[slot] = d
  return d
end

local function paintDigits(d, col)
  if not d then return end
  lcd.color(col)
  local r, c = d.rects, d.circs
  local fr, fc = lcd.drawFilledRectangle, lcd.drawFilledCircle
  for i = 1, #r, 4 do fr(r[i], r[i + 1], r[i + 2], r[i + 3]) end
  if fc then for i = 1, #c, 3 do fc(c[i], c[i + 1], c[i + 2]) end end
end

-- ---------------------------------------------------------------- readings (wakeup)

local function radioSource()
  if P.txSrc == nil then
    P.txSrc = false
    local cat, mem = rawget(_G, "CATEGORY_SYSTEM"), rawget(_G, "MAIN_VOLTAGE")
    if cat and mem then P.txSrc = safe(system.getSource, { category = cat, member = mem }) or false end
  end
  return P.txSrc or nil
end

local function srcValue(src)
  src = wm.asSrc(src)
  if not src then return nil end
  local ok, v = pcall(src.value, src)
  if ok and type(v) == "number" then return v end
  return nil
end

local function srcUnit(src)
  src = wm.asSrc(src)
  if not src then return nil end
  local ok, u = pcall(src.unit, src)
  return ok and u or nil
end

local function volts(v) return v and string.format("%.1f V", v) or "--" end
local function rpmText(v)
  if not v then return nil end
  return wm.fmtValue("ftRpm", v)
end
local function mmss(sec)
  sec = math.floor(math.abs(sec) + 0.5)
  if sec >= 3600 then return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60) end
  return string.format("%02d:%02d", math.floor(sec / 60), sec % 60)
end

-- The model's name and picture, once per model (W-26.1). The picture is loaded once,
-- never in paint; any failure (no picture, a file gone, no API) leaves the name alone.
local function modelLook()
  if P.name == nil then
    local n = safe(model.name)
    P.name = (type(n) == "string" and n ~= "") and n or ""
  end
  if P.picTried then return end
  P.picTried = true
  local file = safe(model.bitmap)
  if type(file) ~= "string" or file == "" or not lcd.loadBitmap then return end
  -- model.bitmap() gives the file name only; the file is in /bitmaps/models/ (probe P7,
  -- 26.2.1). A wrong path gives an EMPTY bitmap, not nil: only a width over 0 counts.
  local tries = { file }
  if not string.find(file, "/", 1, true) and not string.find(file, ":", 1, true) then
    tries = { "/bitmaps/models/" .. file, "BITMAPS:/models/" .. file, file }
  end
  for _, f in ipairs(tries) do
    local bmp = safe(lcd.loadBitmap, f)
    if bmp then
      local bw = tonumber(safe(function() return bmp:width() end)) or 0
      local bh = tonumber(safe(function() return bmp:height() end)) or 0
      if bw > 0 and bh > 0 then
        P.pic = { bmp = bmp, w = bw, h = bh }
        pcall(core.diag, "phase_pic", f)
        return
      end
    end
  end
  pcall(core.diag, "phase_pic", "none: " .. file)
end

-- Ethos timer (W-28): the picked timer's value in seconds; left (seconds) when it can be
-- known (a countdown, or a count-up with a start value), else nil.
local function timerReading(c)
  local idx = tonumber(c.timer) or 0
  if idx < 1 or not model.getTimer then return nil end
  local t = safe(model.getTimer, idx - 1)
  if not t then return nil end
  local v = safe(function() return t:value() end)
  if type(v) ~= "number" then return nil end
  local dir = safe(function() return t:direction() end)
  local start = safe(function() return t:start() end)
  local left
  if dir == -1 then left = v
  elseif type(start) == "number" and start > 0 then left = start - v end
  return v, left
end

-- Fuel (W-28): millilitres used from a "used" sensor (ml) or added up from a flow
-- sensor (ml/min). The flow shown is the sensor's own (ml/min) or the last minute's use.
local function fuelReading(c, now)
  local src = wm.asSrc(c.fuel)
  if not src then P.fuelUsed, P.fuelFlow = nil, nil return nil end
  local v = srcValue(src)
  if v == nil then return nil end
  if P.fuelIsFlow then
    -- a flow sensor: the millilitres are added up in ph.tick (every phase, Warm-up included)
    return P.fuelUsed or 0, v
  end
  -- a "used" sensor: the flow over the last minute or so
  local hist = P.fuelHist or {}
  P.fuelHist = hist
  hist[#hist + 1] = { now, v }
  while #hist > 2 and now - hist[1][1] > 60 do table.remove(hist, 1) end
  local flow = nil
  if #hist >= 2 and now - hist[1][1] >= 10 then
    flow = (v - hist[1][2]) * 60 / (now - hist[1][1])
    if flow < 0 then flow = 0 end
  end
  return v, flow
end

local function flowLine(flow, left)
  if not flow then return nil end
  local f = math.floor(flow + 0.5)
  if f <= 0 then return string.format("Flow %d ml/min", 0) end   -- copy: no "about" at zero
  local mins = left and left / flow
  if not mins or mins < 0 then return string.format("Flow %d ml/min", f) end
  if mins < 1 then return string.format("Flow %d ml/min, under 1 min", f) end
  return string.format("Flow %d ml/min, about %d min", f, math.floor(mins))
end

-- The first tuning mode whose switch is on, then "+1" when several are (W-29).
local function modeText(c)
  local first, n = nil, 0
  for i = 1, 3 do
    local m = c.modes and c.modes[i]
    if m and m.sw and switchOn(m.sw) and m.text and m.text ~= "" then
      n = n + 1
      if not first then first = string.sub(m.text, 1, MODE_MAX) end
    end
  end
  if not first then return nil end
  if n > 1 then return first .. " +1" end
  return first
end

local function tempColour(v, lim, celsius, p)
  if not v then return p.sub end
  if v > lim then return p.bad end
  if v < (celsius and 66 or 150) then return p.sub end   -- cold: grey under 150°F (W-27)
  return p.text
end

-- Everything the phase screens show, read five times a second while one is shown.
function ph.prepare(widget, now)
  local shown = ph.shown(widget)
  if shown == "report" then return end
  local t = os.clock()
  if P.prepAt and t >= P.prepAt and t - P.prepAt < PREP_SEC and P.prepPhase == shown and P.prepW == widget.winW then return end
  P.prepAt, P.prepPhase, P.prepW = t, shown, widget.winW
  local c = wm.cfg()
  local lv = wm.live() or {}
  local has = wm.has()
  local d = P.d or {}
  P.d = d
  d.pw, d.ig = power(), ignition()
  d.rxv = has.volt and lv.volt or nil
  d.txv = srcValue(radioSource())
  d.rpm = has.rpm and lv.rpm or nil
  d.t1, d.t2 = has.t1 and lv.t1 or nil, has.t2 and lv.t2 or nil
  d.cyl = wm.cylinders()
  d.celsius = wm.tempIsCelsius()
  d.lim = wm.tempLimit()
  d.rxLow = d.rxv ~= nil and d.rxv < 7.6        -- the live screen's first warning band (W-26)
  local w, h = widget.winW or 800, widget.winH or 480
  local tall = h >= 400
  ph.stripLayout(w, tall)
  local top = (tall and 34 or 26) + (tall and 10 or 8)
  if shown == "start" then
    modelLook()
  elseif shown == "warm" then
    local x, cw = 12, math.floor((w - 24 - 12) * 0.55)
    local dh = tall and 140 or 84
    local str = d.rpm and rpmText(d.rpm) or "--"
    bigNumber("warmDigits", x + 18, top + (tall and 46 or 30), dh, cw - 36, str)
    local run = P.engSince and math.max(0, math.floor(now - P.engSince)) or 0
    d.foot = string.format("Running %d min %d s, plane %s", math.floor(run / 60), run % 60, volts(d.rxv))
  elseif shown == "flight" then
    local fl = F.current()
    local big, unit, label, state, sub, subGrey = nil, nil, nil, "none", nil, false
    if c.show == 2 then                                 -- fuel
      local tank = tonumber(c.tank) or 0
      local used, flow = fuelReading(c, now)
      label = "Fuel left"
      if used == nil or tank <= 0 then
        big, unit, sub, subGrey = "---", nil, "No fuel data", true
      else
        local left = math.max(0, tank - used)
        local yAt = (tonumber(c.fuelY) or 0) > 0 and c.fuelY or math.floor(tank * 0.30 + 0.5)
        local rAt = (tonumber(c.fuelR) or 0) > 0 and c.fuelR or math.floor(tank * 0.15 + 0.5)
        big, unit = tostring(math.floor(left + 0.5)), "ml"
        if left <= rAt then state, label = "red", "Fuel low: land"
        elseif left <= yAt then state, label = "yellow", "Fuel low"
        else state = "green" end
        sub = flowLine(flow, left)
      end
    else                                                -- timer (or nothing chosen)
      local v, left = timerReading(c)
      if v == nil then
        local since = fl and fl.countedAt
        big, label = mmss(since and math.max(0, now - since) or 0), "Flight time"   -- nothing chosen (W-28.6)
      elseif left == nil then
        big, label = mmss(v), "Flight time"
      else
        local yAt, rAt = (tonumber(c.timY) or 1) * 60, (tonumber(c.timR) or 0) * 60
        big = mmss(left)
        if left <= rAt then state, label = "red", "Over time"
        elseif left <= yAt then state, label = "yellow", "Land soon"
        else state, label = "green", "Time left" end
      end
    end
    d.big, d.unit, d.label, d.state, d.sub, d.subGrey = big, unit, label, state, sub, subGrey
    d.mode = modeText(c)
    local mw = tall and w - 24 or math.floor((w - 24) * 0.66)
    local dh = tall and 190 or 150
    local unitW = unit and draw.measure(tall and "xl" or "l", unit) + 8 or 0
    bigNumber("flightDigits", 30, top + (tall and 52 or 40), dh, mw - 36 - unitW, big)
  end
  d.phase = shown
  -- a repaint only when something shown changed (wm_widget's invalidate rule)
  local sig = P.sig or {}
  P.sig = sig
  local changed = false
  local function same(i, v) if sig[i] ~= v then sig[i] = v changed = true end end
  same(1, shown) same(2, d.pw) same(3, d.ig) same(4, d.rxv and math.floor(d.rxv * 10 + 0.5))
  same(5, d.txv and math.floor(d.txv * 10 + 0.5)) same(6, d.rpm and math.floor(d.rpm / 100))
  same(7, d.t1 and math.floor(d.t1 + 0.5)) same(8, d.t2 and math.floor(d.t2 + 0.5)) same(9, d.big)
  same(10, d.label) same(11, d.sub) same(12, d.mode) same(13, d.foot) same(14, P.pic ~= nil) same(15, P.name)
  same(16, widget.winW) same(17, d.state)
  if changed then P.dver = (P.dver or 0) + 1 end
end

-- Changes that need a repaint (wm_widget's invalidate rule): the phase, and the shown
-- readings while a phase screen is up.
function ph.version() return (P.ver or 0) * 100000 + (P.dver or 0) end

-- ---------------------------------------------------------------- paint

-- The strip's layout (text positions measured once per size, in wakeup or on the first
-- paint at a new size; the Report's first paint is the tightest frame, 4f).
local STRIPS = {}
local function stripLayout(w, tall)
  local k = w * 2 + (tall and 1 or 0)
  local L = STRIPS[k]
  if L then return L end
  local h = tall and 34 or 26
  local f = tall and "s" or "xs"
  local x, cw = 10, math.floor((w - 20) / 4)
  local th = tall and 18 or 15
  L = { h = h, f = f, x = x, cw = cw, ty = 6 + math.floor((h - 4 - th) / 2), bx = {}, tx = {} }
  for i = 1, 4 do
    local bx = x + (i - 1) * cw + 2
    L.bx[i] = bx
    L.tx[i] = math.floor(x + (i - 1) * cw + cw / 2 - draw.measure(f, NAMES[PHASES[i]]) / 2)
  end
  STRIPS[k] = L
  return L
end
ph.stripLayout = stripLayout

local function strip(widget, w, tall, p, shown, lite)
  local L = stripLayout(w, tall)
  local cur = INDEX[shown]
  for i = 1, 4 do
    draw.round(L.bx[i], 6, L.cw - 4, L.h - 4, 6, i == cur and p.text or p.tile)
  end
  widget.stripH, widget.stripX, widget.stripW = L.h + 8, L.x, L.cw
  if lite then return L.h + 8 end              -- a slide frame draws shapes only (wm_widget)
  draw.font(L.f)
  for i = 1, 4 do
    draw.text(L.tx[i], L.ty, NAMES[PHASES[i]], i == cur and p.bg or p.sub)
  end
  widget.stripH, widget.stripX, widget.stripW = L.h + 8, L.x, L.cw
  return L.h + 8
end
ph.strip = strip

local function chipW(label) return draw.measure("xs", label) + 30 end
local function chip(x, y, label, on, p)
  local w = chipW(label)
  draw.round(x, y, w, 22, 11, on and p.acc or p.tile)
  draw.text(x + 10, y + 3, label, on and p.accInk or p.sub, "xs")
  return w
end

-- Plane power / Ignition tile (W-26.2): green with ON or LIVE when on, OFF when off,
-- "Not set" when no switch is set.
local function switchTile(x, y, w, h, label, on, onWord, tall, p)
  local live = on == true
  box(x, y, w, h, 10, p, live and p.acc or nil)
  draw.text(x + 18, y + 12, label, live and p.accInk or p.sub, tall and "std" or "s")
  local word = on == nil and "Not set" or (live and onWord or "OFF")
  local f = on == nil and (tall and "l" or "std") or (tall and "xxl" or "l")
  draw.text(x + 18, y + h - (on == nil and (tall and 44 or 32) or (tall and 56 or 40)), word, live and p.accInk or p.sub, f)
end

local function small(x, y, w, h, label, value, col, tall, p, warn)
  if warn then
    draw.round(x, y, w, h, 8, p.warn)
    draw.text(x + 12, y + 8, label .. " low", p.warnInk, "xs")      -- copy: colour never stands alone
    draw.text(x + 12, y + (tall and 28 or 24), value, p.warnInk, tall and "l" or "std")
    return
  end
  box(x, y, w, h, 8, p)
  draw.text(x + 12, y + 8, label, p.sub, "xs")
  draw.text(x + 12, y + (tall and 28 or 24), value, col or p.text, tall and "l" or "std")
end

local function paintStart(widget, w, h, p, top, d)
  local tall = h >= 400
  local gap = 12
  local nameH = tall and 40 or 28
  -- standard size: the batteries go on the name's row (right), so the status line under
  -- the switches has the whole width (QA: "Set switches in widget settings" and the
  -- battery text shared one row and could overlap)
  draw.text(14, top, draw.fit(P.name or "", tall and w - 28 or math.floor(w * 0.5), tall and "l" or "std"), p.text, tall and "l" or "std")
  if not tall then
    local txt = (d.rxLow and "Plane low " or "Plane ") .. volts(d.rxv) .. ", radio " .. volts(d.txv)   -- copy
    draw.textRight(w - 14, top + 4, txt, d.rxLow and p.warn or p.sub, "s")
  end
  top = top + nameH
  local bh = tall and 64 or 0
  local avail = h - top - 8 - (tall and bh + gap or 0)
  local rx = 12
  local pic = P.pic
  if pic then
    local pw = math.floor((w - 24 - gap) * (tall and 0.46 or 0.40))
    -- the picture fills its box keeping its shape, centred
    local bw, bh2 = pw, avail
    if pic.w > 0 and pic.h > 0 then
      local s = math.min(pw / pic.w, avail / pic.h)
      bw, bh2 = math.floor(pic.w * s), math.floor(pic.h * s)
    end
    local ok = pcall(lcd.drawBitmap, 12 + math.floor((pw - bw) / 2), top + math.floor((avail - bh2) / 2), pic.bmp, bw, bh2)
    if not ok then P.pic = nil end
    rx = 12 + pw + gap
  end
  local rw = w - rx - 12
  local msgH = tall and 40 or 26
  local sh = math.floor((avail - msgH - gap) / 2)
  switchTile(rx, top, rw, sh, "Plane power", d.pw, "ON", tall, p)
  switchTile(rx, top + sh + gap, rw, sh, "Ignition", d.ig, "LIVE", tall, p)
  -- a switch not set never blocks "Ready to start" (W-26.5), but with neither set nothing
  -- says the plane is ready (design: unsafe); the line points to the settings instead
  local none = d.pw == nil and d.ig == nil
  local ready = not none and d.pw ~= false and d.ig ~= false
  local msg = none and "Set switches in widget settings" or ready and "Ready to start" or (d.pw == false and "Power off" or "Ignition off")
  draw.text(rx + 4, top + 2 * sh + gap + (tall and 8 or 4), msg, ready and p.acc or p.sub, tall and "l" or "std")
  if tall then
    local by, tw = h - bh - 8, math.floor((w - 24 - gap) / 2)
    small(12, by, tw, bh, "Plane battery", volts(d.rxv), nil, tall, p, d.rxLow)
    small(12 + tw + gap, by, tw, bh, "Radio battery", volts(d.txv), nil, tall, p, false)
  end
end

local function paintWarm(widget, w, h, p, top, d)
  local tall = h >= 400
  local gap, x = 12, 12
  local cw = math.floor((w - 24 - gap) * 0.55)
  local mh = h - top - 8 - (tall and 40 or 30)
  box(x, top, cw, mh, 10, p)
  draw.text(x + 18, top + 10, "Engine RPM", p.sub, tall and "s" or "xs")
  paintDigits(P.warmDigits, d.rpm and p.text or p.sub)
  local rx, rw = x + cw + gap, w - (x + cw + gap) - 12
  local n = d.cyl == 2 and 2 or 1
  local th = n == 2 and math.floor((mh - gap) / 2) or mh
  local deg = d.celsius and "°C" or "°"
  local lo = d.celsius and 38 or 100
  for i = 1, n do
    local v = i == 1 and d.t1 or d.t2
    local y = top + (i - 1) * (th + gap)
    box(rx, y, rw, th, 10, p)
    draw.text(rx + 16, y + 10, n == 1 and "Cylinder" or ("Cylinder " .. i), p.sub, tall and "s" or "xs")
    draw.text(rx + 16, y + (tall and 36 or 24), v and (math.floor(v + 0.5) .. deg) or "--", tempColour(v, d.lim, d.celsius, p), "xxl")
    local bx, bw, bhh = rx + 16, rw - 32, tall and 8 or 6
    local by = y + th - (tall and 22 or 14)
    local frac = v and math.max(0, math.min(1, (v - lo) / math.max(1, d.lim - lo))) or 0
    draw.rect(bx, by, bw, bhh, p.bar)
    if frac > 0 then draw.rect(bx, by, math.floor(bw * frac), bhh, (v and v < (d.celsius and 66 or 150)) and p.sub or p.acc) end
    draw.rect(bx + bw - 2, by - 4, 2, bhh + 8, p.bad)            -- the alarm limit (red tick)
  end
  local ly = h - (tall and 34 or 26)
  local cx = 12
  cx = cx + chip(cx, ly, d.pw == false and "Power off" or "Power on", d.pw == true, p) + 8
  chip(cx, ly, d.ig == false and "Ignition off" or "Ignition live", d.ig == true, p)
  if d.foot then draw.textRight(w - 14, ly + 2, d.foot, p.sub, tall and "s" or "xs") end
end

local function paintFlight(widget, w, h, p, top, d)
  local tall = h >= 400
  local gap = 12
  local st = d.state or "none"
  local fill = st == "red" and p.badBlock or st == "yellow" and p.warn or st == "green" and p.acc or nil
  local ink = st == "red" and p.badInk or st == "yellow" and p.warnInk or st == "green" and p.accInk or p.text
  local mh = h - top - 8 - (tall and 86 + gap or 0)
  local mw = tall and w - 24 or math.floor((w - 24) * 0.66)
  box(12, top, mw, mh, 12, p, fill)
  draw.text(30, top + 12, d.label or "", ink, tall and "std" or "s")
  if d.mode then
    local mf = tall and "b" or "sb"
    local tw, tht = draw.measure(mf, d.mode)
    local bw, bh2 = tw + 28, tht + 10
    local bx = 12 + mw - bw - 14
    draw.round(bx, top + 10, bw, bh2, math.floor(bh2 / 2), p.info)
    draw.text(bx + 14, top + 15, d.mode, p.infoInk, mf)
  end
  local g = P.flightDigits
  paintDigits(g, d.subGrey and p.sub or ink)
  if d.unit and g then
    draw.text(g.right + 8, g.y + g.h0 - (tall and 40 or 30), d.unit, ink, tall and "xl" or "l")
  end
  if d.sub then draw.text(30, top + mh - (tall and 40 or 30), d.sub, d.subGrey and p.sub or ink, tall and "std" or "s") end
  local deg = d.celsius and "°" or "°"
  local function tv(v) return v and (math.floor(v + 0.5) .. deg) or "--" end
  local items = { { "Cyl 1", tv(d.t1), tempColour(d.t1, d.lim, d.celsius, p) } }
  if d.cyl == 2 then items[#items + 1] = { "Cyl 2", tv(d.t2), tempColour(d.t2, d.lim, d.celsius, p) } end
  items[#items + 1] = { "RPM", rpmText(d.rpm) or "--", nil }
  items[#items + 1] = { "Plane", volts(d.rxv), nil, d.rxLow }
  if tall then
    local n = #items
    local ty, tw4 = h - 86 - 8 + 6, math.floor((w - 24 - (n - 1) * 10) / n)
    for i, it in ipairs(items) do small(12 + (i - 1) * (tw4 + 10), ty, tw4, 80, it[1], it[2], it[3], true, p, it[4]) end
  else
    local rx = 12 + mw + gap
    local rw = w - rx - 12
    local n = #items
    local sh = math.floor((mh - (n - 1) * 8) / n)
    for i, it in ipairs(items) do
      local y = top + (i - 1) * (sh + 8)
      box(rx, y, rw, sh, 8, p, it[4] and p.warn or nil)
      local lab = it[4] and "Plane low" or it[1]
      draw.text(rx + 10, y + math.floor((sh - 18) / 2), lab, it[4] and p.warnInk or p.sub, "s")
      draw.textRight(rx + rw - 10, y + math.floor((sh - 25) / 2), it[2], it[4] and p.warnInk or it[3] or p.text, "std")
    end
  end
end

-- Paints a phase screen (Start, Warm-up, Flight). The Report is wm_screens' own,
-- drawn under the strip (ph.paintStrip).
function ph.paint(widget, w, h, shown)
  local p = palette()
  draw.rect(0, 0, w, h, p.bg)
  local tall = h >= 400
  local top = strip(widget, w, tall, p, shown) + (tall and 2 or 0)
  local d = P.d
  if not d or d.phase ~= shown then
    draw.text(14, top + 10, "Loading...", p.sub, "s")
    return
  end
  if shown == "start" then paintStart(widget, w, h, p, top, d)
  elseif shown == "warm" then paintWarm(widget, w, h, p, top, d)
  else paintFlight(widget, w, h, p, top, d) end
end

-- A tap on the strip shows that phase for 10 s (W-25.6). Returns true when used.
function ph.stripTap(widget, x, y)
  local sh, sx, sw = widget.stripH, widget.stripX, widget.stripW
  if not (sh and sx and sw and x and y) or y >= sh then return false end
  local i = math.floor((x - sx) / sw) + 1
  if i < 1 or i > 4 then return true end
  local target = PHASES[i]
  if target == P.phase then widget.peek = nil
  else widget.peek = { phase = target, at = os.clock() } end
  widget.view, widget.sel = "home", 1
  return true
end

ph.MODE_MAX = MODE_MAX
M.wmph = ph
end
