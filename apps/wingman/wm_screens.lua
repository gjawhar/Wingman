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
  lcd.color(c)
  lcd.drawFilledRectangle(math.floor(x), math.floor(y), 11, 11)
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

local function clockText(ts)
  ts = math.floor(ts or 0)
  local h = tonumber(os.date("%H", ts))
  local m = os.date("%M", ts)
  local suffix = h >= 12 and "PM" or "AM"
  h = h % 12
  if h == 0 then h = 12 end
  return h .. ":" .. m .. " " .. suffix
end

local function minutes(sec)
  sec = math.floor((sec or 0) + 0.5)
  return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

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

local prep, layout = nil, nil

-- Wakeup: the panel's strings for the current report. Returns them, or nil (no flight).
function scr.preparePanel()
  local rep = wm.report()
  if not rep then prep = nil return nil end
  local today = os.date("%Y-%m-%d", os.time())
  if prep and prep.rep == rep and prep.today == today then return prep end
  local ts = rep.ts and math.floor(rep.ts) or nil
  local when = ""
  if ts then
    local d = os.date("%Y-%m-%d", ts)
    if d == today then when = "Today "
    else when = tonumber(string.sub(d, 6, 7)) .. "/" .. tonumber(string.sub(d, 9, 10)) .. " " end
    when = when .. clockText(ts)
  end
  if rep.dur and rep.dur > 0 then when = when .. " - " .. minutes(rep.dur) end
  if not rep.complete then when = when .. " - incomplete" end
  local rows = {}
  for i, r in ipairs(rep.rows) do
    rows[i] = { label = shortLabel(r.label), value = r.value, usual = r.usual, word = shortWord(r.word), colour = r.colour }
  end
  prep = { rep = rep, today = today, title = "LAST FLIGHT" .. (rep.number and (" " .. tostring(rep.number)) or ""),
           when = when, rows = rows }
  return prep
end

-- Paint: column positions and row pitch for these strings in a w x h slot.
local function buildLayout(pr, w, h)
  local L = { prep = pr, w = w, h = h, rows = {} }
  local _, xsH = draw.measure("xs", "0")
  local _, sH = draw.measure("s", "0")
  L.headH = xsH
  L.top = xsH * 2 + 7
  local n = #pr.rows
  local avail = h - L.top
  -- the Report's font when every row fits, else the small one
  L.font = (n == 0 or n * (sH + 1) <= avail) and "s" or "xs"
  local fh = (L.font == "s") and sH or xsH
  L.rowH = (n > 0) and math.max(fh + 1, math.min(fh + 6, math.floor(avail / n))) or fh + 6
  L.sqOff = math.floor((fh - 11) / 2)
  local lw, vw, uw = 0, draw.measure("xs", "Flight"), draw.measure("xs", "Usual")
  for _, r in ipairs(pr.rows) do
    lw = math.max(lw, draw.measure(L.font, r.label))
    vw = math.max(vw, draw.measure(L.font, r.value))
    uw = math.max(uw, draw.measure("xs", r.usual))         -- the usual range is the quieter column
  end
  lw = math.min(lw, math.floor(w * 0.34))
  L.colValue = lw + 10
  L.colUsual = L.colValue + vw + 12
  L.colStatus = L.colUsual + uw + 12
  local wordW = math.max(10, w - L.colStatus - 17)
  -- rows come out at the font's own height; the usual range (smaller font) sits on the same baseline
  L.usualOff = math.max(0, fh - xsH - 1)
  for i, r in ipairs(pr.rows) do
    -- draw.fit returns the string itself when it fits (one cached measure); cut only on a squeeze
    L.rows[i] = { y = L.top + (i - 1) * L.rowH, label = draw.fit(r.label, lw, L.font), word = draw.fit(r.word, wordW, L.font) }
  end
  return L
end

-- Draws the panel in x, y, w, h; returns its rect (a tap opens the Report), or nil
-- when there is no Wingman flight to show (the caller then draws the bars).
-- lite: a frame of a page slide (main.lua): the status squares only, no text.
function scr.drawLastFlight(x, y, w, h, p, lite)
  local pr = prep
  if not pr or pr.rep ~= wm.report() then return nil end   -- not prepared yet: the bars, for one frame
  local L = layout
  if not L or L.prep ~= pr or L.w ~= w or L.h ~= h then
    if lite then return { x = x, y = y, w = w, h = h } end   -- a slide frame never measures
    L = buildLayout(pr, w, h)
    layout = L
  end
  local rows = pr.rows
  for i, r in ipairs(rows) do square(x + L.colStatus, y + L.rows[i].y + L.sqOff, colour(p, r.colour)) end
  if lite then return { x = x, y = y, w = w, h = h } end
  draw.text(x, y, pr.title, p.sub, "xs")
  draw.textRight(x + w, y, pr.when, p.sub, "xs")
  local hy = y + L.headH + 3
  draw.text(x + L.colValue, hy, "Flight", p.sub)
  draw.text(x + L.colUsual, hy, "Usual", p.sub)
  draw.text(x + L.colStatus, hy, "Status", p.sub)
  for i, r in ipairs(rows) do draw.text(x + L.colUsual, y + L.rows[i].y + L.usualOff, r.usual, p.sub) end
  draw.rect(x, y + L.top - 4, w, 1, p.grid)
  -- the rows' font once, then column by column
  draw.font(L.font)
  for i in ipairs(rows) do draw.text(x, y + L.rows[i].y, L.rows[i].label, p.text) end
  for i, r in ipairs(rows) do
    local col = (r.colour == "yellow" and p.warn) or (r.colour == "red" and p.bad) or (r.colour == "grey" and p.sub) or p.text
    draw.text(x + L.colValue, y + L.rows[i].y, r.value, col)
  end
  for i, r in ipairs(rows) do draw.text(x + L.colStatus + 17, y + L.rows[i].y, L.rows[i].word, r.colour == "grey" and p.sub or p.text) end
  return { x = x, y = y, w = w, h = h }
