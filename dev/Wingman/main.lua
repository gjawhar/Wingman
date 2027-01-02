-- Wingman (Flight Counter 3) -- counts flights from a switch or logic switch
-- you choose, keeps one line per flight, shows today, lifetime and monthly
-- history, and, once the assistant is switched on in settings, watches the
-- engine and the link in flight: spoken limits, a post-flight pop-up when a
-- value is a new high or low for this plane, a flight report and a live
-- pre-flight screen. Same widget key and data folder as Flight Counter 2, so
-- nothing is lost on update. Every entry point is pcall-wrapped so a failure
-- shows as text instead of silently stopping the counting.

--
-- The modules load in the first create (or read, configure), not when this file
-- runs: Ethos runs every installed script's main.lua at power-up on every model,
-- and loading them here kept ~500 KB of compiled code in Lua RAM even on models
-- without a Wingman screen. An X20 Pro (26.2.0) killed Lua for "too much RAM"
-- the day 3.0.0 went in beside Nice Flight! and Throw Trainer (2026-12-01).
local core, draw, screen, config, wm, wms
local lastError, loggedError, lastErrorAt = nil, nil, nil

-- The assistant's four modules load under pcall: a fault in any of them (a bad
-- copy, a firmware without an API) leaves the plain counter running, with the
-- reason on the status line, instead of taking the widget down with it.
local function nullAssistant(reason)
  local noop = function() end
  local cfg = { on = false, sensors = {} }
  local wm = setmetatable({ S = {}, cfg = function() return cfg end, report = function() return nil end,
                            mark = function() return nil end, liveOn = function() return false end,
                            state = function() return "off" end, reportState = function() return "none" end,
                            status = function() return "bad", "Wingman failed to load: " .. string.sub(reason, 1, 50), "Wingman failed" end },
                          { __index = function() return noop end })
  local wms = { view = function() return "home" end, event = function() return false end,
                paint = noop, drawReportButton = function() return nil end }
  return wm, wms
end

-- Absolute folders first: a relative path inside a callback may not resolve
-- against this script's folder, and Nice Flight! and Throw Trainer ship a core.lua
-- too. The core found must also say it is this app (core.APP).
local DIRS = { "/scripts/Wingman/", "SCRIPTS:/Wingman/", "" }
local loadError, loadTriedAt = nil, nil
local perfMark                           -- defined below; hooked into screen at load

local function loadModules()
  if screen then return true end
  local now = os.time()
  if loadTriedAt and now >= loadTriedAt and now - loadTriedAt < 5 then return false end
  loadTriedAt = now
  local ok, err = pcall(function()
    local base, c, firstErr
    for _, d in ipairs(DIRS) do
      local f, e = loadfile(d .. "core.lua")
      if f then
        local okC, mod = pcall(f)
        if okC and type(mod) == "table" and mod.APP == "wingman" then base, c = d, mod break end
        e = okC and ("not this app's core.lua in '" .. d .. "'") or mod
      end
      if f then firstErr = e else firstErr = firstErr or e end   -- a file that exists says more
    end
    if not c then error(firstErr or "core.lua not found") end
    local dr = assert(loadfile(base .. "draw.lua"))(c)
    local sc = assert(loadfile(base .. "screen.lua"))(c, dr)
    local cf = assert(loadfile(base .. "config.lua"))(c, sc)
    -- The assistant's four modules load under pcall: a fault in any of them (a
    -- bad copy, a firmware without an API) leaves the plain counter running, with
    -- the reason on the status line, instead of taking the widget down with it.
    local a, as
    local okA, errA = pcall(function()
      local wmF = assert(loadfile(base .. "wm_flight.lua"))()
      local wmH = assert(loadfile(base .. "wm_history.lua"))()
      a  = assert(loadfile(base .. "wm_host.lua"))(c, wmF, wmH)
      as = assert(loadfile(base .. "wm_screens.lua"))(c, dr, a, wmH)
      cf.wm = a                              -- the Wingman section of the settings form
      cf.onErase = function() a.erase() end
      a.init()
    end)
    if not okA then
      a, as = nullAssistant(tostring(errA))
      cf.wm, cf.onErase = nil, nil
      lastError = "assistant load: " .. tostring(errA)
    end
    sc.wm, sc.wms = a, as                  -- home mark and status-line messages
    as.screen = sc                         -- the Report's count tile shares the counter's status words
    sc.mark = perfMark
    core, draw, screen, config, wm, wms = c, dr, sc, cf, a, as
  end)
  if not ok then loadError = tostring(err) return false end
  loadError = nil
  return true
