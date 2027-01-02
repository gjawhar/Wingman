-- The counter's own pages, one per slot size (full, wide, half, small, tiny). Split out of
-- cnt_screen.lua in Wingman 4.4.0 (memory, 4f): Wingman draws its own screens, and shows
-- these only when its files didn't load. Loaded by screen.paint on first use.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core, draw, screen = M.core, M.draw, M.screen
local shortDate, lastFlightText = screen.shortDate, screen.lastFlightText

-- kind/text/extra come from one screen.status call per paint (the caller's)
local function statusLine(x, y, w, p, size, kind, text, extra)
  -- a shorter wording when the long one would be cut off
  if type(extra) == "string" then
    if draw.measure(size or "s", text) > w then text = extra end
  end
  if kind == "counting" then
    draw.font(size or "s")
    local tw, th = draw.measure(size or "s", text)
    draw.text(x, y, text, p.warn)
    local bx = x + tw + 12
    draw.bar(bx, y + math.floor(th / 2) - 4, math.max(20, x + w - bx), 8, extra, p.warn, p.tile)
  elseif kind == "just" then
    draw.pill(x, y - 3, text, p.acc, p.accInk, "sb")
  elseif kind == "note" then
    draw.font("xsb")
    draw.pill(x, y - 3, draw.fit(text, w - 24), p.info, p.infoInk, "xsb")
  else
    local col = (kind == "bad" and p.bad) or (kind == "warn" and p.warn) or p.sub
    draw.text(x, y, text, col, size or "s", w)
  end
  return kind
end

local function num(v, field) if not v.ready then return nil end return v[field] end

-- ---------------------------------------------------------------- full page

local function paintFull(w, h, v, inst, cfg, p, now, widget)
  local left = 18
  -- A frame of a page slide (main.lua, widget.lite) draws the four tiles only: on the X20RS
  -- every text costs 1-3 ms, and the header, status line and chart are 27 of the 38 draws.
  -- The full page follows a quarter second after the slide stops (Gihad, 2026-11-25).
  local lite = widget ~= nil and widget.lite == true
  local mark = screen.mark or function() end     -- timing probe sections (main.lua)
  if not lite then
    draw.text(left, 6, v.name, p.text, "lb", 290)
    -- Wingman's Flight report button at the far right; the last-flight time slides left to make room
    local xr = w - 14
    local hk = M.hooks
    if hk and hk.headerButton and widget then
      local focused = lcd.hasFocus and lcd.hasFocus() or false
      local ok, rect = pcall(hk.headerButton, xr, 4, p, focused)
      widget.reportBtn = ok and rect or nil       -- a lite frame keeps the last rect for touch
      if ok and rect then xr = rect.x - 12 end
    end
    draw.textRight(xr, 10, v.ready and lastFlightText(v, now) or "", p.sub, "s")
  end
  mark("hdr")

  -- Two tile rows fill the height between the header and the status line.
  local note = (v.ready and v.before and v.before > 0) and ("incl. " .. v.before .. " earlier") or nil
  local top, gap, bottom = 42, 10, h - 40
  local r1 = math.floor((bottom - top - gap) * 0.55)
  local r2 = (bottom - top - gap) - r1
  draw.tile(left, top, 128, r1, "Today", num(v, "today"), p,
    { sizes = { "xxl", "xl", "lb" }, color = screen.todayColor(v, p), bold = true })
  local second = { "lb", "b", "std" }
  draw.tile(left + 138, top, 156, r1, "Lifetime", num(v, "lifetime"), p, { note = note, sizes = second })
  draw.tile(left, top + r1 + gap, 128, r2, v.monthLabel or "Month", num(v, "month"), p, { sizes = second })
  draw.tile(left + 138, top + r1 + gap, 156, r2, v.yearLabel or "Year", num(v, "year"), p, { sizes = second })
  mark("tiles")

  if not lite then statusLine(left, h - 30, 290, p, "s", screen.status(v, inst, cfg)) end
  mark("status")

  -- Wingman on with a flight to show: the last flight takes the chart's place (Gihad,
  -- 2026-11-28). Off, or no Wingman flight on this model yet: the bars as before.
  local panel = nil
  local hk = M.hooks
  if v.ready and hk and hk.panel and widget then
    local ok, rect = pcall(hk.panel, widget, 322, 42, w - 336, h - 46, p, lite)
    panel = ok and rect or nil
    widget.lastFlightRect = panel
  end
  if v.ready and not lite and not panel then
    draw.chart(322, 42, w - 336, h - 46, v, p, {
      title = true, values = true, letters = true, range = true, avg = true,
      earlier = (v.before and v.before > 0) and (v.before .. " earlier") or nil,
      started = "logging started " .. shortDate(v.startDate),
    })
  end
  mark("chart")
end

-- ---------------------------------------------------------------- full width, short