end

-- ---------------------------------------------------------------- report

-- 3.1 (Gihad, 2026-12-14): with Wingman on, the Report is the home page, one font size
-- bigger than before, no hint line, no Back button. A count tile (Today, Lifetime)
-- opens the counter page with the month and year and the chart.
-- Two arrangements, picked by the slot's height:
--   panel (standard layout, ~784 x 294-314): a narrow left panel (flight, result, time,
--     limits, the count tile) beside the table;
--   band (Ethos full-screen layout, ~800 x 480): the panel's facts in a band across the
--     top, so the table gets the whole width and the larger font.
-- Full metric names when they fit, the short ones ("Cyl 1 max temp") when not.
-- Everything is measured once per report and slot size (reportLayout), never in a
-- warm paint.

local PANEL_X, PANEL_W = 14, 136
local TILE_H = 96
local BAND_MIN_H = 400            -- this tall or more: the band arrangement
local BAND_TILE_W, BAND_TILE_H = 164, 74

local function durText(sec)
  sec = math.floor((sec or 0) + 0.5)
  if sec < 60 then return sec .. " s" end
  if sec >= 3600 then return math.floor(sec / 3600) .. " h " .. math.floor(sec % 3600 / 60) .. " min" end
  return math.floor(sec / 60) .. " min " .. (sec % 60) .. " s"
end

-- "Landed 4:31 PM" and "6 min 37 s" (Gihad, 2026-12-14: "4:31 PM - 6:37" read as two clock
-- times). Another day puts the date on the second line.
local function whenLines(rep, now)
  local ts = rep.ts and math.floor(rep.ts) or nil
  if not ts then return "", durText(rep.dur) end
  local d = os.date("%Y-%m-%d", ts)
  local dur = durText(rep.dur)
  if d ~= os.date("%Y-%m-%d", now) then
    dur = tonumber(string.sub(d, 6, 7)) .. "/" .. tonumber(string.sub(d, 9, 10)) .. ", " .. dur
  end
  return "Landed " .. clockText(ts), dur
end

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
    -- the band: Flight / number | result | landed + duration | limits | count tile
    local _, xsH = draw.measure("xs", "0")
    local numW, numH = draw.measure("xxl", tostring(rep.number or "--"))
    L.bandH = math.max(8 + xsH + 4 + numH + 14, 8 + BAND_TILE_H + 12)
    L.tableX = 14
    L.numY = 8 + xsH + 4
    L.resX = 14 + numW + 18
    local _, bH = draw.measure("b", "0")
    L.resY = L.numY + math.floor((numH - bH) / 2)
    L.resSq = L.resY + math.floor((bH - 11) / 2)
    L.resF = "b"
    local x = L.resX + 17 + draw.measure("b", rep.result or "") + 24
    L.tile = { x = w - 12 - BAND_TILE_W, y = 8, w = BAND_TILE_W, h = BAND_TILE_H }
    local l1, l2 = whenLines(rep, os.time())
    if rep.empty then l1, l2 = rep.landed, rep.learning end
    local lim = string.format("%d%s limit", math.floor((rep.tempLimit or 0) + 0.5), rep.tempC and "°C" or "°F")
      .. ((rep.limitTemp or rep.limitVolt) and " reached" or "")
    for _, f in ipairs({ "std", "s" }) do
      local ww = math.max(draw.measure(f, l1), draw.measure(f, l2))
      local lw = draw.measure(f, lim)
      if x + ww + 24 + lw <= L.tile.x - 10 or f == "s" then
        L.infoF, L.whenX, L.limX = f, x, x + ww + 24
        break
      end
    end
    local _, iH = draw.measure(L.infoF, "0")
    L.whenY1 = math.max(8, math.floor((L.bandH - 4 - iH - 6 - iH) / 2))
    L.whenY2 = L.whenY1 + iH + 6
    L.headY = L.bandH + 6
    L.top = L.headY + headH + 10
  else
    L.tableX = 166
    L.headY = 4
    L.top = L.headY + headH + 6
    L.tile = { x = PANEL_X - 4, y = h - TILE_H - 6, w = PANEL_W + 4, h = TILE_H }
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

local function focusFrame(b, p, on)
  if on then
    draw.round(b.x, b.y, b.w, b.h, 8, p.acc)
    draw.round(b.x + 2, b.y + 2, b.w - 4, b.h - 4, 6, p.tile)
  else
    draw.round(b.x, b.y, b.w, b.h, 8, p.tile)
  end
end

