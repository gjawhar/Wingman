-- Wingman screens: the Report, the Detail, the Live view, the home-screen
-- result mark, and the input handling for all of them (wheel, Enter, Return,
-- touch). Layouts follow mockup/wingman_mockup.html at 784 x 294.
-- Per-widget view state lives in the widget table (view, sel, detailKey ...);
-- the data behind every view comes from wm_host and is shared.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Wingman 4.0.0.
return function(M)

local core, draw, wm, H = M.core, M.draw, M.wm, M.wmh
local scr = {}


local function colour(p, name)
  if name == "green" then return p.acc end
  if name == "yellow" then return p.warn end
  if name == "red" then return p.bad end
  return p.sub
end

local function square(x, y, c)
  draw.rect(x, y, 11, 11, c)        -- through draw: the Report is drawn under the phase strip (4.1)
end

local function button(b, text, p, selected)
  if selected then
    draw.round(b.x, b.y, b.w, b.h, 6, p.acc)
    draw.textCenter(b.x + b.w / 2, b.y + 5, text, p.accInk, "sb")
  else
    lcd.color(p.grid)
    lcd.drawRectangle(b.x, b.y, b.w, b.h)
    draw.textCenter(b.x + b.w / 2, b.y + 5, text, p.text, "s")
  end
end

local function inside(b, x, y) return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h end

-- ---------------------------------------------------------------- home mark

-- The home screen's Flight report button, right edge at xr: the result mark (square
-- and words) with "Flight report" beside it, in one rounded button. Enter or a tap
-- opens the Report; the button carries a 2 px accent frame while the widget has
-- focus, so it is clear Enter will work (Gihad, 2026-11-23: the bare mark did not
-- read as something you could press). Returns the rect for touch, or nil.
local BTN_H = 30
function scr.drawReportButton(xr, y, p, focused)
  local mk = wm.mark()
  if not mk then return nil end
  local label = "Flight report"
  local mw, mh = draw.measure("sb", mk.text)
  local lw = draw.measure("s", label)
  local w = 12 + 11 + 6 + mw + 14 + lw + 12
  local b = { x = math.floor(xr - w), y = y, w = w, h = BTN_H }
  if focused then
    draw.round(b.x, b.y, b.w, b.h, 6, p.acc)
    draw.round(b.x + 2, b.y + 2, b.w - 4, b.h - 4, 4, p.tile)
  else
    draw.round(b.x, b.y, b.w, b.h, 6, p.tile)
  end
  local ty = b.y + math.floor((BTN_H - mh) / 2)
  local x = b.x + 12
  square(x, ty + 4, colour(p, mk.colour))
  draw.text(x + 17, ty, mk.text, p.text, "sb")
  draw.text(x + 17 + mw + 14, ty, label, focused and p.acc or p.sub, "s")
  return b
end

-- ---------------------------------------------------------------- home: last flight

