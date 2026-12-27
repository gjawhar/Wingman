-- wm_widget.lua: Wingman's widget callbacks (the template main.lua calls them).
--
-- Wingman 4.0.0 is Wingman 3.1.0 lifted onto the family template: the counter, its
-- screens and its settings are this repo's counter modules (cnt_core, ui_draw,
-- cnt_screen, cnt_config); the assistant is the 3.1.0 wm_* modules, loaded lazily under
-- pcall so a fault in one of them leaves the plain counter running with the reason on
-- the status line. This file holds what 3.1.0's main.lua did: the two ticks, the
-- repaint rules (lite slide frames, repaint only on a change, the perf row in diag.csv)
-- and the key, wheel and touch handling.
return function(M)
  local core, draw, screen, config = M.core, M.draw, M.screen, M.config
  local wm, wms                      -- the assistant, loaded by loadAssistant()
  local lastError, loggedError, lastErrorAt = nil, nil, nil

  -- The assistant's modules failed to load (a bad copy, a firmware without an API):
  -- stand-ins keep the counter page running and say why on the status line.
  local function nullAssistant(reason)
    local noop = function() end
    local cfg = { on = false, sensors = {} }
    local a = setmetatable({ S = {}, cfg = function() return cfg end, report = function() return nil end,
                             mark = function() return nil end, liveOn = function() return false end,
                             state = function() return "off" end, reportState = function() return "none" end,
                             status = function() return "bad", "Wingman failed to load: " .. string.sub(reason, 1, 50), "Wingman failed" end },
                           { __index = function() return noop end })
    local as = { view = function() return "home" end, event = function() return false end,
                 paint = noop, drawReportButton = function() return nil end }
    return a, as
  end

  local perfMark                     -- defined below; hooked into screen at load

  -- What the assistant adds to the counter's screens and settings (N3: M.hooks, see
  -- cnt_screen / cnt_config). The stand-in assistant adds its status line only.
  local function setHooks(a, as, real)
    M.hooks = {
      status = a.status,
      mark = a.mark,
      headerButton = as.drawReportButton,
      -- the last flight takes the chart's place with Wingman on (Gihad, 2026-11-28)
      panel = function(widget, x, y, w, h, p, lite)
        local c = a.cfg()
        if c and c.on then return as.drawLastFlight(x, y, w, h, p, lite) end
        return nil
      end,
    }
    -- 4.6.0: the status line in the words of the settings page ("Count a flight when")
    screen.words = { noSwitch = "Pick the switch that counts a flight in settings", noSwitchShort = "Count switch not set",
                     counted = "Counted - counts again after ignition off", trigger = "Count switch" }
    core.oneAlways = true              -- one count, then the ignition goes off (wm_host) or the radio does
  end

  local function loadAssistant()
    if wm then return end
    local okA, errA = pcall(function()
      for _, f in ipairs({ "wm_flight.lua", "wm_history.lua", "wm_host.lua", "wm_screens.lua", "wm_phase.lua" }) do
        if not M.need(f) then error(f .. " did not load") end
      end
      M.wm.init()
    end)
    if okA then
      wm, wms = M.wm, M.wms
    else
      wm, wms = nullAssistant(tostring(errA))
      lastError = "assistant load: " .. tostring(errA)
      pcall(core.diag, "wm_loaderr", tostring(errA))   -- the counter keeps running without it
    end
    setHooks(wm, wms, okA)
    wms.screen = screen                      -- the Report's count tile shares the counter's status words
    screen.mark = perfMark
  end
  M.loadAssistant = loadAssistant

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

  local function counterTick()
    core.init()
    core.service()
    core.checkModel()
    core.poll()
    core.view(os.time())             -- the counter's view is built here, never in paint
  end

  -- A lazy file is let go (4.1.1): its table and its loaded mark are dropped, so the next
  -- M.need reads it again. Not while another widget used it within the last second.
  -- RULE (build): nothing is let go or loaded again in flight. Only views used on the
  -- ground (Settings, the Detail) use these files; keep it that way.
  local busyAt = nil
  local function dropLazy(file, slot, nowc)
    if not M[slot] then return end
    local key = string.gsub(file, "%.lua$", "")
    if slot == "wmdet" and busyAt and nowc >= busyAt and nowc - busyAt < 1 then return end
    if slot == "wmdet" then pcall(M.wmdet.unload) end
    M[slot] = nil
    if M.loaded then M.loaded[key] = nil end
    pcall(core.diag, "wm_unload", key)
  end

  local function assistantTick(widget)
    local nowc = os.clock()
    wm.wakeup(nowc)
    -- 4.1: the phase moves on once per tick, whichever widget ticks first (W-25)
    if M.wmph and M.wmph.P.tickAt ~= nowc then
      M.wmph.P.tickAt = nowc
      M.wmph.tick(os.time())
    end
    if M.wmset then M.wmset.refreshLive(widget, os.clock()) end   -- live values beside the sensor rows
    local wasView = widget.curView
    widget.curView = wms.view(widget)
    -- leaving the Detail forgets the flight's timeline (Gihad, 2026-12-22: ~20 KB held, ~40 KB
    -- at peak); the Detail's plot stays cached, and an uncached one reads the file again in slices
    if wasView == "detail" and widget.curView ~= "detail" then wm.dropTrace() end
    -- 4.1.1: the Detail and Settings files are held only while they are in use (each
    -- 10-20 KB). One widget showing them keeps them; any widget that leaves lets
    -- them go only when no other one shows them (the view is per widget).
    if widget.curView == "detail" then busyAt = nowc end
    dropLazy("wm_detail", "wmdet", nowc)
    if M.wmset and not wm.S.formOpen then dropLazy("wm_settings", "wmset", nowc) end
    -- 4.2.0: the smaller slots' screen, loaded on first use and kept (never in flight
    -- again: it stays once loaded)
    -- not in the air: a smaller slot first shown in flight waits for the landing (build
    -- rule: nothing is loaded in flight); it shows "Loading..." until then
    local inAir = M.wmph and M.wmph.phase() == "flight"
    if widget.full == false and not M.wmsmall and not M.smallTried and not inAir then
      M.smallTried = true                            -- one try: a file that won't load isn't retried
      local ok, err = pcall(M.need, "wm_small.lua")
      if not ok or not M.wmsmall then pcall(core.diag, "wm_loaderr", "wm_small.lua " .. tostring(err)) end
      widget.wantPaint = true
    end
    if widget.curView == "detail" and not M.wmdet then
      -- loaded before the Detail is built (its plot is planned by this file); the compile
      -- runs in C, its top level is a few hundred instructions. A file that won't load
      -- goes back to the Report.
      local ok, err = pcall(M.need, "wm_detail.lua")
      if not ok or not M.wmdet then
        pcall(core.diag, "wm_loaderr", "wm_detail.lua " .. tostring(err))
        widget.view, widget.curView = "report", "report"
      end
    end
    -- the Detail's pixels, a tick after its plot was built (each is a few k; 4f)
    local pixels = widget.curView == "detail" and wms.plotPixels and wms.plotPixels(widget)
    -- a phase screen keeps the Report ready behind it, as the live screen did (a tap on the
    -- strip shows it at once)
    if widget.stripOwed then                         -- the strip a measuring frame left out
      widget.stripOwed = nil
      widget.wantPaint = true
      lcd.invalidate()
    end
    local repBefore = wm.S.reportCache
    if not pixels then wm.precompute((wms.PHASE_VIEW and wms.PHASE_VIEW[widget.curView]) and "home" or widget.curView, widget.detailKey) end
    -- the Report's layout, a tick after its rows were built (each is a few k; 4f)
    if widget.curView == "report" and wms.prepareReport and wm.S.reportCache == repBefore
       and wm.S.lastTick ~= nowc and not wm.S.ld and not wm.S.justClosed then pcall(wms.prepareReport, widget) end
    -- the other planes' figures under the graph, a file slice at a time (4.6.0): after the
    -- page's own timeline and plot, never with another file's slice or in flight
    if widget.curView == "detail" and M.wmdet and not pixels and not inAir and not wm.S.ld and not wm.S.orphans then
      local othersTurn = wm.S.lastTick ~= nowc or widget.othersWaited
      widget.othersWaited = not othersTurn
      if othersTurn and wm.S.reportCache == repBefore then
        local ok, err = pcall(M.wmdet.othersTick, widget)
        if not ok then pcall(core.diag, "wm_othererr", tostring(err)) M.wmdet.othersFailed() end
      end
    end
    if widget.curView == "home" and wm.cfg().on then wms.preparePanel() end   -- the last-flight panel's strings
    if M.wmph and widget.curView == "report" and widget.winW then M.wmph.stripLayout(widget.winW, (widget.winH or 0) >= 400) end
    -- the phase screen's readings, on a tick the tracker did not sample and no history
    -- slice ran (each is a few k; 4f)
    -- a page left on "Loading..." for half a second is prepared on a sampling tick too: with
    -- wakeups far apart every tick samples, and it would wait for ever (tester, 4.2.1)
    local phaseView = M.wmph and wms.PHASE_VIEW and wms.PHASE_VIEW[widget.curView]
    local waited = phaseView and widget.waitAt and nowc - widget.waitAt or nil
    if phaseView then M.wmph.here(widget, nowc) end
    if phaseView and not wm.S.ld and wm.S.loadedAt ~= nowc and (wm.S.lastTick ~= nowc or (waited and (waited < 0 or waited > 0.5))) then
      M.wmph.prepare(widget, os.clock())
    elseif phaseView and M.wmph.late(widget, os.clock()) then wm.S.pageLate = true end
    -- a page showing "Loading..." asks for its repaint itself, until the real screen is drawn:
    -- another page's last paint can take the shared screen back without anything changing.
    -- Ten times a second, then once a second after 2 s (a history that won't load).
    if waited then
      local gap = (waited >= 0 and waited < 2) and 0.1 or 1
      if not widget.waitAsked or nowc < widget.waitAsked or nowc - widget.waitAsked >= gap then
        widget.waitAsked, widget.wantPaint = nowc, true
        lcd.invalidate()
      end
    elseif widget.waitAt then widget.waitAt = nil end   -- another view now
    -- a flight just closed sends every widget to the Report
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
  -- A frame this widget asked for itself (a state change, a key, this very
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

  -- Repaint at once on a state change; twice a second on the Live view; once a second
  -- on the home view only while something there moves (the countdown, a pill). An idle
  -- home page (10k instructions, 250 lcd calls) is otherwise left alone.
  local function invalidateTick(widget, now)
    local view = widget.curView or wms.view(widget)
    local v = core.cachedView(now)
    local day = core.today(now)
    local cs, ver, ready, ws = core.counter().state, core.S.version, core.ready(), wm.state()
    local changed = cs ~= widget.lastCs or ver ~= widget.lastVer or ready ~= widget.lastReady or view ~= widget.lastView
      or widget.sel ~= widget.lastSel
      or ws ~= widget.lastWs
      or v.just ~= widget.lastJust or v.note ~= widget.lastNote or day ~= widget.lastDay or v.error ~= widget.lastErr
      or wm.S.reportCache ~= widget.lastRep or wm.S.detailCache ~= widget.lastDet or widget.detailKey ~= widget.lastDetailKey
    -- 4.1: a phase screen repaints when its readings change (prepared five times a second)
    local phaseView = wms.PHASE_VIEW and wms.PHASE_VIEW[view]
    local pv = (phaseView and M.wmph) and M.wmph.version() or 0
    if pv ~= widget.lastPv then changed = true widget.lastPv = pv end
    local half = 0
    local homeMoving = cs == "counting" or v.just ~= nil or v.note ~= nil
    local homeLike = view == "home" or (view == "report" and widget.homeReport == true)
    local periodic = homeLike and homeMoving and now ~= widget.lastInvalidate
    if changed or periodic then
      widget.lastCs, widget.lastVer, widget.lastReady, widget.lastView = cs, ver, ready, view
      widget.lastSel, widget.lastWs = widget.sel, ws
      widget.lastJust, widget.lastNote, widget.lastDay, widget.lastErr = v.just, v.note, day, v.error
      widget.lastRep, widget.lastDet, widget.lastDetailKey = wm.S.reportCache, wm.S.detailCache, widget.detailKey
      widget.lastInvalidate, widget.lastHalf = now, half
      widget.wantPaint = true
      lcd.invalidate()
    end
  end

  M.widget = {}
  local W = M.widget

  -- No core.init here: it binds the model and reads its whole log, ~97k instructions on
  -- a 1,000-flight log (QA, 26.2.1 simulator: 3.1.0 hit the create limit there). The
  -- first wakeup does it (counterTick); until then paint shows "Loading...".
  -- The assistant's modules load on the first wakeup (or paint, settings) instead, so
  -- create stays a module load (rule 4b) and a fault there never stops the counter.
  function W.create(widget)
    widget.pending, widget.lastInvalidate, widget.lastState = {}, 0, nil
    widget.view, widget.sel, widget.wantSeen, widget.createdAt = "home", 1, 0, os.clock()
    return widget
  end

  function W.wakeup(widget)
    if core.S.bootAt == nil then
      -- power-up: the counter finds its model this tick and the assistant starts on the
      -- next, so the two never share a tick (rule 4e)
      local ok, err = pcall(counterTick)
      if not ok then lastError = "wakeup: " .. tostring(err) end
      return
    end
    loadAssistant()
    local t0 = os.clock()
    perf.markAt, perf.liteFrame = t0, false
    if perf.lastWake and t0 >= perf.lastWake and t0 - perf.lastWake > perf.gapMax then perf.gapMax = t0 - perf.lastWake end
    perf.lastWake = t0
    -- the counter and the assistant are wrapped separately: a fault in one half
    -- must not stop the other from running every tick
    local ok, err = pcall(counterTick)
    if not ok then lastError = "wakeup: " .. tostring(err) end
    if ok and widget.applyLater and core.ready() then
      widget.applyLater = nil
      ok, err = pcall(config.apply, widget)
      if not ok then lastError = "settings: " .. tostring(err) end
      pcall(core.view, os.time())        -- paint reads the cached view: rebuild it now
    end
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

  function W.paint(widget)
    loadAssistant()
    local t0 = os.clock()
    perf.markAt = t0
    local w, h = lcd.getWindowSize()
    widget.winW, widget.winH = w, h                 -- wakeup prepares size-bound work (the Detail's pixels)
    widget.full = screen.layout(w, h) == "full"   -- only the full-page slot has the Wingman views
    local view = wms.view(widget)
    local asked = widget.wantPaint == true
    widget.wantPaint = nil
    -- the page that shows when the model screen slides in: the counter, the counts page, or
    -- the Report when it is Wingman's home (3.1)
    local homeLike = view == "home" or (view == "report" and widget.homeReport == true)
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
    if widget.full then
      ok, err = pcall(wms.paint, widget, w, h, view)
    elseif wms.paintSmall then
      ok, err = pcall(wms.paintSmall, widget, w, h)     -- 4.0: result + mini counter (W-21)
    else
      ok, err = pcall(screen.paint, w, h, core.counter(), core.cfg(), nil, widget)   -- the stand-in assistant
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
  function W.event(widget, category, value, x, y)
    if not wm then return false end
    wm.S.inPaint = true
    local ok, handled = pcall(wms.event, widget, category, value, x, y)
    wm.S.inPaint = false
    if not ok then lastError = "event: " .. tostring(handled) return false end
    if handled then widget.wantPaint = true lcd.invalidate() end
    return handled == true
  end

  function W.configure(widget)
    loadAssistant()
    pcall(wm.formOpened)
    local ok, err = pcall(config.build, widget)
    if not ok then lastError = "configure: " .. tostring(err) end
  end

  -- "one count per power cycle" and "border" have no row since 4.6.0: read and written in
  -- place all the same (positional storage), and used by nothing here.
  -- Settings are the model's, shared by every widget on it (core.cfg, wm.cfg).
  -- Each widget still saves a copy through Ethos; the newest copy found at
  -- power-up wins. Ethos calls write() on every change and at shutdown, so it
  -- also flushes any Wingman rows that could not be written yet.
  function W.read(widget)
    loadAssistant()
    -- storage.read is positional (BEST_PRACTICES 2): one statement per read, in exactly
    -- W.write's order, never inside a table constructor (its order is not guaranteed)
    local sw = storage.read("switch")
    local delay = storage.read("delay")
    local one = storage.read("onePerCycle")
    local border = storage.read("border")
    local at = storage.read("cfgAt")
    pcall(core.adoptCfg, { switch = sw, delay = delay, onePerCycle = one, border = border, at = at })
    pcall(wm.adoptStored)
  end

  function W.write(widget)
    loadAssistant()
    local cfg = core.stampCfg()
    storage.write("switch", cfg.switch)
    storage.write("delay", cfg.delay)
    storage.write("onePerCycle", cfg.onePerCycle)
    storage.write("border", cfg.border)
    storage.write("cfgAt", cfg.at)
    pcall(wm.store, cfg.at)
    pcall(wm.commitSensorChanges)
    -- delete and flights before act on the log: before the first wakeup has read
    -- it they wait for one that has (W.wakeup), so nothing picked is dropped
    if core.ready() then
      local ok, err = pcall(config.apply, widget)
      if not ok then lastError = "settings: " .. tostring(err) end
    else
      widget.applyLater = true
    end
    pcall(wm.flush)
  end
end