-- The mini counter (W-13): Today and Lifetime, with the counter's own status on the
-- last line in its short form (3.1.0: "Flight count >"). It opens nothing.
-- wide: the band's tile, the two counts side by side.
local function countTile(b, p, selected, lite, wide)
  focusFrame(b, p, selected)
  if lite then return end
  local v = core.cachedView(os.time())
  local sc = scr.screen
  local x, xr = b.x + 12, b.x + b.w - 12
  local todayCol = sc and sc.todayColor(v, p) or p.text
  local today = v.ready and tostring(v.today or 0) or "--"
  local life = v.ready and tostring(v.lifetime or 0) or "--"
  if wide then
    local x2 = b.x + math.floor(b.w * 0.4)
    draw.label(x, b.y + 8, "Today", p)
    draw.text(x, b.y + 24, today, todayCol, "lb")
    draw.label(x2, b.y + 8, "Lifetime", p)
    draw.text(x2, b.y + 24, life, p.text, "lb")
  else
    draw.label(x, b.y + 12, "Today", p)
    draw.textRight(xr, b.y + 4, today, todayCol, "lb")
    draw.label(x, b.y + 44, "Lifetime", p)
    draw.textRight(xr, b.y + 36, life, p.text, "lb")
  end
  local kind, text, extra = nil, nil, nil
  if sc then
    local ok, k, t, e = pcall(sc.status, v, core.counter(), core.cfg())
    if ok then kind, text, extra = k, t, e end
  end
  local line = (type(extra) == "string" and extra) or text or ""
  local col = p.sub
  if kind == "counting" then line, col = text, p.warn
  elseif kind == "just" then col = p.acc
  elseif kind == "bad" then col = p.bad
  elseif kind == "warn" then col = p.warn
  elseif kind == "note" then line, col = text, p.text end
  draw.text(x, b.y + b.h - 22, line, col, "xs", b.w - 24)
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
  countTile(L.tile, p, false, lite, L.band)
  if L.band then draw.rect(12, L.bandH - 4, w - 24, 1, p.grid)
  else draw.rect(L.tableX - 12, 8, 1, h - 16, p.grid) end
  if lite then return end
  local sq = resultSquare(rep, p)
  local l1, l2
  if rep.empty then l1, l2 = rep.landed, rep.learning else l1, l2 = whenLines(rep, os.time()) end
  local deg = rep.tempC and "°C" or "°F"
  local tl = string.format("%d%s", math.floor(rep.tempLimit + 0.5), deg) .. (rep.limitTemp and " reached" or "")
  local vl = string.format("%.1f V", rep.voltLimit) .. (rep.limitVolt and " reached" or "")
  if L.band then
    draw.text(14, 8, "Flight", p.sub, "xs")
    draw.number(14, L.numY, rep.number, { "xxl", "xl" }, L.resX - 30, p.text, true)
    if sq then square(L.resX, L.resSq, sq) draw.text(L.resX + 17, L.resY, rep.result, p.text, L.resF)
    else draw.text(L.resX, L.resY, rep.result, p.sub, L.resF) end
    local c1 = p.text
    if l1 == "" then l1, l2, c1 = l2, "", p.sub end
    draw.text(L.whenX, L.whenY1, l1, c1, L.infoF)
    draw.text(L.whenX, L.whenY2, l2, p.sub, L.infoF)
    draw.text(L.limX, L.whenY1, tl .. (rep.limitTemp and "" or " limit"), rep.limitTemp and p.bad or p.text, L.infoF)
    draw.text(L.limX, L.whenY2, vl .. (rep.limitVolt and "" or " limit"), rep.limitVolt and p.bad or p.text, L.infoF)
  else
    draw.text(PANEL_X, 6, "Flight", p.sub, "xs")
    draw.number(PANEL_X, 20, rep.number, { "xl", "lb" }, PANEL_W, p.text, true)
    if sq then square(PANEL_X, 66, sq) draw.text(PANEL_X + 17, 62, rep.result, p.text, "sb", PANEL_W - 17)
    else draw.text(PANEL_X, 62, rep.result, p.sub, "sb", PANEL_W) end
    local c1 = p.text
    if l1 == "" then l1, l2, c1 = l2, "", p.sub end   -- no landed line yet: the next one moves up
    draw.text(PANEL_X, 88, l1, c1, "s", PANEL_W)
    draw.text(PANEL_X, 107, l2, p.sub, "s", PANEL_W)
    draw.text(PANEL_X, 134, "Limits", p.sub, "xs")
    draw.text(PANEL_X, 150, tl, rep.limitTemp and p.bad or p.text, "s", PANEL_W)
    draw.text(PANEL_X, 170, vl, rep.limitVolt and p.bad or p.text, "s", PANEL_W)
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

local function trendNote(d)
  local tr = d.trend or {}
  if #tr < 4 or not d.range then return nil end
  local prev = {}
  for i = #tr - 3, #tr - 1 do prev[#prev + 1] = tr[i].value end
  local inside = 0
  for _, v in ipairs(prev) do if v >= d.range.lo and v <= d.range.hi then inside = inside + 1 end end
  if inside == 3 then return "First flight outside the usual range." end
  local up = d.raw and d.raw > d.range.hi
  local steady = true
  for i = 2, #prev do
    if up and prev[i] < prev[i - 1] then steady = false end
    if not up and prev[i] > prev[i - 1] then steady = false end
  end
  if steady then return "Moving this way for 3 flights." end
  return "In and out over the last 3 flights."
end

-- A bar's value label: the number only (the header and the range label carry the unit).
local function barLabel(k, v)
  local t = wm.fmtValue(k, v)
  t = string.gsub(t, " V$", "") t = string.gsub(t, " dB$", "") t = string.gsub(t, "%%$", "") t = string.gsub(t, "°$", "")
  return t