end
local ERROR_SHOW_SEC = 300           -- a red error line stays this long, then clears

-- Timing probe (2026-11-25): the X20RS still stuttered while this page slid in after
-- the paint was slimmed, so the radio now measures itself. os.clock() has 1 ms
-- resolution on Ethos. Paint only adds to the counters; the "perf" diag row is
-- written from wakeup once a minute, and only when something was painted.
local perf = { pn = 0, ps = 0, pm = 0, wn = 0, ws = 0, wm = 0, sec = nil, secN = 0, secMax = 0, at = nil,
               sect = {}, markAt = nil, ln = 0, ls = 0, rows = 0,
               lwN = 0, lwMax = 0, lwAsks = 0, lastWake = nil, gapMax = 0 }
-- lwN/lwMax/lwAsks: lite episodes, the longest wait from the last lite frame to the full
-- repaint and the requests that took; gapMax: the longest pause between two wakeups
-- (a history read at power-up stalls wakeup, and with it the follow-up repaint)
local PERF_FIRST_SEC, PERF_SEC = 60, 600   -- first row a minute after power-up, then every ten minutes:
                                           -- diag.csv keeps 300 rows and the trouble rows must survive a day
local SECTIONS = { "hdr", "tiles", "status", "chart", "cnt", "asst", "inv" }   -- paint parts, then wakeup parts

-- screen.paintFull calls screen.mark("name") at each section's end; the time since the
-- previous mark is credited to that section
perfMark = function(name)
  local t = os.clock()
  if perf.markAt and t >= perf.markAt and not perf.liteFrame then perf.sect[name] = (perf.sect[name] or 0) + (t - perf.markAt) end
  perf.markAt = t
end

local function perfPaint(t0, lite)
  local dt = os.clock() - t0
  if dt < 0 or dt > 5 then return end            -- a clock step, not a paint
  perf.pn, perf.ps = perf.pn + 1, perf.ps + dt
  if lite then perf.ln, perf.ls = perf.ln + 1, perf.ls + dt end
  if dt > perf.pm then perf.pm = dt end
  local s = os.time()
  if s ~= perf.sec then perf.sec, perf.secN = s, 0 end
  perf.secN = perf.secN + 1
  if perf.secN > perf.secMax then perf.secMax = perf.secN end
end

