-- wm_phase.lua: the flight screen by phase (Wingman 4.1.0, W-25 to W-30; Gihad 2026-12-23;
-- 4.2.0 "Temps on Start", Gihad 2026-12-24).
--
-- At full-page sizes the widget follows the flight through three phases, each its own
-- screen under a strip that names all three: Start (the plane's picture, the cylinder
-- temps, the power and ignition buttons with the plane voltage and RPM in them), Flight
-- (the time left in green, yellow, red, with the fuel beside it) and Report (the 4.0 report, unchanged, under
-- the strip). The phases replace the 4.0 live screen and its switch (W-03, W-23).
-- Mockups: team/design/wingman-switch-values/ (vals.js start3 is the reference for Start;
-- team/design/wingman-flight-screen/flight.js for Flight).
--
-- 4.2.0: no Warm-up phase. Start shows the temps and the running time, so the engine
-- starting no longer moves the screen; the Low idle setting is gone with it (its stored
-- slot is still read and written in place: storage is positional).
--
-- What moves a phase on:
--   Start -> Flight     the picked timer starts (an edge), or the counter's trigger turns
--                       on (the tracker's takeoff)
--   Flight -> Report    the flight report is written (ignition kill, or telemetry lost)
--   Report -> Start     the ignition goes live again, or (no ignition switch, or it stayed
--                       live) the engine starts again after it was seen stopped
--   Report -> Flight    the timer starts, or a takeoff
-- An aborted takeoff (the trigger off before the counter's delay) goes back to Start. A
-- Flight entered by the timer with no counted flight (a bench run) ends on the ignition
-- off, a reset timer or telemetry lost 10 s. A model switch starts at Start.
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

local PHASES = { "start", "flight", "report" }
local NAMES = { start = "Start", flight = "Flight", report = "Report" }   -- copy, phase strip
local INDEX = { start = 1, flight = 2, report = 3 }
local NPH = #PHASES
local PEEK_SEC = 10            -- a tap on the strip shows that phase this long (W-25.6)
local PREP_SEC = 0.2           -- the readings behind the phase screens, five times a second

local P = { phase = "start", key = nil }
ph.P = P

local function safe(fn, ...)
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end

local switchOn = wm.switchOn         -- wm_host's

-- true live, false off, nil not set. The ignition switch is the kill switch: ON kills.
local function ignition()
  local c = wm.cfg()
  local k = switchOn(c.kill)
  if k == nil then return nil end
  return not k
end

-- Receiver power is the telemetry (4.5.0, Gihad 2026-12-27: "if telemetry is on, the airplane
-- is on"; one plane's only switch cuts the receiver's power). On at once, off only after 3 s
-- without it, so a short drop never blinks the button. nil = this radio cannot say: never a
-- guessed ON.
local POWER_GONE = 3
local powerGone, keptV
local function powerTick(t)
  local tel = wm.telemetry()
  if tel == false and P.power then
    if not powerGone or t < powerGone then powerGone = t end
    if t - powerGone < POWER_GONE then return end
  end
  if tel == false then keptV = nil end        -- the next battery never starts with this one's voltage
  P.power, powerGone = tel, nil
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
-- real time since the last reading, while the engine runs (build review: the ground run
-- burns fuel too, and a screen not shown must not pause the sum). It starts again at zero
-- when the engine starts on the ground (newRun), and on a model change.
local function fuelTick(now)
  local c = wm.cfg()
  local src = wm.asSrc(c.fuel)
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

-- A new run from the ground: the fuel used starts at zero (copy: "Fuel remaining counts down
-- from a full tank each time you start the engine on the ground").
local function newRun()
  P.fuelUsed = 0
  P.runFresh = true
end

local function setPhase(to, why)
  if P.phase == to then return end
  pcall(core.diag, "phase", P.phase .. ">" .. to .. " " .. (why or ""))   -- QA reads these (field-test log)
  -- into Flight from the ground: a fresh tank unless this Start already started one with
  -- the engine (the ground run's burn counts). From the Report only once the engine was
  -- seen stopped in it (build: a Report after a telemetry loss in the air, the engine
  -- still running, is the same tank)
  if to == "flight" and ((P.phase == "start" and not P.runFresh) or (P.phase == "report" and P.engOffInReport)) then
    newRun()
  end
  -- each screen's prepared data is let go when it stops being the phase and made again in
  -- wakeup when it shows (build, memory peak 4f): data only, no file is loaded
  if to == "start" then P.runFresh = nil
  else P.pwDigits, P.igDigits, P.sl = nil, nil, nil end   -- the picture (a firmware bitmap) stays, as in 4.1
  if P.phase == "flight" then
    P.flightDigits, P.split, P.split1, P.split2, P.split3, P.split4 = nil, nil, nil, nil, nil, nil
  end
  P.engOffInReport = nil
  P.phase, P.since, P.lastWhy = to, os.time(), why
  P.ver = (P.ver or 0) + 1
end

function ph.phase() return P.phase end

-- The colors wait 2 s: a reading has to stay past a step for 2 s without a break before the
-- color comes, and back for 2 s before it goes, so a reading sitting on the edge never blinks
-- (the voltage did, Gihad 2026-12-26, 4.3.1; the temperatures and the fuel since 4.6.0).
-- `back` is how far the reading must come back. Each step has its own clock.
local HOLD, GONE = 2, 5
local function step(s, past, t, hold)
  if past == s.on then s.since = nil return end
  if not s.since or t < s.since then s.since = t end
  if t - s.since >= (hold or HOLD) then s.on, s.since = past, nil end
end

-- No reading: under 1 s the wait goes on (else a flickering sensor would hide a low battery:
-- tester); under 5 s the color is kept for when the reading is back; after that it is
-- forgotten, so a fresh battery doesn't start out yellow. True once forgotten.
local function noReading(g, t, a, b, c)
  if not g.at or t < g.at then g.at = t end
  if t - g.at >= 1 then
    a.since, b.since = nil, nil
    if c then c.since = nil end
  end
  if t - g.at < GONE then return false end
  a.on, b.on = false, false
  if c then c.on = false end
  return true
end

-- The receiver battery's level follows the voltage alarm (Gihad 2026-12-29, with a 7.2 V
-- alarm: "7.2 would be critical, 7.3 would be a red alarm, 7.4 would be yellow"). It goes by
-- the number on the screen, rounded to a tenth. On the way back up a color goes after 2 s at
-- 0.05 V past the step, or after 10 s with the number above it: with 2 s alone a slow drift
-- blinked every few seconds (tester), and with 0.05 V alone a dip at full throttle left 7.4
-- red for the rest of the flight (simulator). The spoken alarm has its own hold (wm_flight).
local BACK_HOLD = 10
local LOW, VLOW, CRIT = { on = false }, { on = false }, { on = false }
local voltGap = {}
ph.voltSteps = { LOW, VLOW, CRIT }

local function voltTick(t)
  local alarm = math.floor((tonumber(wm.cfg().voltLimit) or 72) + 0.5)
  if P.voltAt ~= alarm then                         -- a new alarm, or another plane
    P.voltAt = alarm
    LOW.at, LOW.on, LOW.since = alarm + 2, false, nil
    VLOW.at, VLOW.on, VLOW.since = alarm + 1, false, nil
    CRIT.at, CRIT.on, CRIT.since = alarm, false, nil
  end
  local lv = wm.has().volt and wm.live()
  local v = lv and lv.volt
  if not v then
    if noReading(voltGap, t, LOW, VLOW, CRIT) then keptV = nil end
    return
  end
  voltGap.at, keptV = nil, v
  -- the tenths as shown, and 0.05 V lower (the hair is for 7.5 * 10 = 74.99..). step() is
  -- called only with something to do, so a settled voltage costs little (4f)
  local shown = math.floor(v * 10 + 0.5)
  local back = math.floor(v * 10 + 0.000001)
  local past = shown <= LOW.at
  if past ~= LOW.on or LOW.since then step(LOW, past, t, not past and back <= LOW.at and BACK_HOLD) end
  past = shown <= VLOW.at
  if past ~= VLOW.on or VLOW.since then step(VLOW, past, t, not past and back <= VLOW.at and BACK_HOLD) end
  past = shown <= CRIT.at
  if past ~= CRIT.on or CRIT.since then step(CRIT, past, t, not past and back <= CRIT.at and BACK_HOLD) end
end

-- The cylinders: hot (red, "too hot") over the alarm, back 3 degrees under it; cold (grey)
-- under 150°F, back 3 degrees over it. The number and its box follow the same state.
local TEMP_BACK = 3
local HOT, COLD = { { on = false }, { on = false } }, { { on = false }, { on = false } }
local tempGap = { {}, {} }
ph.tempSteps = { HOT, COLD }

local function tempTick(t)
  local lim, celsius = wm.tempLimit(), wm.tempIsCelsius()
  if P.tempAt ~= lim then
    P.tempAt = lim
    for i = 1, 2 do HOT[i].on, HOT[i].since, COLD[i].on, COLD[i].since, COLD[i].new = false, nil, false, nil, true end
  end
  local lv, has, cold = wm.live(), wm.has(), celsius and 66 or 150
  for i = 1, 2 do
    local h, c = HOT[i], COLD[i]
    local v = lv and has[i == 1 and "t1" or "t2"] and lv[i == 1 and "t1" or "t2"]
    if not v then
      if noReading(tempGap[i], t, h, c) then c.new = true end
    else
      tempGap[i].at = nil
      step(h, v > lim - (h.on and TEMP_BACK or 0), t)
      if c.new then c.on, c.new = v < cold, nil          -- the first reading: grey at once
      else step(c, v < cold + (c.on and TEMP_BACK or 0), t) end
    end
  end
end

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
    P.fuelUsed, P.fuelAt, P.runFresh = nil, nil, nil
    P.voltAt, P.tempAt = nil, nil                  -- the colors start over (voltTick, tempTick)
    P.power, powerGone, keptV, P.fuelTickAt = nil, nil, nil, nil     -- read again on this very tick
  end
  local tnow = os.clock()
  -- the wakeup that judges a landing is the heaviest one (10,007 on Gihad's real logs): the
  -- colors, which wait 2 s by the clock, look again on the next (4f)
  if not wm.S.justClosed then
    voltTick(tnow)
    tempTick(tnow)
  end
  if not P.fuelTickAt or tnow < P.fuelTickAt or tnow - P.fuelTickAt >= 0.2 then
    P.fuelTickAt = tnow
    fuelTick(tnow)
    powerTick(tnow)
  end
  local fst = wm.state()
  local eng = F.engineRunning() and true or false
  local ign = ignition()
  local ignEdge = ign == true and P.ignPrev == false
  local engEdge = eng and P.engPrev == false
  P.ignPrev, P.engPrev = ign, eng
  if eng and (not P.engSince or engEdge) then P.engSince, P.engClock = now, tnow end
  if not eng then P.engSince, P.engClock = nil, nil end
  -- the picked timer starting (W-25). Only an edge counts: a timer already running at
  -- power-up (the first read) does nothing.
  local trun, treset = timerState()
  local tEdge = trun == true and P.tmPrev == false
  P.tmPrev = trun
  -- the first 3 s after power-up: no edge counts (Gihad's radio, 2026-12-24 boot: a switch
  -- that was on read as off for a moment, so 4.1.1 saw it turn on 2 s after power-up)
  P.bootClock = P.bootClock or tnow
  if tnow >= P.bootClock and tnow - P.bootClock < 3 then tEdge, ignEdge, engEdge = false, false, false end
  local useTimer = trun ~= nil
  -- telemetry that was present and is gone 10 s (ends a Flight no flight was counted in)
  local tel, telLostAt = F.telemetry()
  if tel == true then P.telSeen = true end
  local telGone = P.telSeen and tel == false and telLostAt and os.clock() - telLostAt >= 10
  local p = P.phase
  if p == "report" and not eng then P.engOffInReport = true end
  if p == "start" then
    if engEdge then newRun() end                    -- the engine starts on the ground
    if useTimer and tEdge then setPhase("flight", "timer")      -- first: the timer owns this Flight
    elseif fst == "flight" then setPhase("flight", "takeoff") end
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
      else
        local keep = P.runFresh
        setPhase("start", "aborted")
        P.runFresh = keep                          -- the same tank: the engine may still run
      end
    end
  elseif p == "report" then
    if useTimer and tEdge then setPhase("flight", "timer")
    elseif fst == "flight" then setPhase("flight", "takeoff")
    elseif ignEdge then setPhase("start", "ignition")
    elseif engEdge and ign ~= false then             -- the engine restarted on the ground
      setPhase("start", "engine")
      newRun()
    end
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
  -- dashes for a reading not there yet, on the green button: an opaque dim green (design)
  c.accDim = dark and lcd.RGB(37, 161, 87) or lcd.RGB(95, 174, 128)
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
    if ch == ":" or ch == "," then x = x + 2 * r + gap
    elseif ch == "." then x = x + 2 * math.max(3, math.floor(h * 0.07)) + math.floor(gap * 0.8)
    else x = x + w + gap end
  end
  return x - gap
end

-- Rectangles {x, y, w, h ...} and circles {x, y, r ...} for str at (x, y), height h.
-- A circle shared by two segments is drawn once. A running timer makes new digits every
-- second, so nothing is thrown away here but one small table: the lists of the number made
-- before in the same place (`old`) are filled again (4.6.0, the flight's memory peak: 4f).
local RECTS, CIRCS, NR, NC = nil, nil, 0, 0          -- the lists being filled
local CORNER, SERIAL = { 0, 0, 0, 0, 0, 0 }, 0       -- which corners this digit already has
local function circ(cx, cy, r)
  local n = NC
  CIRCS[n + 1], CIRCS[n + 2], CIRCS[n + 3] = cx, cy, r
  NC = n + 3
end
local function corner(k, cx, cy, r)
  if CORNER[k] == SERIAL then return end
  CORNER[k] = SERIAL
  circ(cx, cy, r)
end
local function bar(rx, ry, rw, rh)
  local n, l = NR, RECTS
  l[n + 1], l[n + 2], l[n + 3], l[n + 4] = rx, ry, rw, rh
  NR = n + 4
end
local function has(on, seg) return string.find(on, seg, 1, true) ~= nil end

local function digits(x, y, h, str, old)
  RECTS, CIRCS, NR, NC = old and old.rects or {}, old and old.circs or {}, 0, 0
  local w, gap, half = math.floor(h * 0.5), math.floor(h * 0.16), math.floor(h / 2)
  local t2 = math.max(4, math.floor(h * 0.12))
  local r2 = math.floor((t2 - 1) / 2)     -- a filled circle is 2r+1 wide: never wider than the bar
  for i = 1, #str do
    local ch = string.sub(str, i, i)
    if ch == ":" or ch == "," then
      local r = math.max(3, math.floor(h * 0.06))
      if ch == "," then
        -- a thousands comma (design, 4.2.0): the dot on the baseline with a slanted tail
        -- below it, so "6,290" never reads as 6.290 beside the voltage's decimal point
        -- (filled circles only, as the digits: no triangle call; QA firmware 2026-12-24)
        local cx, cy = x + r, y + h - r
        circ(cx, cy, r)
        local tr = math.max(1, math.floor(r * 0.6))
        circ(cx + math.floor(r / 3), cy + r, tr)
        circ(cx - math.floor(r / 4), cy + r + tr + 1, tr)
        circ(cx - math.floor(r * 0.8), cy + r + 2 * tr + 2, tr)
      else circ(x + r, y + math.floor(h * 0.3), r) circ(x + r, y + math.floor(h * 0.7), r) end
      x = x + 2 * r + gap
    elseif ch == "." then
      -- a decimal point (4.2.0, the plane voltage): a round dot on the baseline (design)
      local r = math.max(3, math.floor(h * 0.07))
      circ(x + r, y + h - r, r)
      x = x + 2 * r + math.floor(gap * 0.8)
    else
      local on = SG[ch] or ""
      if ch == "1" then
        local cx, y1, y2 = x + math.floor(w / 2), y + r2, y + h - r2          -- centred 1 (design)
        circ(cx, y1, r2) circ(cx, y2, r2)
        bar(cx - r2, y1, t2, y2 - y1)
      else
        SERIAL = SERIAL + 1
        local L, R, T, Mi, B = x + r2, x + w - r2, y + r2, y + half, y + h - r2
        local len = R - L
        if has(on, "a") then corner(1, L, T, r2) corner(2, R, T, r2) bar(L, T - r2, len, t2) end
        if has(on, "g") then corner(3, L, Mi, r2) corner(4, R, Mi, r2) bar(L, Mi - r2, len, t2) end
        if has(on, "d") then corner(5, L, B, r2) corner(6, R, B, r2) bar(L, B - r2, len, t2) end
        if has(on, "f") then corner(1, L, T, r2) corner(3, L, Mi, r2) bar(L - r2, T, t2, Mi - T) end
        if has(on, "b") then corner(2, R, T, r2) corner(4, R, Mi, r2) bar(R - r2, T, t2, Mi - T) end
        if has(on, "e") then corner(3, L, Mi, r2) corner(5, L, B, r2) bar(L - r2, Mi, t2, B - Mi) end
        if has(on, "c") then corner(4, R, Mi, r2) corner(6, R, B, r2) bar(R - r2, Mi, t2, B - Mi) end
      end
      x = x + w + gap
    end
  end
  for k = #RECTS, NR + 1, -1 do RECTS[k] = nil end         -- what a longer number left
  for k = #CIRCS, NC + 1, -1 do CIRCS[k] = nil end
  return { rects = RECTS, circs = CIRCS, right = x - gap }
end

-- A number that keeps its size while its text stays: rebuilt only when it changes.
local function bigNumber(slot, x, y, h, maxW, str)
  local g = P[slot]
  if g and g.str == str and g.x == x and g.y == y and g.h0 == h and g.maxW == maxW then return g end
  local hh = h
  local dw = digitsWidth(h, str)
  if dw > maxW and dw > 0 then hh = math.floor(h * maxW / dw) end
  local d = digits(x, y + (h - hh), hh, str, g)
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

local srcValue = wm.srcValue         -- wm_host's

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
  if P.phase == "flight" then return end            -- a Start peek in the air before any Start: the name only (no file read in flight)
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

-- Fuel: millilitres used, from a "used" sensor (ml) or added up from a flow sensor (ml/min)
-- in ph.tick (every phase, the ground run included). nil = no reading.
local function fuelReading(c)
  if P.fuelIsFlow then return srcValue(c.fuel) and (P.fuelUsed or 0) or nil end
  return srcValue(c.fuel)
end

-- The fuel beside the timer (Gihad 2026-12-27), only with a fuel sensor and a tank size set:
-- percent, millilitres and a bar; yellow at 30% of the tank, red at 15%. Texts are made
-- again only when they change.
local FUEL_LOW, FUEL_VLOW = { on = false }, { on = false }
local fuelGap = {}
ph.fuelSteps = { FUEL_LOW, FUEL_VLOW }
local function fuelPanel(c, now)
  local tank = tonumber(c.tank) or 0
  if tank <= 0 or not wm.asSrc(c.fuel) then return nil end
  local G = P.fuel or {}
  P.fuel = G
  local used = fuelReading(c)
  -- just come up (a new flight, or back from another page): never the color of the flight
  -- before; its own comes after the same 2 s, so one false first reading is not red
  local fresh = not P.fuelSeen or now < P.fuelSeen or now - P.fuelSeen > 2
  P.fuelSeen = now
  if not used then
    -- a dropout under 5 s changes nothing on the page (noReading)
    if not fresh and G.ml and not noReading(fuelGap, now, FUEL_LOW, FUEL_VLOW) then return G end
    FUEL_LOW.on, FUEL_LOW.since, FUEL_VLOW.on, FUEL_VLOW.since = false, nil, false, nil
    if G.ml ~= false then G.ml, G.pct, G.mlS, G.frac, G.level, G.label = false, "--", "No fuel data", 0, nil, "Fuel remaining" end
    return G
  end
  local left = math.max(0, tank - used)
  local ml, pct = math.floor(left + 0.5), math.floor(left / tank * 100 + 0.5)
  fuelGap.at = nil
  if fresh then FUEL_LOW.on, FUEL_LOW.since, FUEL_VLOW.on, FUEL_VLOW.since = false, nil, false, nil end
  step(FUEL_LOW, pct <= 30, now)
  step(FUEL_VLOW, pct <= 15, now)
  local level = FUEL_VLOW.on and "vlow" or FUEL_LOW.on and "low" or nil
  if G.ml ~= ml or G.tank ~= tank or G.level ~= level then
    G.ml, G.tank, G.level, G.frac = ml, tank, level, math.min(1, left / tank)
    G.pct, G.mlS = math.min(100, pct) .. "%", ml .. " ml"
    G.label = level == "vlow" and "Fuel critical" or level and "Fuel low" or "Fuel remaining"
  end
  return G
end

local function tempColour(v, i, p)
  if not v then return p.sub end
  if HOT[i].on then return p.bad end
  if COLD[i].on then return p.sub end                    -- cold: grey under 150°F (W-27)
  return p.text
end

-- ---------------------------------------------------------------- Start layout (4.2.0)

-- Where Start's parts go (design vals.js start3): full page, the picture over the two
-- temps on the left (40%) and the buttons on the right; standard size, the picture (236),
-- the temps column (150) and narrower buttons. With no picture the temps take its room.
-- Worked out in wakeup, once per size, picture and cylinder count.
local function startLayout(w, h, hasPic, cyl)
  local L = P.sl
  if L and L.w == w and L.h == h and L.hasPic == hasPic and L.cyl == cyl then return L end
  local tall = h >= 400
  local gap = tall and 12 or 8
  local top = tall and 84 or 62                      -- strip, then the name row
  local avail = h - top - 8
  L = { w = w, h = h, hasPic = hasPic, cyl = cyl, tall = tall, nameY = tall and 44 or 34, temps = {} }
  -- the temps: full page, across under the picture (118 tall) or the whole column with
  -- none; standard size, a 150 wide column, stacked
  local lw = tall and math.floor((w - 24 - gap) * 0.40) or 150
  local tx, ty, th = 12, top, avail
  if hasPic then
    if tall then L.pic = { x = 12, y = top, w = lw, h = avail - 118 - gap } ty, th = top + avail - 118, 118
    else L.pic = { x = 12, y = top, w = 236, h = avail } tx = 256 end
  end
  local n = cyl == 2 and 2 or 1
  for i = 1, n do
    local t = { label = n == 1 and "Cylinder" or ("Cyl " .. i), x = tx, y = ty, w = lw, h = th }
    if n == 2 and tall then t.w = math.floor((lw - gap) / 2) t.x = tx + (i - 1) * (t.w + gap) end
    if n == 2 and not tall then t.h = math.floor((th - gap) / 2) t.y = ty + (i - 1) * (t.h + gap) end
    t.f = (tall or t.h >= 90) and "xxl" or "l"
    L.temps[i] = t
  end
  local bx = tx + lw + gap
  local sh = math.floor((avail - (tall and 40 or 26) - gap) / 2)
  L.pw = { x = bx, y = top, w = w - bx - 12, h = sh }
  L.ig = { x = bx, y = top + sh + gap, w = w - bx - 12, h = sh }
  L.msgX, L.msgY, L.msgW = bx + 4, top + 2 * sh + gap + (tall and 8 or 2), w - bx - 20
  P.sl = L
  return L
end

-- The value in a switch button (Gihad 2026-12-24: "The voltage should be in the ON button
-- when the airplane is on. The RPM should be in the ignition button when ignition is
-- active"; "Larger font... Bold as well"): bold Rounded digits on the right, about twice
-- the height of ON, V in bold; the receiver battery low in a yellow pill ("Low"), or
-- in a red one ("Very low", then "Critical"). Rebuilt only when the text, level or button changes.
local VOLT_WORD = { low = "Low", vlow = "Very low", crit = "Critical" }
local VOLT_NOTE = { low = "low", vlow = "very low", crit = "critical" }
local function buttonValue(slot, b, tall, num, unit, level)
  local g = P[slot]
  local was = g
  -- compared field by field: no key string made five times a second (memory peak, 4f)
  if g and g.num == num and g.unit == unit and g.level == level and g.b == b then return g end
  local dh = tall and math.min(96, b.h - 52) or math.min(58, b.h - 34)
  if level and not tall then dh = math.min(dh, 50) end      -- the pill stays clear of the alarm's text
  local uf = tall and "lb" or "b"
  local uw = unit and math.floor(draw.measure(uf, unit)) + 6 or 0
  local onW = math.floor(draw.measure(tall and "xxl" or "l", "LIVE"))
  local word = level and VOLT_WORD[level]
  local lf = tall and "b" or "sb"
  local lw = word and math.floor(draw.measure(lf, word)) or 0
  -- the room right of ON / LIVE: the digits shrink rather than run into the word
  local room = b.w - 18 - onW - 16 - uw - (word and (lw + 44 + 10 - 18) or 18)
  local nw = digitsWidth(dh, num)
  if nw > room and room > 0 then
    dh = math.floor(dh * room / nw)
    nw = digitsWidth(dh, num)
  end
  local dy = b.y + b.h - dh - (tall and 16 or 10)
  local x
  g = { num = num, unit = unit, level = level, b = b, uf = uf }
  if word then
    local pw = lw + nw + uw + 44
    local px = b.x + b.w - 10 - pw
    g.pill = { x = px, y = dy - 8, w = pw, h = dh + 16 }
    g.word, g.wf = word, lf
    g.wx, g.wy = px + 14, dy + dh - math.floor(select(2, draw.measure(lf, word)))
    x = px + 26 + lw
  else
    x = b.x + b.w - 18 - uw - nw
  end
  g.d = digits(x, dy, dh, num, was and was.d)
  if unit then g.ux, g.uy = x + nw + 6, dy + dh - math.floor(select(2, draw.measure(uf, unit))) + 2 end
  P[slot] = g
  return g
end

-- The widget painted last is still here (wm_widget, every wakeup on a phase screen): when
-- wakeups come slowly every tick samples and it cannot prepare, but no hidden page may take
-- the screen from it for that (it flashed "Loading...": tester, 4.2.1).
local OWNER_SEC = 2
function ph.here(widget, now) if P.painter == widget then P.ownerAt = now end end

-- Everything the phase screens show, read five times a second while one is shown.
-- ---------------------------------------------------------------- split Flight layout (4.4.0)

local SPLIT = { "split1", "split2", "split3", "split4" }     -- the digits' slots in P

-- The big number in the top half, the readings in large digits below: full page, two rows
-- of two (label left, number right); standard size, or three readings, one row (label
-- above). Worked out in wakeup, once per size and number of readings.
local function splitLayout(w, h, top, tall, n)
  local S = P.split
  if S and S.w == w and S.h == h and S.n == n then return S end
  local gap = tall and 10 or 8
  local mh = (h - top - 8 - gap) // 2
  S = { w = w, h = h, n = n, mh = mh, dy = top + (tall and 18 or 14), dh = mh - (tall and 36 or 28) }
  local y0, cols = top + mh + gap, (tall and n == 4) and 2 or n
  local rows = n // cols
  local tw, th = (w - 24 - (cols - 1) * gap) // cols, (h - 8 - y0 - (rows - 1) * gap) // rows
  for i = 1, n do
    local x, y = 12 + ((i - 1) % cols) * (tw + gap), y0 + ((i - 1) // cols) * (th + gap)
    local nx, ny, nh, nw = x + 158, y + 16, th - 32, tw - 192
    if rows == 1 then
      local lab = tall and 44 or 38                 -- the label's room above the number
      nh = math.min((tw - 40) * 10 // 27, th - lab - 16)
      nx, ny, nw = x + 14, y + lab + (th - lab - 14 - nh) // 2, tw - 22
    end
    S[i] = { x = x, y = y, w = tw, h = th, side = rows == 2, nx = nx, ny = ny, nh = nh, nw = nw }
  end
  P.split = S
  return S
end

-- The readings' digits: a number is made again only when it changes, and two numbers at most
-- in one wakeup, the big one included (about 1.5k instructions each, 4f). The rest wait for
-- the next wakeup (S.owed), which starts with them, so no reading can keep another waiting.
local function prepareSplit(d, w, h, top, tall, big)
  local n = d.cyl == 2 and 4 or 3
  local was = P.split
  local S = splitLayout(w, h, top, tall, n)
  d.split = S
  -- the receiver's words: one line of the largest font that fits, or three rows beside the number
  local rx = S[n]
  if rx.level ~= d.rxLevel then
    rx.level = d.rxLevel
    rx.note = d.rxLevel and VOLT_NOTE[d.rxLevel]
    if rx.note and not rx.side then
      for _, words in ipairs({ "Receiver battery ", "Battery " }) do
        rx.line = words .. rx.note
        for _, f in ipairs({ "std", "s", "xs" }) do
          rx.lineF = f
          if draw.measure(f, rx.line) <= rx.w - 20 then words = nil break end
        end
        if not words then break end
      end
    end
  end
  local g, at = P.flightDigits, os.clock()
  -- the big number is made again for a new text and for a new page size
  local left, first = (g and g.str == big and g.h0 == S.dh and S == was) and 2 or 1, S.owed or 1
  S.owed = nil
  for q = 0, n - 1 do
    local i = (first - 1 + q) % n + 1
    local t, k = S[i], nil
    if i == n then k = d.rxv and math.floor(d.rxv * 10 + 0.5)
    elseif i == n - 1 then
      -- the RPM moves all the time: new digits once a second, or at a step of 100 (as the
      -- page repaints), not five times a second (garbage, the flight's memory peak: 4f)
      k = d.rpm and math.floor(d.rpm / 10 + 0.5) * 10
      if k and t.k and t.at and at >= t.at and at - t.at < 1 and math.abs(k - t.k) < 100 then k = t.k end
    else
      k = i == 1 and d.t1 or i == 2 and d.t2 or nil
      k = k and math.floor(k + 0.5)
    end
    if t.g == nil or t.k ~= k then
      if left > 0 then
        left, S.made, t.k, t.at = left - 1, (S.made or 0) + 1, k, at
        t.g = bigNumber(SPLIT[i], t.nx, t.ny, t.nh, t.nw,
          k == nil and "--" or i == n and string.format("%.1f", k / 10) or i == n - 1 and rpmText(k) or tostring(k))
      elseif not S.owed then S.owed = i end
    end
  end
  return S
end

-- The page on screen was not prepared for a while (wm_host gives it a tick, S.pageLate).
function ph.late(widget, now)
  return P.painter == widget and P.doneAt ~= nil and now - P.doneAt > 1.4
end

function ph.prepare(widget, now)
  local shown = ph.shown(widget)
  if shown == "report" then return end
  -- The prepared screen is shared, so only the widget painted last prepares it: one on a
  -- hidden page, or made and not painted yet, would swap in its own size or phase.
  -- When that widget has been silent for 2 s (Ethos removed it, or it shows another
  -- view), a painted one takes over: the page on screen must never stop updating. If a hidden
  -- one gets there first, its change makes the page on screen repaint and take it back.
  local seen = os.clock()
  if P.painter ~= widget then
    if not (widget.full and widget.winW and widget.winH) then return end
    if P.ownerAt and seen >= P.ownerAt and seen - P.ownerAt < OWNER_SEC then return end
    P.painter, P.winW, P.winH = widget, widget.winW, widget.winH
  end
  P.ownerAt = seen
  -- laid out for the size last painted (ph.paint), never for a guess: a widget Ethos has
  -- made but not painted yet has no size, and this data is shared by every widget (Gihad's
  -- X20RS, 2026-12-25: such a widget laid Start out for 800x480 and the 784x294 page drew it)
  local w, h = P.winW, P.winH
  if not (w and h) then return end
  local t = os.clock()
  if P.prepAt and t >= P.prepAt and t - P.prepAt < PREP_SEC and P.prepPhase == shown and P.prepW == w and P.prepH == h then return end
  P.prepAt, P.prepPhase, P.prepW, P.prepH, P.doneAt = t, shown, w, h, t      -- doneAt stays when digits are owed
  local c = wm.cfg()
  local lv = wm.live() or {}
  local has = wm.has()
  local d = P.d or {}
  P.d = d
  d.pw, d.ig = P.power, ignition()
  d.rxv = has.volt and lv.volt or nil
  -- the voltage in the button outlives a short drop too, 5 s at most (voltTick)
  if shown == "start" and d.pw then d.rxv = d.rxv or keptV end
  d.txv = srcValue(radioSource())
  d.rpm = has.rpm and lv.rpm or nil
  d.t1, d.t2 = has.t1 and lv.t1 or nil, has.t2 and lv.t2 or nil
  d.cyl = wm.cylinders()
  d.celsius = wm.tempIsCelsius()
  d.lim = wm.tempLimit()
  d.rxLevel = d.rxv ~= nil and (CRIT.on and "crit" or VLOW.on and "vlow" or LOW.on and "low") or nil   -- voltTick
  d.hot1, d.hot2 = d.t1 ~= nil and HOT[1].on, d.t2 ~= nil and HOT[2].on              -- tempTick
  d.cold1, d.cold2 = COLD[1].on, COLD[2].on
  d.w, d.h = w, h
  local tall = h >= 400
  ph.stripLayout(w, tall)
  local top = (tall and 34 or 26) + (tall and 10 or 8)
  if shown == "start" then
    modelLook()
    local L = startLayout(w, h, P.pic ~= nil, d.cyl == 2 and 2 or 1)
    -- the texts are made only when what they show changes (each new string is garbage
    -- five times a second otherwise: the flight's memory peak, 4f)
    local v10 = d.rxv and math.floor(d.rxv * 10 + 0.5)
    if v10 ~= P.v10 or P.v10s == nil then P.v10, P.v10s = v10, v10 and string.format("%.1f", v10 / 10) or "--" end
    local r = d.rpm and math.floor(d.rpm / 10 + 0.5) * 10   -- 10 RPM steps: fewer digit rebuilds
    if r ~= P.rpmN or P.rpmS == nil then P.rpmN, P.rpmS = r, rpmText(r) or "--" end
    d.pwVal = d.pw == true and buttonValue("pwDigits", L.pw, tall, P.v10s, d.rxv and "V" or nil, d.rxLevel) or nil
    d.igVal = d.ig == true and buttonValue("igDigits", L.ig, tall, P.rpmS, nil, nil) or nil
    d.pwDim, d.igDim = d.rxv == nil, d.rpm == nil
    -- the radio battery on the name row (the plane's is in the power button now)
    local t10 = d.txv and math.floor(d.txv * 10 + 0.5)
    if t10 ~= P.t10 or d.txt == nil or P.nameFor ~= P.name or P.nameW ~= w then
      P.t10, P.nameFor, P.nameW = t10, P.name, w
      d.txt = "Radio battery " .. volts(d.txv)                                 -- copy
      d.nameS = draw.fit(P.name or "", w - 28 - draw.measure(tall and "s" or "xs", d.txt) - 16, tall and "l" or "std")
    end
    -- the alarms beside their readings (Gihad 2026-12-27: "on the start screen where it's most relevant")
    local va = tonumber(c.voltLimit) or 72
    if P.alarmT ~= d.lim or P.alarmV ~= va then
      P.alarmT, P.alarmV = d.lim, va
      d.tAlarm, d.vAlarm = math.floor(d.lim + 0.5) .. "° alarm", string.format("%.1f V alarm", va / 10)
    end
    d.hasV = has.volt
    -- the status line: an ignition switch not set never blocks "Ready to start" (W-26.5), but
    -- it needs the plane's telemetry: a radio that cannot tell is not ready either (tester,
    -- 4.5.0). The engine running gives its running time (copy F03).
    local ready = d.pw == true and d.ig ~= false
    local msg, run
    if P.engClock and F.engineRunning() then
      run = math.max(0, math.floor(now - P.engClock))            -- both os.clock
    elseif ready then msg = "Ready to start"
    else msg = d.pw == nil and "Receiver power unknown" or "" end   -- off is on the buttons already (4.6.0)
    local mk = msg or run
    if mk ~= P.msgK or P.msgW ~= L.msgW then
      P.msgK, P.msgW = mk, L.msgW
      d.msgOn = ready or run ~= nil
      if run then
        -- a new text every second: never measured itself (draw's width cache would fill
        -- with them, the flight's memory peak, 4f); its longest form is, once
        d.msgF = tall and "l" or "s"
        if draw.measure(d.msgF, "Engine running, 59 min 59 s") <= L.msgW then
          d.msg = string.format("Engine running, %d min %d s", run // 60, run % 60)   -- copy F03
        else d.msg = "Engine running" end
      else
        d.msgF = tall and "l" or (#msg > 20 and "s" or "std")
        d.msg = draw.fit(msg, L.msgW, d.msgF)
      end
    end
  elseif shown == "flight" then
    local fl = F.current()
    local big, label, state = nil, nil, "none"
    local v, left = timerReading(c)
    if v == nil then
      local since = fl and fl.countedAt
      big, label = mmss(since and math.max(0, now - since) or 0), "Flight time"   -- no timer picked (W-28.6)
    elseif left == nil then
      big, label = mmss(v), "Flight time"
    else
      -- yellow with a minute left, red at zero (fixed since 4.6.0)
      big = mmss(left)
      if left <= 0 then state, label = "red", "Over time"
      elseif left <= 60 then state, label = "yellow", "Land soon"
      else state, label = "green", "Time remaining" end
    end
    d.big, d.label, d.state = big, label, state
    d.fuel = fuelPanel(c, t)
    local S = prepareSplit(d, w, h, top, tall, big)
    -- the fuel's box: under the words on the full page, right of them on the standard one,
    -- where an hour's digits leave them their room
    if d.fuel and not S.fx then
      if tall then S.fx, S.fy, S.fw, S.fh = w - 266, top + 92, 240, S.mh - 104
      else S.fx, S.fy, S.fw, S.fh = w - 270, top + 10, 248, S.mh - 20 end
    end
    local mw = math.floor((w - 24) * 0.66) - 36
    if d.fuel and not tall then mw = S.fx - 30 - 170 end
    local g = bigNumber("flightDigits", 30, S.dy, S.dh, mw, big)
    -- the words go right of the number: the largest font that fits; "Time remaining" on
    -- two rows (Gihad 2026-12-27)
    local x, fuel = g.right + (tall and 34 or 26), d.fuel ~= nil
    if x ~= d.wordX or label ~= d.wordFor or fuel ~= d.wordFuel then
      d.wordX, d.wordFor, d.wordFuel = x, label, fuel
      local a, b = string.match(label, "^(Time) (remaining)$")
      d.word1, d.word2 = a or label, b
      local room = (fuel and not tall and S.fx - 10 or w - 26) - x
      d.wordF = tall and "xl" or "l"
      if draw.measure(d.wordF, b or label) > room then d.wordF = "std" end
      if draw.measure(d.wordF, b or label) > room then d.wordF = "s" end
    end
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
  same(10, d.label) same(11, d.fuel and d.fuel.ml) same(12, d.fuel and d.fuel.level) same(13, d.msg) same(14, P.pic ~= nil) same(15, P.name)
  same(16, w) same(17, d.state) same(18, d.rxLevel) same(19, d.cyl) same(20, h)
  same(21, d.split) same(22, d.hot1) same(23, d.hot2)
  same(24, d.split and d.split.made) same(25, d.cold1) same(26, d.cold2) same(27, d.tAlarm) same(28, d.vAlarm)
  if d.split and d.split.owed then P.prepAt = nil end        -- the digits left over: next wakeup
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
  local x, cw = 10, math.floor((w - 20) / NPH)
  local th = tall and 18 or 15
  L = { h = h, f = f, x = x, cw = cw, ty = 6 + math.floor((h - 4 - th) / 2), bx = {}, tx = {} }
  for i = 1, NPH do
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
  for i = 1, NPH do
    draw.round(L.bx[i], 6, L.cw - 4, L.h - 4, 6, i == cur and p.text or p.tile)
  end
  widget.stripH, widget.stripX, widget.stripW = L.h + 8, L.x, L.cw
  if lite then return L.h + 8 end              -- a slide frame draws shapes only (wm_widget)
  draw.font(L.f)
  for i = 1, NPH do
    draw.text(L.tx[i], L.ty, NAMES[PHASES[i]], i == cur and p.bg or p.sub)
  end
  widget.stripH, widget.stripX, widget.stripW = L.h + 8, L.x, L.cw
  return L.h + 8
end
ph.strip = strip

-- Receiver power / Ignition tile (W-26.2): green with ON or LIVE when on, OFF when off, with
-- offSub under it (4.5.0: "No signal", the radio cannot tell off from out of reach);
-- "Not set" when no ignition switch is set, "--" when the radio cannot tell the power.
-- note: the alarm, small in the top right corner.
local function switchTile(x, y, w, h, label, on, onWord, tall, p, offSub, note)
  local live = on == true
  box(x, y, w, h, 10, p, live and p.acc or nil)
  draw.text(x + 18, y + 12, label, live and p.accInk or p.sub, tall and "std" or "s")
  if note then draw.textRight(x + w - 18, y + (tall and 16 or 10), note, live and p.accInk or p.sub, tall and "s" or "xs") end
  local word = on == nil and (offSub and "--" or "Not set") or (live and onWord or "OFF")
  local f = on == nil and (tall and "l" or "std") or (tall and "xxl" or "l")
  local up = on == nil and (tall and 44 or 32) or (tall and 56 or 40)
  if on == false and offSub then
    up = up + (tall and 30 or 17)
    draw.text(x + 18, y + h - (tall and 38 or 25), offSub, p.sub, tall and "std" or "xs")
  end
  draw.text(x + 18, y + h - up, word, live and p.accInk or p.sub, f)
end

-- A cylinder temp on Start (4.2.0): the value, and a bar up to the alarm (red tick),
-- grey while cold, red over the limit (the Warm-up tiles' rule, W-27).
local function tempTile(t, v, i, tall, p, d)
  box(t.x, t.y, t.w, t.h, 10, p)
  draw.text(t.x + 12, t.y + 8, t.label, p.sub, tall and "s" or "xs")
  draw.text(t.x + 12, t.y + (tall and 30 or 22), v and (math.floor(v + 0.5) .. "°") or "--", tempColour(v, i, p), t.f)
  draw.textRight(t.x + t.w - 12, t.y + (tall and 10 or 8), d.tAlarm or "", p.sub, "xs")
  local lo = d.celsius and 38 or 100
  local bx, bw, bh = t.x + 12, t.w - 24, tall and 8 or 6
  local by = t.y + t.h - (tall and 18 or 12)
  local frac = v and math.max(0, math.min(1, (v - lo) / math.max(1, d.lim - lo))) or 0
  draw.rect(bx, by, bw, bh, p.bar)
  if frac > 0 then draw.rect(bx, by, math.floor(bw * frac), bh, COLD[i].on and p.sub or p.acc) end
  draw.rect(bx + bw - 2, by - 4, 2, bh + 8, p.bad)
end

local function paintValue(g, dim, p)
  if not g then return end
  local col = dim and p.accDim or p.accInk
  if g.pill then
    local red = g.level ~= "low"
    local pl = g.pill
    draw.round(pl.x, pl.y, pl.w, pl.h, 14, red and p.badBlock or p.warn)
    col = red and p.badInk or p.warnInk
    draw.text(g.wx, g.wy, g.word, col, g.wf)
  end
  paintDigits(g.d, col)
  if g.unit then draw.text(g.ux, g.uy, g.unit, col, g.uf) end
end

-- Start (4.2.0, design vals.js start3): name and radio battery, the picture, the temps,
-- the power and ignition buttons with their values, the status line.
local function paintStart(widget, w, h, p, top, d)
  local L = P.sl
  if not L then return end
  local tall = L.tall
  draw.text(14, L.nameY, d.nameS or "", p.text, tall and "l" or "std")
  draw.textRight(w - 14, L.nameY + (tall and 8 or 4), d.txt or "", p.sub, tall and "s" or "xs")
  local pic, pb = P.pic, L.pic
  if pic and pb then
    -- the picture fills its box keeping its shape, centred
    local bw, bh2 = pb.w, pb.h
    if pic.w > 0 and pic.h > 0 then
      local s = math.min(pb.w / pic.w, pb.h / pic.h)
      bw, bh2 = math.floor(pic.w * s), math.floor(pic.h * s)
    end
    local ok = pcall(lcd.drawBitmap, pb.x + math.floor((pb.w - bw) / 2), pb.y + math.floor((pb.h - bh2) / 2), pic.bmp, bw, bh2)
    if not ok then P.pic = nil end
  end
  for i, t in ipairs(L.temps) do tempTile(t, i == 1 and d.t1 or d.t2, i, tall, p, d) end
  local b = L.pw
  switchTile(b.x, b.y, b.w, b.h, "Receiver power", d.pw, "ON", tall, p, "No signal", d.hasV and d.vAlarm or nil)
  if d.pw == true then paintValue(d.pwVal, d.pwDim, p) end
  b = L.ig
  switchTile(b.x, b.y, b.w, b.h, "Ignition", d.ig, "LIVE", tall, p)
  if d.ig == true then paintValue(d.igVal, d.igDim, p) end
  draw.text(L.msgX, L.msgY, d.msg or "", d.msgOn and p.acc or p.sub, d.msgF or "std")
end

-- One reading of the Flight screen. note: why the box is coloured ("too hot", or the
-- receiver battery's "low" / "very low" / "critical", with its words made in prepareSplit).
local function splitTile(t, label, unit, col, tall, p, note, red)
  local ink = note and (red and p.badInk or p.warnInk)
  box(t.x, t.y, t.w, t.h, 10, p, note and (red and p.badBlock or p.warn) or nil)
  local lx, ly, lf = t.x + 14, t.y + 8, t.w < 170 and "s" or tall and "l" or "std"
  if t.side then
    lx, ly = t.x + 18, t.y + t.h // 2 - (note and 32 or 18)
    if note and unit == "V" then                      -- "Receiver" / "battery" / "low"
      ly, lf = t.y + t.h // 2 - 45, "std"
      draw.text(lx, ly + 28, "battery", ink, lf)
      draw.text(lx, ly + 56, note, ink, lf)
    elseif note then draw.text(lx, ly + 34, note, ink, lf) end
  elseif note and unit == "V" then lx, label, lf = t.x + 10, t.line, t.lineF
  elseif note then label = label .. " " .. note end
  draw.text(lx, ly, label, ink or p.sub, lf)
  local g = t.g
  if not g then return end
  col = ink or (t.k and col or p.sub)
  paintDigits(g, col)
  if t.k and unit == "V" then draw.text(g.right + 10, t.ny + t.nh - (tall and 30 or 25), unit, col, lf)
  elseif t.k and unit then draw.text(g.right + 6, t.ny + t.nh - g.hh - 6, unit, col, lf) end
end

local function paintSplit(S, p, d, tall)
  local n = S.n
  for i = 1, n - 2 do
    local v, hot = d.t1, d.hot1
    if i == 2 then v, hot = d.t2, d.hot2 end
    splitTile(S[i], i == 1 and "Cyl 1" or "Cyl 2", "°", tempColour(v, i, p), tall, p, hot and "too hot" or nil, true)
  end
  splitTile(S[n - 1], "RPM", nil, p.text, tall, p)
  local red = d.rxLevel ~= "low"
  splitTile(S[n], "Receiver", "V", p.text, tall, p, S[n].note, red)
end

-- The fuel, in a box of its own on the timer's (4.6.0).
local function paintFuel(G, S, p, tall)
  local x, y, w, h = S.fx, S.fy, S.fw, S.fh
  local red = G.level == "vlow"
  local bg = red and p.badBlock or G.level and p.warn or p.tile
  local ink = red and p.badInk or G.level and p.warnInk
  box(x, y, w, h, 10, p, bg)
  draw.text(x + 14, y + 8, G.label, ink or p.sub, tall and "std" or "s")
  draw.text(x + 14, y + (tall and 32 or 28), G.pct, ink or p.text, "xxl")
  draw.textRight(x + w - 14, y + (tall and 54 or 50), G.mlS, ink or p.sub, tall and "std" or "s")
  local bx, by, bw = x + 14, y + h - 16, w - 28
  draw.rect(bx, by, bw, 8, ink or p.bar)
  if ink then draw.rect(bx + 1 + math.floor((bw - 2) * G.frac), by + 1, math.ceil((bw - 2) * (1 - G.frac)), 6, bg)
  elseif G.frac > 0 then draw.rect(bx, by, math.floor(bw * G.frac), 8, p.acc) end
end

-- Flight (4.6.0: the split screen is the only one): the time in the top half, with its words
-- right of it and the fuel under or beside them; the readings large below.
local function paintFlight(w, h, p, top, d)
  local tall = h >= 400
  local st, S = d.state, d.split
  local fill = st == "red" and p.badBlock or st == "yellow" and p.warn or st == "green" and p.acc or nil
  local ink = st == "red" and p.badInk or st == "yellow" and p.warnInk or st == "green" and p.accInk or p.text
  box(12, top, w - 24, S.mh, 12, p, fill)
  local ly = top + (tall and 12 or 6)
  draw.text(d.wordX, ly, d.word1 or "", ink, d.wordF)
  if d.word2 then draw.text(d.wordX, ly + (tall and 36 or 28), d.word2, ink, d.wordF) end
  paintDigits(P.flightDigits, ink)
  if d.fuel and S.fx then paintFuel(d.fuel, S, p, tall) end
  paintSplit(S, p, d, tall)
end

-- Paints a phase screen (Start, Flight). The Report is wm_screens' own,
-- drawn under the strip (ph.paintStrip).
function ph.paint(widget, w, h, shown)
  local p = palette()
  draw.rect(0, 0, w, h, p.bg)
  local tall = h >= 400
  local top = strip(widget, w, tall, p, shown) + (tall and 2 or 0)
  P.painter, P.winW, P.winH = widget, w, h         -- ph.prepare works for this widget, at this size
  P.ownerAt = os.clock()
  local d = P.d
  -- never another size's layout: it would run off the page, and a picture drawn past the
  -- bottom edge leaves a line there that no later paint clears
  if not d or d.phase ~= shown or d.w ~= w or d.h ~= h or (shown == "start" and not P.sl) then
    widget.waitAt = widget.waitAt or os.clock()    -- wm_widget asks for a repaint until this clears
    draw.text(14, top + 10, "Loading...", p.sub, "s")
    return
  end
  widget.waitAt = nil
  if shown == "start" then paintStart(widget, w, h, p, top, d)
  else paintFlight(w, h, p, top, d) end
end

-- A tap on the strip shows that phase for 10 s (W-25.6). Returns true when used.
function ph.stripTap(widget, x, y)
  local sh, sx, sw = widget.stripH, widget.stripX, widget.stripW
  if not (sh and sx and sw and x and y) or y >= sh then return false end
  local i = math.floor((x - sx) / sw) + 1
  if i < 1 or i > NPH then return true end
  local target = PHASES[i]
  if target == P.phase then widget.peek = nil
  else widget.peek = { phase = target, at = os.clock() } end
  widget.view, widget.sel = "home", 1
  return true
end

M.wmph = ph
end