end

-- The bottom note in one line, or split at a space into two when it would be cut
-- (design, 4c: the run-up hint). Worked out once per Detail and width, not per paint.
local function noteLines(d, note, nw)
  local c = d.noteSplit
  if c and c.w == nw and c.note == note then return c[1], c[2] end
  local l1, l2 = note, nil
  if draw.measure("s", note) > nw then
    local cut = nil
    for i = #note, 1, -1 do
      if string.sub(note, i, i) == " " and draw.measure("s", string.sub(note, 1, i - 1)) <= nw then cut = i break end
    end
    if cut then l1, l2 = string.sub(note, 1, cut - 1), string.sub(note, cut + 1) end
  end
  d.noteSplit = { w = nw, note = note, l1, l2 }
  return l1, l2
end

-- The Detail (W-14, redrawn for 4.0, mockup section 8): this flight's timeline across
-- the full width, then the last flights as bars of their real values against the usual
-- range (green lines), this flight's bar in its status colour.
-- The Detail's plot area: shared by paint and the wakeup that turns the plot into pixels.
local function plotBox(w, h)
  local full = h >= 400
  local R = 92                                 -- right gutter for the range labels
  return 18, full and 48 or 36, w - 36 - R, full and 150 or 82
end

local function paintDetail(widget, w, h, p)
  local full = h >= 400
  local yb = h - (full and 42 or 32)
  widget.dNext = { x = w - 252, y = yb, w = 120, h = 28 }
  widget.dBack = { x = w - 118, y = yb, w = 104, h = 28 }
  local d = widget.detailKey and wm.detail(widget.detailKey)
  if not d then
    draw.text(18, 10, widget.detailKey and "Loading..." or "Nothing to show", p.sub, "s")
    button(widget.dBack, "Back", p, true)
    return
  end
  local flagged = d.colour == "yellow" or d.colour == "red"
  local head = d.label .. ", flight " .. tostring(d.number) .. ": " .. d.value
  if d.range then head = head .. ", usual " .. d.usual end
  -- the numbers are the point of the title: a smaller font before it is cut (design);
  -- measured once per size and kept on the cached detail, like the label widths
  local tf = d.titleFont
  if not tf or tf.w ~= w or tf.h ~= h then
    local font = "sb"
    if full then
      for _, fn in ipairs({ "l", "std", "sb" }) do
        font = fn
        if draw.measure(fn, head) <= w - 160 then break end
      end
    end
    tf = { w = w, h = h, font = font }
    d.titleFont = tf
  end
  draw.text(18, full and 10 or 8, head, p.text, tf.font, w - 160)
  if d.changeIndex > 0 and d.changeCount > 0 then
    draw.textRight(w - 14, full and 14 or 10, "Change " .. d.changeIndex .. " of " .. d.changeCount, p.sub, "xs")
  end
  -- 1. timeline: everything was worked out in wakeup (scr.preparePlot); this only draws
  local px, py, pw, ph = plotBox(w, h)
  local plot = d.plot
  if plot then
    if plot.band then
      local yTop = py + ph - plot.band[2] * ph
      local yBot = py + ph - plot.band[1] * ph
      draw.rect(px, yTop, pw, math.max(2, yBot - yTop), p.tile)
      draw.text(px + pw + 12, yTop - 2, d.usual, p.sub, "xs")
      draw.text(px + pw + 12, yTop + 14, "Usual range", p.sub, "xs")
    end
    if plot.limitF then
      local ly = py + ph - plot.limitF * ph
      draw.dotted(px, ly, px + pw, ly, p.grid)
      draw.text(px + pw + 12, ly - 7, "Limit", p.sub, "xs")
    end
    -- "Takeoff" under its line; an end label it would run into is left out (4c, design)
    local showStart, showEnd = true, true
    if plot.takeoffF then
      local cx = px + plot.takeoffF * pw
      draw.dotted(cx, py, cx, py + ph, p.grid)
      draw.textCenter(cx, py + ph + 6, "Takeoff", p.sub, "xs")
      local lw = d.labelW
      if not lw then
        lw = { draw.measure("xs", "Takeoff"), draw.measure("xs", "Engine start"), draw.measure("xs", "Ignition off") }
        d.labelW = lw
      end
      showStart = cx - lw[1] / 2 > px + lw[2] + 8
      showEnd = cx + lw[1] / 2 < px + pw - lw[3] - 8
    end
    draw.rect(px, py + ph, pw, 1, p.grid)
    -- pixels worked out in wakeup for this size (scr.plotPixels); until then the line waits a tick
    if plot.pxW == w and plot.pxH == h then
      local X, Y, out = plot.X, plot.Y, plot.out
      local warn, ink = colour(p, d.colour), p.text
      local drawLine, setColor = lcd.drawLine, lcd.color
      local lx, ly = X[1], Y[1]
      local hotNow = nil
      for i = 2, plot.n do
        local x, y = X[i], Y[i]
        local hot = flagged and out[i]
        if hot ~= hotNow then setColor(hot and warn or ink) hotNow = hot end
        drawLine(lx, ly, x, y)
        if hot then drawLine(lx, ly + 1, x, y + 1) end
        lx, ly = x, y
      end
    end
    if showStart then draw.text(px, py + ph + 6, "Engine start", p.sub, "xs") end
    if showEnd then draw.textRight(px + pw, py + ph + 6, "Ignition off", p.sub, "xs") end
  else
    draw.rect(px, py + ph, pw, 1, p.grid)
    draw.text(px, py + math.floor(ph / 2) - 8, "No timeline kept for this flight", p.sub, "s")
  end
  -- 2. last flights: each bar is that flight's value; green lines = usual range
  local tr = d.trend or {}
  local n = #tr
  if n > 0 then
    local ty = py + ph + (full and 34 or 26)
    draw.text(18, ty, "Last " .. n .. " flights", p.sub, "xs")     -- copy D10
    local by, bh = ty + (full and 40 or 18), full and 136 or 62
    local rng = d.range
    local lo, hi = tr[1].value, tr[1].value
    for i = 2, n do local v = tr[i].value if v < lo then lo = v end if v > hi then hi = v end end
    if rng then lo = math.min(lo, rng.lo) hi = math.max(hi, rng.hi) end
    local pad = (hi - lo) * 0.25
    if pad <= 0 then pad = 1 end
    lo, hi = lo - pad, hi + pad * 0.6
    local function Y(v) return by + bh - (v - lo) / (hi - lo) * bh end
    local g0, g1
    if rng then
      g0, g1 = math.floor(Y(rng.hi) + 0.5), math.floor(Y(rng.lo) + 0.5)
      draw.rect(px, g0, pw, math.max(2, g1 - g0), p.tile)
    end
    draw.rect(px, by + bh, pw, 1, p.grid)
    local slot = pw / n
    local barW = math.min(full and 34 or 22, math.floor(slot * 0.6))
    for i = 1, n do
      local t, last = tr[i], i == n
      local mine = last and t.this              -- this flight's bar (no value = no bar of its own)
      local x = math.floor(px + (i - 1) * slot + (slot - barW) / 2 + 0.5)
      local y = math.floor(Y(t.value) + 0.5)
      draw.rect(x, y, barW, math.max(1, by + bh - y), mine and colour(p, d.colour) or p.bar)
      local cx = x + barW / 2
      if full or last then
        draw.textCenter(cx, by - 18, barLabel(d.key, t.value), mine and p.text or p.sub, mine and "xsb" or "xs")
      end
      if (full or i == 1 or last) and t.num then
        draw.textCenter(cx, by + bh + 4, tostring(t.num), p.sub, "xs")
      end
    end
    if rng then
      -- the usual range edges in green, over the bars, so they read as the normal lines
      draw.rect(px, g0, pw, 2, p.acc)
      draw.rect(px, g1 - 1, pw, 2, p.acc)
      draw.text(px + pw + 12, g0 - 4, d.usual, p.acc, "xsb")
      draw.text(px + pw + 12, g0 + 12, "Usual range", p.sub, "xs")
    end
  elseif d.noBars then
    -- where the bars would be: one line, at the "Last N flights" size, no range lines (design)
    local ty = py + ph + (full and 34 or 26)
    local by, bh = ty + (full and 40 or 18), full and 136 or 62
    draw.text(px, math.floor(ty + (by + bh - ty) / 2) - (full and 13 or 9), d.noBars, p.sub, full and "std" or "s", w - 36)
  end
  -- 3. note and buttons
  local note = d.hint or (flagged and trendNote(d)) or (d.colour == "green" and d.raw and d.range and d.raw >= d.range.lo and d.raw <= d.range.hi
    and "Within the usual range.") or nil   -- copy D11 (only when the number really is inside)
  local hasNext = d.changeCount > 1 and d.changeIndex > 0
  if note then
    local nw = (hasNext and widget.dNext.x or widget.dBack.x) - 30
    local ink = (flagged or d.hint) and p.text or p.sub
    local l1, l2 = noteLines(d, note, nw)
    if l2 then
      local y1 = full and (yb - 4) or (yb - 12)     -- clear of the bars' flight numbers (design)
      draw.text(18, y1, l1, ink, "s", nw)
      draw.text(18, y1 + 20, l2, ink, "s", nw)
    else
      draw.text(18, yb + 4, l1, ink, "s", nw)
    end
  end
  if not widget.detailSel then widget.detailSel = hasNext and 1 or 2 end
  if not hasNext then widget.detailSel = 2 end
  if hasNext then button(widget.dNext, "Next change", p, widget.detailSel == 1) end
  button(widget.dBack, "Back", p, widget.detailSel == 2)
