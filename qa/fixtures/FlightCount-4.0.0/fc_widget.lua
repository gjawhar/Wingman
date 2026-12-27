-- fc_widget.lua: Flight Count's widget callbacks (the template main.lua calls them).
--
-- Flight Count 4.0.0 is Flight Counter 2.0.1 lifted onto the family codebase: the
-- counter, its screens and its settings are the shared modules (cnt_core, ui_draw,
-- cnt_screen, cnt_config, the same code Wingman 3.1.0 runs with its assistant off).
-- This file holds what Flight Counter 2's main.lua did, plus the field-tested
-- repaint rules Wingman's main.lua added on top (lite slide frames, repaint only on a
-- change, the perf row in diag.csv). No key or touch handling: Flight Counter 2 had none.
return function(M)
  local core, screen, config = M.core, M.screen, M.config

  -- ------------------------------------------------------------ timing probe
  -- os.clock() has 1 ms resolution on Ethos. Paint only adds to the counters; the
  -- "perf" diag row is written from wakeup a minute after power-up, then every ten.
  local perf = { pn = 0, ps = 0, pm = 0, wn = 0, ws = 0, wm = 0, sec = nil, secN = 0, secMax = 0, at = nil,
                 sect = {}, markAt = nil, ln = 0, ls = 0, rows = 0,
                 lwN = 0, lwMax = 0, lwAsks = 0, lastWake = nil, gapMax = 0 }
  local PERF_FIRST_SEC, PERF_SEC = 60, 600
  local SECTIONS = { "hdr", "tiles", "status", "chart", "cnt", "inv" }

  local function perfMark(name)
    local t = os.clock()
    if perf.markAt and t >= perf.markAt and not perf.liteFrame then perf.sect[name] = (perf.sect[name] or 0) + (t - perf.markAt) end
    perf.markAt = t
  end
  screen.mark = perfMark

  local function perfPaint(t0, lite)
    local dt = os.clock() - t0
    if dt < 0 or dt > 5 then return end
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
        local n = (k == "cnt" or k == "inv") and perf.wn or (perf.pn - perf.ln)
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

  -- ------------------------------------------------------------ lite slide frames
  -- While a page slides in or out Ethos repaints the widget on every frame; a full
  -- page costs ~83 ms on the X20RS. Paints closer together than LITE_GAP that this
  -- widget did not ask for can only be slide frames, so they skip the chart's text
  -- and the status line; a quarter second after the last one wakeup asks for one
  -- full repaint (Wingman 3.0, field-tested 2026-11-25).
  local LITE_GAP, LITE_RETRIES, LITE_RUN, LITE_BOOT_GRACE = 0.25, 4, 8, 15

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

  -- Repaint at once on a state change, and once a second only while something on the
  -- page moves (the countdown, a pill). An idle page is otherwise left alone.
  local function invalidateTick(widget, now)
    local v = core.cachedView(now)
    local day = core.today(now)
    local cs, ver, ready = core.counter().state, core.S.version, core.ready()
    local changed = cs ~= widget.lastCs or ver ~= widget.lastVer or ready ~= widget.lastReady
      or v.just ~= widget.lastJust or v.note ~= widget.lastNote or day ~= widget.lastDay or v.error ~= widget.lastErr
      or v.pending ~= widget.lastPending
    local moving = cs == "counting" or v.just ~= nil or v.note ~= nil
    if changed or (moving and now ~= widget.lastInvalidate) then
      widget.lastCs, widget.lastVer, widget.lastReady = cs, ver, ready
      widget.lastJust, widget.lastNote, widget.lastDay, widget.lastErr = v.just, v.note, day, v.error
      widget.lastPending, widget.lastInvalidate = v.pending, now
      widget.wantPaint = true
      lcd.invalidate()
    end
  end

  local function counterTick()
    core.init()
    core.service()
    core.checkModel()
    core.poll()
    core.view(os.time())             -- the view is built here, never in paint
  end

  -- Wingman 3.x shares FlightCountData but keeps its own copy of models.csv: on a model
  -- neither app knows yet, Flight Count lets Wingman add the record (cnt_core bind).
  local WINGMAN_MAIN = { "/scripts/Wingman/main.lua", "SCRIPTS:/Wingman/main.lua" }
  local wingmanSeen = nil
  core.yieldNewModel = function()
    if wingmanSeen == nil then
      wingmanSeen = false
      for _, p in ipairs(WINGMAN_MAIN) do
        if core.exists(p) then wingmanSeen = true break end
      end
    end
    return wingmanSeen
  end

  M.widget = {}
  local W = M.widget

  -- No core.init here: it binds the model and reads its whole log, ~94k instructions on
  -- a 1,000-flight log, and Ethos 26.2 aborted an over-budget create without pcall
  -- catching it (Nice Flight; BEST_PRACTICES: create under 3k whatever the data). The
  -- first wakeup does it (counterTick); until then paint shows "Loading...".
  function W.create(widget)
    widget.pending, widget.createdAt = {}, os.clock()
    return widget
  end

  function W.wakeup(widget)
    widget.pending = widget.pending or {}
    local t0 = os.clock()
    perf.markAt, perf.liteFrame = t0, false
    if perf.lastWake and t0 >= perf.lastWake and t0 - perf.lastWake > perf.gapMax then perf.gapMax = t0 - perf.lastWake end
    perf.lastWake = t0
    local ok, err = pcall(counterTick)
    if ok and widget.applyLater and core.ready() then
      widget.applyLater = nil
      ok, err = pcall(config.apply, widget)
      pcall(core.view, os.time())        -- paint reads the cached view: rebuild it now
    end
    perfMark("cnt")
    local now = os.time()
    pcall(invalidateTick, widget, now)
    pcall(liteTick, widget)
    perfMark("inv")
    pcall(perfWakeup, t0, now)
    if not ok then error(err, 0) end
  end

  function W.paint(widget)
    local t0 = os.clock()
    perf.markAt = t0
    local w, h = lcd.getWindowSize()
    local full = screen.layout(w, h) == "full"
    local asked = widget.wantPaint == true
    widget.wantPaint = nil
    widget.lite = not asked and full
      and widget.lastPaintAt ~= nil and t0 >= widget.lastPaintAt and t0 - widget.lastPaintAt < LITE_GAP
      and (widget.liteRun or 0) < LITE_RUN
      and (widget.createdAt == nil or t0 < widget.createdAt or t0 - widget.createdAt >= LITE_BOOT_GRACE)
    if widget.lite then
      widget.liteAt = t0
    elseif widget.liteShown and widget.liteAt and t0 >= widget.liteAt then
      local wait = t0 - widget.liteAt
      perf.lwN = perf.lwN + 1
      if wait > perf.lwMax then perf.lwMax, perf.lwAsks = wait, widget.liteAsked or 0 end
    end
    widget.lastPaintAt, widget.liteShown = t0, widget.lite
    widget.liteRun = widget.lite and (widget.liteRun or 0) + 1 or 0
    perf.liteFrame = widget.lite
    if not widget.lite then widget.liteAsked, widget.liteAskedAt = nil, nil end
    screen.paint(w, h, core.counter(), core.cfg(), nil, widget)
    pcall(perfPaint, t0, widget.lite)
  end

  -- Nothing heavy in configure or write: Ethos opens configure the moment a widget is
  -- added, maybe before the first wakeup (BEST_PRACTICES 8). Before the log is read the
  -- page shows the counter settings without the data rows (config.build checks v.ready).
  function W.configure(widget)
    widget.pending = widget.pending or {}
    config.build(widget)
  end

  -- Settings are the model's, shared by every Flight Count widget on it (core.cfg).
  -- Each widget still saves a copy through Ethos; the newest copy found at power-up wins.
  function W.read(widget)
    core.adoptCfg({
      switch = storage.read("switch"),
      delay = storage.read("delay"),
      onePerCycle = storage.read("onePerCycle"),
      border = storage.read("border"),
      at = storage.read("cfgAt"),
    })
  end

  function W.write(widget)
    widget.pending = widget.pending or {}
    local cfg = core.stampCfg()
    storage.write("switch", cfg.switch)
    storage.write("delay", cfg.delay)
    storage.write("onePerCycle", cfg.onePerCycle)
    storage.write("border", cfg.border)
    storage.write("cfgAt", cfg.at)
    -- undo, erase and flights before act on the log: before it is read they wait for
    -- the first wakeup that has it (W.wakeup), so nothing picked is dropped
    if core.ready() then config.apply(widget) else widget.applyLater = true end
  end
end