local function perfWakeup(t0, now)
  local dt = os.clock() - t0
  if dt >= 0 and dt < 5 then
    perf.wn, perf.ws = perf.wn + 1, perf.ws + dt
    if dt > perf.wm then perf.wm = dt end
  end
  if perf.at == nil or now < perf.at then perf.at = now return end
  if now - perf.at < (perf.rows == 0 and PERF_FIRST_SEC or PERF_SEC) then return end
  perf.at = now
  if perf.pn > 0 then
    perf.rows = perf.rows + 1
    local parts = {}
    for _, k in ipairs(SECTIONS) do
      -- paint sections are averaged over the full frames only (lite ones skip status and chart)
      local n = (k == "cnt" or k == "asst" or k == "inv") and perf.wn or (perf.pn - perf.ln)
      if n > 0 then parts[#parts + 1] = string.format("%s=%.1f", k, (perf.sect[k] or 0) * 1000 / n) end
    end
    pcall(core.diag, "perf", string.format("paint n=%d avg=%.1fms max=%.1fms peak/s=%d lite n=%d avg=%.1fms litewait n=%d max=%.2fs asks=%d gap=%.2fs wake n=%d avg=%.2fms max=%.1fms %s",
      perf.pn, perf.ps * 1000 / perf.pn, perf.pm * 1000, perf.secMax,
      perf.ln, perf.ln > 0 and perf.ls * 1000 / perf.ln or 0,
      perf.lwN, perf.lwMax, perf.lwAsks, perf.gapMax,
      perf.wn, perf.wn > 0 and perf.ws * 1000 / perf.wn or 0, perf.wm * 1000, table.concat(parts, " ")))
  end
  perf.pn, perf.ps, perf.pm, perf.secMax, perf.wn, perf.ws, perf.wm, perf.ln, perf.ls = 0, 0, 0, 0, 0, 0, 0, 0, 0
  perf.lwN, perf.lwMax, perf.lwAsks, perf.gapMax = 0, 0, 0, 0
  perf.sect = {}
end

local function create()
  if loadModules() then
    local ok, err = pcall(core.init)
    if not ok then lastError = "init: " .. tostring(err) end
  end
  return { pending = {}, lastInvalidate = 0, lastState = nil, view = "home", sel = 1, wantSeen = 0,
           createdAt = os.clock() }
end

local invalidateTick            -- defined after wakeup

local function counterTick()
  core.init()
  core.service()
  core.checkModel()
  core.poll()
  core.view(os.time())             -- the counter's view is built here, never in paint
end

local function assistantTick(widget)
  wm.wakeup(os.clock())
  config.refreshLive(widget, os.clock())
  widget.curView = wms.view(widget)
  wm.precompute(widget.curView, widget.detailKey)
  if widget.curView == "home" and wm.cfg().on then wms.preparePanel() end   -- the last-flight panel's strings
  -- the pop-up's Show details button sends every widget to the Report
  if wm.S.wantId and wm.S.wantId ~= widget.wantSeen then
    widget.wantSeen = wm.S.wantId
    widget.view, widget.sel = "report", 1
  end
end

-- Lite slide frames (2026-11-25). While a page slides in or out Ethos repaints the
-- widget on every frame, and a full home page costs ~83 ms on the X20RS (16 header,
-- 29 tiles, 4 status, 34 chart; each drawText 1-3 ms). Paints closer together than
-- LITE_GAP can only be frames of a slide (the idle page repaints at most once a
-- second), so those frames skip the chart's text and the status line. A quarter of a
-- second after the last frame, wakeup asks for one full repaint.
-- A frame this widget asked for itself (a state change, a key, the pop-up, this very
-- request) is never lite, however close to the last one: those are the pairs that
-- happen at rest (a countdown starting just before a second boundary, Live -> home).
-- The slide frames are the only paints nobody asked for. widget.wantPaint marks ours.
local LITE_GAP = 0.25
local LITE_RETRIES = 4     -- full-repaint requests after a slide before giving up (a page
                           -- hidden mid-slide is repainted by Ethos when it next slides in)
local LITE_RUN = 8         -- consecutive lite frames before one full frame is forced anyway: should a
                           -- neighbouring widget keep every frame coming fast, the text still shows
local LITE_BOOT_GRACE = 15 -- seconds after power-up with no lite frames: Ethos is slow to honour the
                           -- follow-up repaint right after boot (measured 2026-11-25: a bare page for
                           -- 1.08 s on the first slide, 0.25 s on every later one)

local function liteTick(widget)
  if not widget.liteShown then return end
  local t = os.clock()
  if not widget.lastPaintAt or t < widget.lastPaintAt or t - widget.lastPaintAt < LITE_GAP then return end
  if widget.liteAskedAt and t >= widget.liteAskedAt and t - widget.liteAskedAt < LITE_GAP then return end
  if (widget.liteAsked or 0) >= LITE_RETRIES then widget.liteShown = false return end
  widget.liteAsked, widget.liteAskedAt = (widget.liteAsked or 0) + 1, t
  widget.wantPaint = true
  lcd.invalidate()
end

local function wakeup(widget)
  if not screen then
    -- create could not load the modules (a bad copy, a busy card): retry every
    -- few seconds; the next tick initialises the counter
    loadModules()
    lcd.invalidate()
    return
  end
  local t0 = os.clock()
  perf.markAt, perf.liteFrame = t0, false
  if perf.lastWake and t0 >= perf.lastWake and t0 - perf.lastWake > perf.gapMax then perf.gapMax = t0 - perf.lastWake end
  perf.lastWake = t0
  -- the counter and the assistant are wrapped separately: a fault in one half
  -- must not stop the other from running every tick
  local ok, err = pcall(counterTick)
  if not ok then lastError = "wakeup: " .. tostring(err) end
  perfMark("cnt")
  ok, err = pcall(assistantTick, widget)
  if not ok then lastError = "assistant: " .. tostring(err) end
  perfMark("asst")
  local now = os.time()
  if lastError and lastError ~= loggedError then
    loggedError, lastErrorAt = lastError, now
    pcall(core.diag, "wm_error", lastError)
  elseif lastError and lastErrorAt and now - lastErrorAt > ERROR_SHOW_SEC then
    lastError = nil                  -- shown long enough; the diag row keeps it
  end
  pcall(invalidateTick, widget, now)
  pcall(liteTick, widget)
  perfMark("inv")
  pcall(perfWakeup, t0, now)
end

-- Repaint at once on a state change; twice a second on the Live view; once a second
-- on the home view only while something there moves (the countdown, a pill). An idle
-- home page (10k instructions, 250 lcd calls) is otherwise left alone.
invalidateTick = function(widget, now)
  local view = widget.curView or wms.view(widget)
  local v = core.cachedView(now)
  local day = core.today(now)
  local cs, ver, ready, ws = core.counter().state, core.S.version, core.ready(), wm.state()
  local changed = cs ~= widget.lastCs or ver ~= widget.lastVer or ready ~= widget.lastReady or view ~= widget.lastView
    or widget.sel ~= widget.lastSel or widget.detailSel ~= widget.lastDetailSel or ws ~= widget.lastWs
    or v.just ~= widget.lastJust or v.note ~= widget.lastNote or day ~= widget.lastDay or v.error ~= widget.lastErr
    or wm.S.reportCache ~= widget.lastRep or wm.S.detailCache ~= widget.lastDet or widget.detailKey ~= widget.lastDetailKey
  local half = view == "live" and math.floor(os.clock() * 2) or 0
  local homeMoving = cs == "counting" or v.just ~= nil or v.note ~= nil
  local homeLike = view == "home" or view == "counts" or (view == "report" and widget.homeReport == true)
  local periodic = (view == "live" and (now ~= widget.lastInvalidate or half ~= widget.lastHalf))
    or (homeLike and homeMoving and now ~= widget.lastInvalidate)
  if changed or periodic then
    widget.lastCs, widget.lastVer, widget.lastReady, widget.lastView = cs, ver, ready, view
    widget.lastSel, widget.lastDetailSel, widget.lastWs = widget.sel, widget.detailSel, ws
    widget.lastJust, widget.lastNote, widget.lastDay, widget.lastErr = v.just, v.note, day, v.error
    widget.lastRep, widget.lastDet, widget.lastDetailKey = wm.S.reportCache, wm.S.detailCache, widget.detailKey
    widget.lastInvalidate, widget.lastHalf = now, half
    widget.wantPaint = true
    lcd.invalidate()
  end
end

local function paint(widget)
  if not screen then
    local w, h = lcd.getWindowSize()
    lcd.color(lcd.RGB(255, 93, 93))
    lcd.drawText(4, 4, "Wingman failed to load:")
    lcd.drawText(4, 22, string.sub(loadError or "loading", 1, 60))
    return
  end
  local t0 = os.clock()
  perf.markAt = t0
  local w, h = lcd.getWindowSize()
  widget.full = screen.layout(w, h) == "full"   -- only the full-page slot has the Wingman views
  local view = wms.view(widget)
  local asked = widget.wantPaint == true
  widget.wantPaint = nil
  -- the page that shows when the model screen slides in: the counter, the counts page, or
  -- the Report when it is Wingman's home (3.1)
  local homeLike = view == "home" or view == "counts" or (view == "report" and widget.homeReport == true)
  widget.lite = not asked and homeLike and widget.full and widget.lastPaintView == view
    and widget.lastPaintAt ~= nil and t0 >= widget.lastPaintAt and t0 - widget.lastPaintAt < LITE_GAP
    and (widget.liteRun or 0) < LITE_RUN
    and (widget.createdAt == nil or t0 < widget.createdAt or t0 - widget.createdAt >= LITE_BOOT_GRACE)
  if widget.lite then
    widget.liteAt = t0
  elseif widget.liteShown and widget.liteAt and t0 >= widget.liteAt then
    local wait = t0 - widget.liteAt                 -- a lite episode ends: how long the bare page stayed up
    perf.lwN = perf.lwN + 1
    if wait > perf.lwMax then perf.lwMax, perf.lwAsks = wait, widget.liteAsked or 0 end
  end
  widget.lastPaintAt, widget.lastPaintView, widget.liteShown = t0, view, widget.lite
  widget.liteRun = widget.lite and (widget.liteRun or 0) + 1 or 0
  perf.liteFrame = widget.lite        -- section times are collected from full frames only
  if not widget.lite then widget.liteAsked, widget.liteAskedAt = nil, nil end
  wm.S.inPaint = true              -- nothing heavy is built while this is set
  local ok, err
  widget.countsPage = view == "counts"     -- the counter page reached from the Report: bars, no panel
  if view ~= "home" and view ~= "counts" and widget.full then
    ok, err = pcall(wms.paint, widget, w, h, view)
  else
    ok, err = pcall(screen.paint, w, h, core.counter(), core.cfg(), nil, widget)
  end
  wm.S.inPaint = false
  pcall(wm.painted)
  widget.liveFields = nil        -- the form is closed once we paint; stop refreshing its fields
  if not ok then lastError = "paint: " .. tostring(err) end
  if lastError then
    lcd.color(lcd.RGB(255, 93, 93))
    pcall(lcd.font, FONT_XS)
    lcd.drawText(4, h - 16, string.sub("Wingman error " .. lastError, 1, 120))
  end
  pcall(perfPaint, t0, widget.lite)
end

-- Key, wheel and touch handling. Ethos 1.6 gives an event handler the same small
-- instruction budget as a paint (seen on the X20RS 2026-11-23: a wheel turn that
-- rebuilt the history ranges hit "Max instructions count reached"), so the
-- handler only ever reads what wakeup has cached; anything missing is built by
-- the next wakeup's precompute.
local function event(widget, category, value, x, y)
  if not screen then return false end
  wm.S.inPaint = true
  local ok, handled = pcall(wms.event, widget, category, value, x, y)
  wm.S.inPaint = false
  if not ok then lastError = "event: " .. tostring(handled) return false end
  if handled then widget.wantPaint = true lcd.invalidate() end
  return handled == true
end

local function configure(widget)
  if not loadModules() then return end
  pcall(wm.formOpened)
  local ok, err = pcall(config.build, widget)
  if not ok then lastError = "configure: " .. tostring(err) end
end

-- Settings are the model's, shared by every widget on it (core.cfg, wm.cfg).
-- Each widget still saves a copy through Ethos; the newest copy found at
-- power-up wins. Ethos calls write() on every change and at shutdown, so it
-- also flushes any Wingman rows that could not be written yet.
local function read(widget)
  if not loadModules() then return end
  pcall(core.adoptCfg, {
    switch = storage.read("switch"),
    delay = storage.read("delay"),
    onePerCycle = storage.read("onePerCycle"),
    border = storage.read("border"),
    at = storage.read("cfgAt"),
  })
  pcall(wm.adoptStored)
end

local function write(widget)
  if not screen then return end
  local cfg = core.stampCfg()
  storage.write("switch", cfg.switch)
  storage.write("delay", cfg.delay)
  storage.write("onePerCycle", cfg.onePerCycle)
  storage.write("border", cfg.border)
  storage.write("cfgAt", cfg.at)
  pcall(wm.store, cfg.at)
  pcall(wm.commitSensorChanges)
  local ok, err = pcall(config.apply, widget)
  if not ok then lastError = "settings: " .. tostring(err) end
  pcall(wm.flush)
end

local function init()
  system.registerWidget({
    key = "flcnt20",
    name = "Wingman",
    create = create,
    wakeup = wakeup,
    paint = paint,
    event = event,
    configure = configure,
    read = read,
    write = write,
    persistent = true,
    title = false,          -- no Ethos title strip: the widget shows the model name itself
  })
end

-- core, wm, wms and draw are exposed for the test harness only; reading one loads
-- the modules, as a create would.
local HARNESS = { core = true, wm = true, wms = true, draw = true }
return setmetatable({ init = init }, { __index = function(_, k)
  if not HARNESS[k] then return nil end
  loadModules()
  if k == "core" then return core elseif k == "wm" then return wm elseif k == "wms" then return wms end
  return draw
end })