end

-- ---------------------------------------------------------------- live

local function liveTile(x, y, w, h, label, value, sub, p, valueColour)
  draw.round(x, y, w, h, 8, p.tile)
  draw.label(x + 16, y + 12, label, p)
  if value == nil then
    draw.text(x + 16, y + 38, "--", p.sub, "xxl")
  else
    draw.number(x + 16, y + 38, value, { "xxl", "xl" }, w - 32, valueColour or p.text, true)
  end
  if sub then draw.text(x + 16, y + 100, sub, p.sub, "s", w - 32) end
end

local function paintLive(widget, w, h, p)
  local lv = wm.live() or {}
  local cyl = wm.cylinders()
  local has = wm.has()
  local tC = wm.tempIsCelsius()
  local deg = tC and "°C" or "°"
  local tl = string.format("Alarm limit %d%s", math.floor(wm.tempLimit() + 0.5), deg)
  local function tval(v) return v and string.format("%d%s", math.floor(v + 0.5), deg) or nil end
  local tw = 369
  -- 4.0 (Gihad 2026-12-21, card): a cylinder over its alarm limit reads red, as
  -- the voltage tile already does (3.1.0 left it white)
  local lim = wm.tempLimit()
  local function tcol(v) return (v and v > lim) and p.bad or nil end   -- the alarm's own test
  liveTile(18, 12, tw, 130, cyl == 1 and "Cylinder" or "Cylinder 1", has.t1 and tval(lv.t1) or nil, tl, p, has.t1 and tcol(lv.t1))
  if cyl == 2 then liveTile(397, 12, tw, 130, "Cylinder 2", has.t2 and tval(lv.t2) or nil, tl, p, has.t2 and tcol(lv.t2)) end
  -- RPM tile with the usual full-throttle value beside it
  draw.round(18, 152, tw, 130, 8, p.tile)
  draw.label(34, 164, "RPM", p)
  local rpm = has.rpm and lv.rpm or nil
  if rpm == nil then draw.text(34, 190, "--", p.sub, "xxl")
  else draw.number(34, 190, wm.fmtValue("ftRpm", rpm), { "xxl", "xl" }, 170, p.text, true) end
  -- A ground screen: only the run-up baseline belongs here (Gihad, 2026-11-17).
  local runRng, runWord = wm.usual("runup")
  draw.text(214, 196, "Usual run-up", p.sub, "s")
  if runRng then
    draw.text(214, 218, wm.fmtRange("runup", runRng), p.text, "std")
  elseif runWord and string.sub(runWord, 1, 8) == "Learning" then
    draw.text(214, 218, runWord, p.sub, "std")
  else
    draw.text(214, 218, "Learning", p.sub, "std")
  end
  local v = has.volt and lv.volt or nil
  local vc = p.text
  if v then
    if v >= 7.6 then vc = p.acc elseif v >= 7.4 then vc = p.warn else vc = p.bad end
  end
  liveTile(397, 152, tw, 130, "Voltage", v and string.format("%.1f V", v) or nil,
    string.format("Alarm limit %.1f V", wm.voltLimit()), p, vc)