local function markWord(xr, y, p)
  local hk = M.hooks
  if not (hk and hk.mark) then return end
  local ok, mk = pcall(hk.mark)
  if ok and mk then
    local col = (mk.colour == "green" and p.acc) or (mk.colour == "yellow" and p.warn) or (mk.colour == "red" and p.bad) or p.sub
    draw.textRight(xr, y, mk.text, col, "sb")
  end
end

local function paintWide(w, h, v, inst, cfg, p, now)
  draw.tile(8, 8, 124, h - 16, "Today", num(v, "today"), p,
    { sizes = { "xxl", "xl", "lb" }, color = screen.todayColor(v, p), bold = true })
  local lx = 146
  local lifeLabel = (v.ready and v.before and v.before > 0) and ("Lifetime, " .. v.before .. " earlier") or "Lifetime"
  draw.label(lx, 10, lifeLabel, p)
  draw.number(lx, 28, num(v, "lifetime"), { "lb", "b" }, 214, p.text)
  local kind, text, extra = screen.status(v, inst, cfg)
  if kind == "idle" or kind == "sub" then
    if v.ready then
      draw.text(lx, h - 30, (v.monthLabel or "") .. " " .. v.month .. "    " .. (v.yearLabel or "") .. " " .. v.year, p.sub, "sb", 214)
    end
  else
    statusLine(lx, h - 30, 214, p, "s", kind, text, extra)
  end
  if v.ready then
    draw.chart(372, 6, w - 384, h - 10, v, p, { values = true, letters = true,
      earlier = (v.before and v.before > 0) and (v.before .. " earlier") or nil })
  end
  markWord(w - 10, h - 30, p)
end

-- ---------------------------------------------------------------- half page

local function paintHalf(w, h, v, inst, cfg, p, now)
  draw.tile(8, 6, 132, 90, "Today", num(v, "today"), p,
    { sizes = { "xxl", "xl", "lb" }, color = screen.todayColor(v, p), bold = true })
  local rx = 152
  draw.text(rx, 4, v.name, p.sub, "sb", w - rx - 8)
  local lifeLabel = (v.ready and v.before and v.before > 0) and ("Lifetime, " .. v.before .. " earlier") or "Lifetime"
  draw.label(rx, 26, lifeLabel, p)
  draw.number(rx, 42, num(v, "lifetime"), { "lb", "b" }, w - rx - 10, p.text)
  if v.ready then
    draw.text(rx, 78, (v.monthLabel or "") .. " " .. v.month .. "    " .. (v.yearLabel or "") .. " " .. v.year, p.sub, "s", w - rx - 8)
  end
  markWord(w - 8, 4, p)
  local kind, text, extra = screen.status(v, inst, cfg)
  if kind == "idle" and v.ready then
    draw.chart(10, h - 30, w - 20, 26, v, p, {
      earlier = (v.before and v.before > 0) and (v.before .. " earlier") or nil })
  else
    statusLine(10, h - 28, w - 20, p, "s", kind, text, extra)
  end
end

-- ---------------------------------------------------------------- small / tiny

local function paintSmall(w, h, v, inst, cfg, p)
  local split = math.floor(w * 0.45)
  draw.number(10, 4, num(v, "today"), { "xxl", "xl", "lb" }, split - 16, screen.todayColor(v, p), true)
  draw.label(12, h - 24, "Today", p)
  draw.rect(split, 10, 1, h - 20, p.grid)
  draw.number(split + 12, 16, num(v, "lifetime"), { "lb", "b", "std" }, w - split - 20, p.text)
  local kind = screen.status(v, inst, cfg)
  if kind == "warn" and inst.state == "noswitch" then
    draw.text(split + 12, h - 24, "NO TRIGGER", p.warn, "xsb")
  elseif kind == "bad" then
    draw.text(split + 12, h - 24, "READ ERROR", p.bad, "xsb")
  else
    draw.label(split + 12, h - 24, "Lifetime", p)
  end
  if kind == "counting" then
    draw.bar(6, h - 7, w - 12, 5, inst.progress or 0, p.warn, p.tile)
  elseif kind == "just" then
    draw.bar(6, h - 7, w - 12, 5, 1, p.acc, p.tile)
  end
end

local function paintTiny(w, h, v, inst, cfg, p)
  local split = math.floor(w * 0.42)
  draw.label(8, 2, "Today", p)
  draw.number(8, 16, num(v, "today"), { "xl", "lb", "std" }, split - 12, screen.todayColor(v, p), true)
  draw.label(split, 2, "Lifetime", p)
  draw.number(split, 18, num(v, "lifetime"), { "lb", "std", "s" }, w - split - 6, p.text)
  local kind = screen.status(v, inst, cfg)
  if kind == "counting" then draw.bar(4, h - 5, w - 8, 4, inst.progress or 0, p.warn, p.tile) end
end

screen.PAINT = { full = paintFull, wide = paintWide, half = paintHalf, small = paintSmall, tiny = paintTiny }
end