-- With the assistant on, the home page's right half shows the last Wingman flight
-- instead of the flights-per-month bars (Gihad, 2026-11-28: "the bar graphs don't add
-- that much value"). The same rows as the Report, shorter wording, no selection.
-- Two caches: the strings are made in wakeup (scr.preparePanel, once per report and
-- day); the layout is measured in the first paint that needs it (once per strings and
-- slot size). A warm paint only draws cached strings: no format, fit or measure.

local function shortLabel(l)
  l = string.gsub(l, "^Cylinder (%d) max temp$", "Cyl %1 max temp")
  l = string.gsub(l, "^Cylinder max temp$", "Cyl max temp")
  l = string.gsub(l, "^Cylinder spread$", "Cyl spread")
  l = string.gsub(l, "^Ground run%-up RPM$", "Run-up RPM")
  l = string.gsub(l, "^Full%-throttle RPM$", "Full-thr RPM")
  return l
end

scr.shortLabel = shortLabel

local function shortWord(w)
  w = string.gsub(w, "^Learning (%d+) of (%d+)$", "Learning %1/%2")
  return w
end

-- 4.1 (memory, 4f): the counter page's last-flight panel (3.1) is gone. Since 4.0 the
-- full page never shows the counter page (the Report is home, W-10) and the small slots
-- have their own layout (W-21), so nothing drew it; its code was ~10 KB held.
function scr.preparePanel() return nil end
function scr.drawLastFlight() return nil end

-- ---------------------------------------------------------------- report

-- 3.1 (Gihad, 2026-12-14): with Wingman on, the Report is the home page, one font size
-- bigger than before, no hint line, no Back button. 4.6.0 (Gihad, 2026-12-27: "Flights
-- today is much more important than lifetime"; the alarms are on Start): the flights today
-- large, the result, Lifetime small. A problem with the counter or the card takes a line of
-- its own there.
-- Two arrangements, picked by the slot's height:
--   panel (standard layout, ~784 x 294-314): a narrow left panel beside the table;
--   band (Ethos full-screen layout, ~800 x 480): the same facts in a band across the
--     top, so the table gets the whole width and the larger font.
-- Full metric names when they fit, the short ones ("Cyl 1 max temp") when not.
-- Everything is measured once per report and slot size (reportLayout), never in a
-- warm paint.

local PANEL_X, PANEL_W = 14, 136
local BAND_MIN_H = 400            -- this tall or more: the band arrangement
local BAND_H = 64

local function resultSquare(rep, p)
  local sq = nil
  for _, r in ipairs(rep.rows) do
    if r.colour == "red" then sq = p.bad break end
    if r.colour == "yellow" then sq = p.warn end
  end
  if rep.result == "All clear" then sq = p.acc end
  return sq
end

-- The table's font and columns for a width; nil when nothing fits (the caller falls back).
local function fitTable(rep, L, fonts, room)
  for _, f in ipairs(fonts) do
    local bold = ({ l = "lb", std = "b", s = "sb", xs = "xsb" })[f]
    local _, fh = draw.measure(f, "0")
    if fh <= L.pitch or f == fonts[#fonts] then
      for _, short in ipairs({ false, true }) do
        local labels = {}
        for i, r in ipairs(rep.rows) do labels[i] = short and shortLabel(r.label) or r.label end
        local lw, vw, uw, sw = draw.measure(L.headFont, "Metric"), draw.measure(L.headFont, "This flight"),
          draw.measure(L.headFont, "Usual"), draw.measure(L.headFont, "Status")
        for i, r in ipairs(rep.rows) do
          local flagged = r.colour == "yellow" or r.colour == "red"
          local rf = flagged and bold or f
          lw = math.max(lw, draw.measure(rf, labels[i]))
          vw = math.max(vw, draw.measure(rf, r.value))
          uw = math.max(uw, draw.measure(f, r.usual))
          sw = math.max(sw, 17 + draw.measure(rf, shortWord(r.word)))
        end
        local spare = room - lw - vw - uw - sw
        if spare >= 30 or (short and f == fonts[#fonts]) then
          L.font, L.bold, L.fh, L.labels = f, bold, fh, labels
          L.gap = math.max(10, math.min(math.floor(spare / 3), 40))
          L.colLabel = L.tableX
          L.colValue = L.tableX + lw + L.gap
          L.colUsual = L.colValue + vw + L.gap
          L.colStatus = L.colUsual + uw + L.gap
          L.wordW = math.max(10, L.w - 8 - L.colStatus - 17)
          L.labelW = math.max(10, math.min(lw, L.colValue - L.gap - L.tableX))
          return true
        end
      end
    end
  end
  return false
end

local RL = nil
local function reportLayout(rep, w, h)
  if RL and RL.rep == rep and RL.w == w and RL.h == h then return RL end
  local L = { rep = rep, w = w, h = h, rows = {} }
  L.band = h >= BAND_MIN_H and w >= 600
  local n = #rep.rows
  L.headFont = L.band and "s" or "xs"
  local _, headH = draw.measure(L.headFont, "0")
  if L.band then
    L.bandH, L.tableX = BAND_H, 14
    L.headY = L.bandH + 6
    L.top = L.headY + headH + 10
  else
    L.tableX = 166
    L.headY = 4
    L.top = L.headY + headH + 6
  end
  local avail = h - L.top - 2
  L.pitch = n > 0 and math.floor(avail / n) or 26
  local room = w - L.tableX - 8
  local fonts = L.band and { "l", "std", "s" } or { "std", "s", "xs" }
  fitTable(rep, L, fonts, room)
  L.rowH = n > 0 and math.min(L.pitch, L.fh + (L.band and 14 or 10)) or L.pitch
  L.sqOff = math.floor((L.fh - 11) / 2)
  for i, r in ipairs(rep.rows) do
    local flagged = r.colour == "yellow" or r.colour == "red"
    local f = flagged and L.bold or L.font
    L.rows[i] = { y = L.top + (i - 1) * L.rowH, f = f, label = draw.fit(L.labels[i], L.labelW, f),
                  word = draw.fit(shortWord(r.word), L.wordW, f) }
  end
  RL = L
  return L
end

-- The top line's texts and places (4.6.0): the flights today, the result, Lifetime, and a
-- problem in the counter's own words. Made again only when one of them changed, in wakeup;
-- a paint makes them itself only on the frame that finds them changed.
local function topLine(rep, L)
  local now = os.time()
  local v = core.cachedView(now)
  local sc = scr.screen
  local today, life = v.ready and v.today or nil, v.ready and v.lifetime or nil
  local T = L.T
  if T and T.at == now and T.today == today and T.life == life then return T end   -- the status words: once a second
  local kind, text, short
  if sc then
    local ok, k, t, s = pcall(sc.status, v, core.counter(), core.cfg())
    if ok and (k == "bad" or k == "warn") then kind, text, short = k, t, s end
  end
  local warn = type(short) == "string" and short or text
  if T and T.today == today and T.life == life and T.warn == warn then T.at = now return T end
  T = { at = now, today = today, life = life, warn = warn, bad = kind == "bad" }
  T.n = today and tostring(today) or "--"
  T.word = today == 1 and "flight today" or "flights today"
  T.lifeS = "Lifetime " .. (life and tostring(life) or "--")
  T.result = rep.result or ""
  T.learn = rep.empty and rep.learning ~= "" and rep.learning or nil
  if L.band then
    T.wordX = 14 + draw.measure("xxl", T.n) + 10
    T.resX = math.max(T.wordX + draw.measure("std", T.word) + 60, 236)
    T.resF = "lb"
    local resEnd = T.resX + 26 + draw.measure("lb", T.result)
    T.learnX = resEnd + 16
    if T.learn then resEnd = T.learnX + draw.measure("s", T.learn) end
    if warn then T.warnS = draw.fit(warn, L.w - 14 - resEnd - 20, "s") end
  else
    -- the panel is narrow: a smaller font before a word is cut
    T.resF = "b"
    for _, f in ipairs({ "b", "sb", "xsb" }) do
      T.resF = f
      if draw.measure(f, T.result) <= PANEL_W - 17 then break end
    end
    T.result = draw.fit(T.result, PANEL_W - 17, T.resF)
    if warn then T.warnS = draw.fit(warn, PANEL_W, "xs") end
  end
  L.T = T
  return T
end

-- 4.1 (4f): the Report's layout is measured in wakeup, under the phase strip, so the
-- first paint after a flight only draws (the strip took the room the measuring had).
function scr.prepareReport(widget)
  local w, h = widget.winW, widget.winH
  if not (w and h and M.wmph) then return end
  local rep = wm.S.reportCache and wm.report()
  if not rep then return end
  local top = M.wmph.stripLayout(w, h >= 400).h + 8
  local L = reportLayout(rep, w, h - top)
  local was = L.T
  if topLine(rep, L) ~= was and was then widget.wantPaint = true lcd.invalidate() end
end

local function paintReport(widget, w, h, p)
  local rep = wm.report()
  if not rep then
    draw.text(18, 10, "Loading...", p.sub, "s")    -- the history is still loading (a fraction of a second)
    widget.rows, widget.repL = {}, nil
    return
  end
  widget.rows, widget.repEmpty = rep.rows, rep.empty == true
  local n = #rep.rows
  if not widget.sel or widget.sel < 1 or widget.sel > n then widget.sel = 1 end
  local L = reportLayout(rep, w, h)
  widget.repL = L
  local lite = widget.lite == true
  -- the selection shows only while the widget has focus: at rest this is a home page
  local focused = lcd.hasFocus and lcd.hasFocus() or false
  local sel = focused and widget.sel or nil
  for i, r in ipairs(rep.rows) do
    local y = L.rows[i].y
    if sel == i then draw.round(L.tableX - 6, y - 3, w - L.tableX - 2, L.rowH - 1, 4, p.tile) end
    square(L.colStatus, y + L.sqOff, colour(p, r.colour))
  end
  if L.band then draw.rect(12, L.bandH - 4, w - 24, 1, p.grid)
  else draw.rect(L.tableX - 12, 8, 1, h - 16, p.grid) end
  if lite then return end
  local T = topLine(rep, L)
  local sq = resultSquare(rep, p)
  local dayCol = (T.today or 0) > 0 and p.acc or T.today and p.text or p.sub
  local resCol = sq and p.text or p.sub
  local warnCol = T.bad and p.bad or p.warn
  if L.band then
    draw.text(14, 2, T.n, dayCol, "xxl")
    draw.text(T.wordX, 20, T.word, p.text, "std")
    if sq then draw.rect(T.resX, 24, 16, 16, sq) end
    draw.text(T.resX + (sq and 26 or 0), 18, T.result, resCol, "lb")
    if T.learn then draw.text(T.learnX, 24, T.learn, p.sub, "s") end
    draw.textRight(w - 14, T.warnS and 8 or 24, T.lifeS, p.sub, "s")
    if T.warnS then draw.textRight(w - 14, 34, T.warnS, warnCol, "s") end
  else
    draw.text(PANEL_X, 2, T.n, dayCol, "xxl")
    draw.text(PANEL_X, 56, T.word, p.text, "s")
    if sq then square(PANEL_X, 108, sq) end
    draw.text(PANEL_X + (sq and 17 or 0), T.resF == "b" and 100 or 104, T.result, resCol, T.resF)
    if T.learn then draw.text(PANEL_X, 128, T.learn, p.sub, "s", PANEL_W) end
    if T.warnS then draw.text(PANEL_X, h - 48, T.warnS, warnCol, "xs") end
    draw.text(PANEL_X, h - 26, T.lifeS, p.sub, "s", PANEL_W)
  end
  -- table
  if n == 0 then
    -- no sensors chosen (W-22): the counter keeps counting; say where to pick them
    draw.text(L.tableX, L.top + 6, "No sensors chosen", p.text, L.band and "l" or "std")
    draw.text(L.tableX, L.top + (L.band and 44 or 36), "Pick them in the widget's settings", p.sub, L.band and "std" or "s", w - L.tableX - 12)
    return
  end
  draw.text(L.colLabel, L.headY, "Metric", p.sub, L.headFont)
  draw.text(L.colValue, L.headY, "This flight", p.sub, L.headFont)
  draw.text(L.colUsual, L.headY, "Usual", p.sub, L.headFont)
  draw.text(L.colStatus, L.headY, "Status", p.sub, L.headFont)
  for i, r in ipairs(rep.rows) do
    local R = L.rows[i]
    local grey = r.colour == "grey"
    draw.text(L.colLabel, R.y, R.label, p.text, R.f)
    draw.text(L.colValue, R.y, r.value, grey and p.sub or p.text, R.f)
    draw.text(L.colUsual, R.y, r.usual, p.sub, L.font)
    draw.text(L.colStatus + 17, R.y, R.word, grey and p.sub or p.text, R.f)
  end
end

-- ---------------------------------------------------------------- detail

-- The Detail is its own file, wm_detail.lua (4.1.1): loaded when a reading is opened and
-- let go when the Detail is left (~22 KB the rest of the time). These shims keep the
-- callers unchanged; until the file is in, nothing is planned and paint says Loading.
scr.colour, scr.button, scr.inside = colour, button, inside
wm.preparePlot = function(d) if M.wmdet then M.wmdet.preparePlot(d) end end
function scr.plotPixels(widget) return M.wmdet ~= nil and M.wmdet.plotPixels(widget) end
local function paintDetail(widget, w, h, p)
  if M.wmdet then return M.wmdet.paint(widget, w, h, p) end
  draw.text(18, 10, "Loading...", p.sub, "s")
end

-- ---------------------------------------------------------------- smaller slots (W-21)

-- The smaller slots' screen is its own file, wm_small.lua (4.2.0, memory): loaded by the
-- first wakeup of a widget in a smaller slot and kept; a full-page widget never loads it.
scr.square, scr.shortLabel, scr.shortWord = square, shortLabel, shortWord
scr.resultSquare = resultSquare
function scr.paintSmall(widget, w, h)
  if M.wmsmall then return M.wmsmall.paint(widget, w, h) end
  draw.begin()
  local p = draw.palette()
  draw.rect(0, 0, w, h, p.bg)
  draw.text(10, 8, "Loading...", p.sub, "s")
end

-- ---------------------------------------------------------------- entry

function scr.view(widget)
  if widget.full == false then widget.homeReport = false return "home" end   -- smaller slots: scr.paintSmall
  -- 4.1 (W-25, Gihad 2026-12-23): the full page follows the flight by phase. The live
  -- screen and its switch are gone (W-03, W-23); Start and Flight are (4.2.0: no Warm-up)
  -- wm_phase's screens, and the Report phase is the 4.0 Report under the phase strip
  -- (W-30), with its detail pages as before.
  widget.homeReport = true
  local v = widget.view or "home"
  local ph = M.wmph
  -- a reading's page closes at takeoff and does not open in the air: it would hide the Flight
  -- screen, and it reads files (nothing loads in flight)
  if v == "detail" then
    if not (ph and ph.phase() == "flight") then return v end
    v, widget.view = "home", "home"
  end
  local shown = ph and ph.shown(widget) or "report"
  if shown ~= "report" then
    if v ~= "home" then widget.view = "home" end
    return shown
  end
  if v == "home" or v == "counts" then return "report" end
  return v
end

local PHASE_VIEW = { start = true, flight = true }
scr.PHASE_VIEW = PHASE_VIEW

-- Called from main's paint for the non-home views.
function scr.paint(widget, w, h, view)
  draw.begin()
  local p = draw.palette()
  if PHASE_VIEW[view] then
    M.wmph.paint(widget, w, h, view)
    return
  end
  draw.rect(0, 0, w, h, p.bg)
  if view == "report" and M.wmph then
    -- W-30: the Report under the phase strip; the Report's own coordinates start below it
    local L = M.wmph.stripLayout(w, h >= 400)
    local top = L.h + 8
    widget.repTop = top
    -- a frame that measures the Report's layout (a new size, before wakeup could) leaves
    -- the strip to the repaint that follows at once: measuring and the strip together
    -- pass paint's 10k (4f)
    local rep = wm.S.reportCache and wm.report()
    local measuring = rep and not (RL and RL.rep == rep and RL.w == w and RL.h == h - top)
    draw.originY(top)
    local ok, err = pcall(paintReport, widget, w, h - top, p)
    draw.originY(0)
    if not ok then error(err, 0) end
    if measuring then widget.stripOwed = true widget.stripH, widget.stripX, widget.stripW = top, L.x, L.cw
    else M.wmph.strip(widget, w, h >= 400, p, "report", widget.lite == true) end
  elseif view == "detail" then paintDetail(widget, w, h, p)
  else paintReport(widget, w, h, p) end
end

local function openDetail(widget, key)
  widget.detailKey = key
  widget.view = "detail"
end

-- Returns true when the event was used.
function scr.event(widget, category, value, x, y)
  if widget.full == false then return false end
  local view = scr.view(widget)
  local isTouch = category == EVT_TOUCH and value == TOUCH_END
  local isKey = category == EVT_KEY
  local enter = isKey and value == KEY_ENTER_BREAK
  local back = isKey and (value == KEY_EXIT_BREAK or value == KEY_RTN_BREAK)
  local right = isKey and value == KEY_ROTARY_RIGHT
  local left = isKey and value == KEY_ROTARY_LEFT
  -- 4.1: a tap on the phase strip shows that phase for 10 s (W-25.6); on a phase screen a
  -- tap elsewhere does nothing (those screens have no buttons)
  if PHASE_VIEW[view] or view == "report" then
    if isTouch and M.wmph and M.wmph.stripTap(widget, x, y) then return true end
  end
  if PHASE_VIEW[view] then return isTouch end
  if view == "report" and isTouch and y and widget.repTop then y = y - widget.repTop end   -- the Report's own coordinates
  if view == "home" then
    if not wm.cfg().on or not wm.report() then return false end
    local b = widget.reportBtn
    local hit = isTouch and b and x and y and x >= b.x - 4 and x < b.x + b.w + 4 and y >= b.y - 4 and y < b.y + b.h + 4
    local lf = widget.lastFlightRect                -- the last-flight panel opens the Report too
    if isTouch and not hit and lf and x and y and inside(lf, x, y) then hit = true end
    if enter or (isTouch and hit) then
      widget.view, widget.sel = "report", 1
      return true
    end
    return false
  end
  if view == "report" then
    local n = widget.rows and #widget.rows or 0
    local L = widget.repL
    if not L then return isTouch end              -- still loading
    -- the Report is the home page: Return is Ethos's (it leaves the widget)
    if back then widget.view, widget.sel = "home", 1 return false end
    -- the wheel moves through the rows only and wraps (W-13: the mini counter is not a stop);
    -- before the first flight there is nothing behind a row to open
    if n == 0 then return (right or left or enter or isTouch) and true or false end
    if not widget.sel or widget.sel > n then widget.sel = 1 end
    if right then widget.sel = (widget.sel or 1) % n + 1 return true end
    if left then widget.sel = ((widget.sel or 1) - 2) % n + 1 return true end
    if enter then
      if not widget.repEmpty then openDetail(widget, widget.rows[widget.sel or 1].key) end
      return true
    end
    if isTouch and x and y then
      if widget.repEmpty then return true end
      for i = 1, n do
        local ry = L.rows[i].y - 3
        if x >= L.tableX - 8 and y >= ry and y < ry + L.rowH then widget.sel = i openDetail(widget, widget.rows[i].key) return true end
      end
      return true
    end
    return false
  end
  if view == "detail" then
    -- Back is the only button (4.6.0: no "Next change"; tap another row on the Report)
    if back or enter or (isTouch and widget.dBack and inside(widget.dBack, x, y)) then widget.view = "report" return true end
    return (right or left or isTouch) and true or false
  end
  return false
end

M.wms = scr
end