end

-- ---------------------------------------------------------------- the detail's plot, prepared in wakeup

-- Metrics whose usual range is in the same unit as the timeline, so the band and the
-- out-of-range colouring make sense. Sag is a difference (the plot shows volts),
-- the RPM metrics are full-throttle figures (the plot shows every RPM, idle included).
local BANDABLE = { t1max = true, t2max = true, spread = true, vfr24 = true, vfr9 = true, rssi24 = true, rssi9 = true }
local PLOT_SEGMENTS = 150

-- Turns d.pt/d.pv (times, values) into at most PLOT_SEGMENTS + 1 normalised points (0..1 in both
-- axes) plus the band, limit and takeoff positions, so a paint is one plain
-- drawLine loop well inside the 1.6 radio's budget. Called from wm.buildDetail.
function scr.preparePlot(d)
  local T, V, np = d.pt or {}, d.pv or {}, d.np or 0
  d.pointCount = np
  d.pt, d.pv = nil, nil                -- the plot is all the Detail keeps
  if np < 2 then d.plot = nil return end
  local rng = BANDABLE[d.key] and d.range or nil
  local lo, hi = V[1], V[1]
  for i = 2, np do
    local v = V[i]
    if v < lo then lo = v elseif v > hi then hi = v end
  end
  if rng then lo = math.min(lo, rng.lo) hi = math.max(hi, rng.hi) end
  if hi - lo < 1 then hi = lo + 1 end
  local pad = (hi - lo) * 0.1
  lo, hi = lo - pad, hi + pad
  local t0, t1 = T[1], T[np]
  if t1 - t0 < 1 then t1 = t0 + 1 end
  local span, vspan = t1 - t0, hi - lo
  local step = math.max(1, math.ceil((np - 1) / PLOT_SEGMENTS))
  local fx, fy, out, n = {}, {}, {}, 0
  local rlo, rhi = rng and rng.lo, rng and rng.hi
  local i = 1
  while true do
    local v = V[i]
    n = n + 1
    fx[n] = (T[i] - t0) / span
    fy[n] = (v - lo) / vspan
    out[n] = rng ~= nil and (v > rhi or v < rlo)
    if i == np then break end
    i = i + step
    if i > np then i = np end
  end
  local plot = { n = n, fx = fx, fy = fy, out = out }
  if rng then plot.band = { (rng.lo - lo) / vspan, (rng.hi - lo) / vspan } end
  if d.limit and d.limit > lo and d.limit < hi then plot.limitF = (d.limit - lo) / vspan end
  if d.counted then
    local f = (d.counted - t0) / span
    if f > 0 and f < 1 then plot.takeoffF = f end
  end
  d.plot = plot
end
wm.preparePlot = scr.preparePlot

-- Wakeup: the open Detail's plot as screen pixels for the widget's size, so its paint is
-- one drawLine loop over ready numbers (4f: the sums were ~2.5k of an 11k paint). True when
-- it did the work this tick, so the caller leaves the rest of the tick's heavy work alone.
function scr.plotPixels(widget)
  local w, h = widget.winW, widget.winH
  local cache = wm.S.detailCache
  local d = w and widget.detailKey and cache and cache[widget.detailKey]
  local plot = d and d.plot
  if not plot or (plot.pxW == w and plot.pxH == h) then return false end
  local px, py, pw, ph = plotBox(w, h)
  local fx, fy, X, Y, floor = plot.fx, plot.fy, {}, {}, math.floor
  for i = 1, plot.n do
    X[i] = floor(px + fx[i] * pw)
    Y[i] = floor(py + ph - fy[i] * ph)
  end
  plot.X, plot.Y, plot.pxW, plot.pxH = X, Y, w, h
  lcd.invalidate()
  return true
end

-- ---------------------------------------------------------------- smaller slots (W-21)

-- The flagged rows of a report, red first (built once per report, never per paint).
local flaggedFor, flaggedList = nil, nil
local function flaggedRows(rep)
  if flaggedFor == rep then return flaggedList end
  local reds, yellows = {}, {}
  for _, r in ipairs(rep.rows) do
    if r.colour == "red" then reds[#reds + 1] = r elseif r.colour == "yellow" then yellows[#yellows + 1] = r end
  end
  for _, r in ipairs(yellows) do reds[#reds + 1] = r end
  flaggedFor, flaggedList = rep, reds
  return reds
end

local function statusColour(kind, p)
  if kind == "counting" or kind == "warn" then return p.warn end
  if kind == "just" then return p.acc end
  if kind == "bad" then return p.bad end
  return p.sub
end

-- Today | Lifetime side by side: the mini counter of the smaller slots.
local function miniCounts(x, y, w, v, f, p)
  local half = math.floor(w / 2)
  local sc = scr.screen
  draw.label(x, y, "Today", p)
  draw.label(x + half, y, "Lifetime", p)
  draw.number(x, y + 16, v.ready and v.today or nil, { f, "b" }, half - 8, sc and sc.todayColor(v, p) or p.text)
  draw.number(x + half, y + 16, v.ready and v.lifetime or nil, { f, "b" }, w - half, p.text)
end

local function counterStatus(v)
  local sc = scr.screen
  if not sc then return nil end
  local ok, kind, text, extra = pcall(sc.status, v, core.counter(), core.cfg())
  if not ok then return nil end
  return kind, (type(extra) == "string" and extra) or text or "", extra
end

-- 784x132 and 388x132: the latest flight's result first, then the mini counter (3.1.0
-- showed only the counter here); smaller cells: Today and Lifetime only.
function scr.paintSmall(widget, w, h)
  draw.begin()
  local p = draw.palette()
  draw.rect(0, 0, w, h, p.bg)
  local now = os.time()
  local v = core.cachedView(now)
  local kind, line, extra = counterStatus(v)
  local layoutName = scr.screen and scr.screen.layout(w, h) or "small"
  local rep = wm.report()
  if layoutName == "wide" or layoutName == "half" then
    local number = rep and rep.number
    local result = rep and rep.result or "Loading..."
    local sq = rep and resultSquare(rep, p) or nil
    local l1, l2 = "", ""
    if rep and rep.empty then l1, l2 = rep.landed, rep.learning elseif rep then l1, l2 = whenLines(rep, now) end
    local fl = rep and flaggedRows(rep) or {}
    if layoutName == "wide" then
      draw.round(8, 8, 300, h - 16, 8, p.tile)
      draw.text(20, 16, "Flight " .. (number and tostring(number) or "--"), p.sub, "xs")
      if sq then square(20, 46, sq) draw.text(37, 40, result, p.text, "b", 260)
      else draw.text(20, 40, result, p.sub, "b", 276) end
      local c1 = p.text
      if l1 == "" then l1, l2, c1 = l2, "", p.sub end
      draw.text(20, 76, l1, c1, "s", 276)
      draw.text(20, 96, l2, p.sub, "s", 276)
      local x, y = 324, 12
      if #fl == 0 and rep then
        local msg = (rep.empty and "Readings show after a flight") or (#rep.rows == 0 and "Pick them in settings")   -- copy H34 small slots
          or "All clear"                                -- copy H35
        draw.text(x, y + 4, msg, p.sub, "s", w - 184 - x - 8)
      end
      for i = 1, math.min(3, #fl) do
        local r, yy = fl[i], y + (i - 1) * 36
        square(x, yy + 7, colour(p, r.colour))
        draw.text(x + 17, yy, shortLabel(r.label), p.text, "sb", 150)
        draw.text(x + 172, yy, shortWord(r.word), p.text, "sb", 100)
        draw.text(x + 17, yy + 18, r.value .. ", usual " .. wm.fmtRange(r.key, r.range, " to "), p.sub, "xs", 250)   -- copy H36
      end
      draw.rect(w - 184, 10, 1, h - 20, p.grid)
      miniCounts(w - 170, 12, 160, v, "lb", p)
      if line then draw.text(w - 170, h - 30, line, statusColour(kind, p), "xs", 160) end
      if kind == "counting" then draw.bar(w - 170, h - 10, 160, 4, extra, p.warn, p.tile) end
    else
      local tall = h >= 200                       -- X18 standard slot, about 472x260 (design, 21 Dec)
      local div = tall and (w - 150) or 238
      draw.text(10, 4, "Flight " .. (number and tostring(number) or "--"), p.sub, "xs")
      if sq then square(10, 30, sq) draw.text(27, 24, result, p.text, "b", div - 38)
      else draw.text(10, 24, result, p.sub, "b", div - 28) end
      if tall then
        -- the flagged readings under the result, as many as fit, as in the 784x132 layout
        local y, room = 60, h - 40
        for i = 1, #fl do
          if y + 36 > room then break end
          local r = fl[i]
          square(10, y + 7, colour(p, r.colour))
          draw.text(27, y, shortLabel(r.label), p.text, "sb", div - 140)
          draw.text(div - 110, y, shortWord(r.word), p.text, "sb", 100)
          draw.text(27, y + 18, r.value .. ", usual " .. wm.fmtRange(r.key, r.range, " to "), p.sub, "xs", div - 40)
          y = y + 36
        end
        if #fl == 0 then
          local msg = rep and ((rep.empty and "Readings show after a flight") or (#rep.rows == 0 and "Pick them in settings")
            or "All clear") or l1                       -- copy H34/H35
          draw.text(10, 60, msg, p.sub, "s", div - 20)
        end
      elseif fl[1] then draw.text(10, 56, shortLabel(fl[1].label) .. ": " .. shortWord(fl[1].word), p.text, "s", 220)
      else draw.text(10, 56, l1, p.sub, "s", 220) end
      draw.rect(div, 8, 1, h - 16, p.grid)
      miniCounts(div + 12, 6, w - div - 20, v, "lb", p)
      if line then draw.text(10, h - 26, line, statusColour(kind, p), "s", w - 20) end
      if kind == "counting" then draw.bar(6, h - 6, w - 12, 4, extra, p.warn, p.tile) end
    end
  else
    miniCounts(10, 8, w - 20, v, "xl", p)
    if kind == "counting" then draw.bar(6, h - 6, w - 12, 4, extra, p.warn, p.tile) end
  end
  if core.cfg().border then
    lcd.color(p.grid)
    lcd.drawRectangle(0, 0, w, h)
  end
end

-- ---------------------------------------------------------------- entry

function scr.view(widget)
  if widget.full == false then widget.homeReport = false return "home" end   -- smaller slots: scr.paintSmall
  if widget.view == "compare" then return "compare" end   -- W-24, opened from settings; over the live switch too
  -- The live switch (W-23, Gihad 2026-12-21): before a flight it shows the live screen;
  -- after the flight, until the next engine start, the report table. A tap that hits no
  -- button flips between the two, both ways (widget.liveFlip).
  if wm.liveOn() then
    local after = wm.afterFlight()
    if widget.liveFlipAfter ~= after then widget.liveFlip, widget.liveFlipAfter = false, after end
    local showLive = not after
    if widget.liveFlip then showLive = not showLive end
    if showLive then return "live" end
  else
    widget.liveFlip, widget.liveFlipAfter = false, nil
  end
  local v = widget.view or "home"
  -- 4.0: the Report is always home (W-10), before the first flight too; the counter
  -- page it used to open is gone (W-13: the mini counter opens nothing)
  widget.homeReport = true
  if v == "home" or v == "counts" then return "report" end
  return v
end

-- Called from main's paint for the non-home views.
function scr.paint(widget, w, h, view)
  draw.begin()
  local p = draw.palette()
  draw.rect(0, 0, w, h, p.bg)
  if view == "live" then paintLive(widget, w, h, p)
  elseif view == "detail" then paintDetail(widget, w, h, p)
  elseif view == "compare" then
    if M.wmcmp then M.wmcmp.paint(widget, w, h, p) else draw.text(18, 10, "Loading...", p.sub, "s") end
  else paintReport(widget, w, h, p) end
  if core.cfg().border then
    lcd.color(p.grid)
    lcd.drawRectangle(0, 0, w, h)
  end
end

local function openDetail(widget, key)
  widget.detailKey = key
  widget.detailSel = nil
  widget.view = "detail"
end

local function nextChange(widget)
  local d = widget.detailKey and wm.detail(widget.detailKey)
  if not d or d.changeCount < 2 then return end
  local i = d.changeIndex % d.changeCount + 1
  openDetail(widget, d.changes[i])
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
  if view == "compare" then
    if M.wmcmp then return M.wmcmp.event(widget, category, value, x, y) end
    if back or isTouch then widget.view = "home" return true end
    return false
  end
  if view == "live" then
    if enter or back or isTouch then
      widget.liveFlip = not widget.liveFlip       -- to the report (and a tap there comes back)
      widget.view = "home"
      return true
    end
    return false
  end
  -- with the live switch on, a tap that hits no button goes to the live screen (W-23)
  local liveSide = wm.liveOn()
  local function toLive()
    widget.liveFlip = not widget.liveFlip
    widget.view = "home"
    return true
  end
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
    if isTouch and liveSide then return toLive() end   -- rows don't open on a tap then (wheel + Enter do)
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
    if back then widget.view = "report" return true end
    if right or left then
      local d = widget.detailKey and wm.detail(widget.detailKey)
      local hasNext = d and d.changeCount > 1 and d.changeIndex > 0
      if hasNext then widget.detailSel = (widget.detailSel == 1) and 2 or 1 end
      return true
    end
    if enter then
      if widget.detailSel == 1 then nextChange(widget) else widget.view = "report" end
      return true
    end
    if isTouch then
      if widget.dBack and inside(widget.dBack, x, y) then widget.view = "report" return true end
      if widget.dNext and inside(widget.dNext, x, y) then nextChange(widget) return true end
      if liveSide then return toLive() end
      return true
    end
  end
  return false
end

M.wms = scr
end
