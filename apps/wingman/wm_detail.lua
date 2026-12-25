-- wm_detail.lua: the Detail page (one reading of the last flight: its timeline and the
-- last flights as bars against the usual range, W-14). Moved out of wm_screens in 4.1.1
-- so it is held only while open: wm_widget loads it when the Detail opens, before the
-- Detail is built, and lets it go when the Detail is left.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core, draw, wm, H = M.core, M.draw, M.wm, M.wmh
local scr = M.wms
local colour, button, inside = scr.colour, scr.button, scr.inside
local D = {}


-- Yellow and red: how far out, and whether it is new.
local function changeNote(d)
  if d.raw == nil then return "No data from this sensor in this flight." end
  local far = d.colour == "red" and "far outside" or "outside"
  local tr = d.trend or {}
  local now = "This flight is " .. far .. " the usual range."
  if #tr < 4 or not d.range then return now end
  local inRange, prev = 0, {}
  for i = #tr - 3, #tr - 1 do prev[#prev + 1] = tr[i].value end
  for _, v in ipairs(prev) do if v >= d.range.lo and v <= d.range.hi then inRange = inRange + 1 end end
  if inRange == 3 then return "First flight " .. far .. " the usual range." end
  local up = d.raw > d.range.hi
  local steady = true
  for i = 2, #prev do
    if up and prev[i] < prev[i - 1] then steady = false end
    if not up and prev[i] > prev[i - 1] then steady = false end
  end
  return now .. (steady and " Moving this way for 3 flights." or " In and out over the last 3 flights.")
end

-- An alarm limit reached colours both cylinders (and the sag, for the voltage) red, whatever
-- the usual range says: the words name the limit, not the range.
local function limitNote(d)
  if d.key == "sag" then return "The voltage reached its limit in this flight." end
  if d.limit and d.raw and d.raw >= d.limit then return "Reached the temperature limit." end
  if d.limit and d.other and d.other >= d.limit then return "The other cylinder reached the temperature limit." end
  return "The temperature limit was reached in this flight."
end

-- What this flight's colour means, in words, for every status (Gihad, 2026-12-25: a colour
-- means nothing to anyone without them). Worked out once, with the plot, in wakeup.
local function statusNote(d)
  if d.hint then return d.hint, true end
  if d.word == "Limit reached" then return limitNote(d), true end
  if d.colour == "yellow" or d.colour == "red" then return changeNote(d), true end
  if d.colour == "green" then
    if not (d.raw and d.range) then return nil end
    if d.raw >= d.range.lo and d.raw <= d.range.hi then return "Within the usual range." end
    return "Just outside the usual range, still normal."
  end
  if d.learnN then
    if d.learnN >= d.learnOf then return "Learning, flight " .. d.learnN .. " of " .. d.learnOf .. ". Comparing starts with the next flight.", true end
    return "Learning, flight " .. d.learnN .. " of " .. d.learnOf .. ". Comparing starts after " .. d.learnOf .. " flights.", true
  end
  if d.word == "Adopted" then return "You set this as the new normal.", true end
  if not d.complete then return "Not compared: this flight was not recorded to the end.", true end
  return "Not compared: no reading for this flight.", true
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
-- range (green lines; grey while learning), this flight's bar in its status colour, and
-- what that colour means in words. Ground run-up: bars only (4.3), in the graph's room.
-- The Detail's plot area: shared by paint and the wakeup that turns the plot into pixels.
local function plotBox(w, h)
  local full = h >= 400
  local R = 92                                 -- right gutter for the range labels
  return 18, full and 48 or 36, w - 36 - R, full and 150 or 82
end

function D.paint(widget, w, h, p)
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
  if d.range then head = head .. (d.learning and ", so far " or ", usual ") .. d.usual end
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
  local tall = d.key == "runup"
  if tall then                                  -- no graph of the ground (Gihad, 2026-12-25)
  elseif plot then
    if plot.band then
      local yTop = py + ph - plot.band[2] * ph
      local yBot = py + ph - plot.band[1] * ph
      draw.rect(px, yTop, pw, math.max(2, yBot - yTop), p.tile)
      draw.text(px + pw + 12, yTop - 2, d.usual, p.sub, "xs")
      draw.text(px + pw + 12, yTop + 14, d.learning and "Range so far" or "Usual range", p.sub, "xs")
    end
    if plot.limitF then
      local ly = py + ph - plot.limitF * ph
      draw.dotted(px, ly, px + pw, ly, p.grid)
      draw.text(px + pw + 12, ly - 7, "Limit", p.sub, "xs")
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
    draw.text(px, py + ph + 6, "Takeoff", p.sub, "xs")
    draw.textRight(px + pw, py + ph + 6, "Ignition off", p.sub, "xs")
  else
    draw.rect(px, py + ph, pw, 1, p.grid)
    draw.text(px, py + math.floor(ph / 2) - 8, "No timeline kept for this flight", p.sub, "s")
  end
  -- 2. last flights: each bar is that flight's value; green lines = usual range
  local tr = d.trend or {}
  local n = #tr
  local ty = tall and (full and 58 or 38) or (py + ph + (full and 34 or 26))
  local by = ty + (full and 40 or 18)
  local bh = full and 136 or 62
  if tall then
    by = ty + (full and 44 or 38)
    bh = (full and 408 or 224) - by             -- down to where the bars always end
  end
  if n > 0 then
    draw.text(18, ty, "Last " .. n .. " flights", p.sub, "xs")     -- copy D10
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
      if full or tall or last then
        draw.textCenter(cx, by - 18, t.label, mine and p.text or p.sub, mine and "xsb" or "xs")
      end
      if (full or tall or i == 1 or last) and t.num then
        draw.textCenter(cx, by + bh + 4, tostring(t.num), p.sub, "xs")
      end
    end
    if rng then
      -- the usual range edges in green, over the bars, so they read as the normal lines;
      -- grey while learning: nothing is judged against them yet
      local edge = d.learning and p.sub or p.acc
      draw.rect(px, g0, pw, 2, edge)
      draw.rect(px, g1 - 1, pw, 2, edge)
      draw.text(px + pw + 12, g0 - 4, d.usual, edge, "xsb")
      draw.text(px + pw + 12, g0 + 12, d.learning and "Range so far" or "Usual range", p.sub, "xs")
    end
  elseif d.noBars then
    -- where the bars would be: one line, at the "Last N flights" size, no range lines (design)
    draw.text(px, math.floor(ty + (by + bh - ty) / 2) - (full and 13 or 9), d.noBars, p.sub, full and "std" or "s", w - 36)
  end
  -- 3. note and buttons
  local note = d.note
  local hasNext = d.changeCount > 1 and d.changeIndex > 0
  if note then
    local nw = (hasNext and widget.dNext.x or widget.dBack.x) - 30
    local ink = d.noteStrong and p.text or p.sub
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

-- 4.1: the live screen (W-03) is replaced by the phase screens (wm_phase.lua).

-- ---------------------------------------------------------------- the detail's plot, prepared in wakeup

-- Metrics whose usual range is in the same unit as the timeline, so the band and the
-- out-of-range colouring make sense. Sag is a difference (the plot shows volts),
-- the RPM metrics are full-throttle figures (the plot shows every RPM, idle included).
local BANDABLE = { t1max = true, t2max = true, spread = true, vfr24 = true, vfr9 = true, rssi24 = true, rssi9 = true }
local PLOT_SEGMENTS = 150

-- Turns d.pt/d.pv (times, values) into at most PLOT_SEGMENTS + 1 normalised points (0..1 in both
-- axes) plus the band and limit positions, so a paint is one plain
-- drawLine loop well inside the 1.6 radio's budget. Called from wm.buildDetail.
function D.preparePlot(d)
  local n, of = string.match(d.word or "", "^Learning (%d+) of (%d+)$")
  d.learnN, d.learnOf = tonumber(n), tonumber(of)
  -- still learning whatever this flight's own word is (no run-up, a limit, no data, a flight
  -- cut short): fewer than H.LEARNING flights before it, and it was not compared
  local compared = d.colour == "green" or string.find(d.word or "", "^Up ") or string.find(d.word or "", "^Down ")
  d.learning = d.learnN ~= nil or (not compared and d.seen ~= nil and d.seen < H.LEARNING)
  d.note, d.noteStrong = statusNote(d)
  for _, t in ipairs(d.trend or {}) do t.label = barLabel(d.key, t.value) end   -- made here, not per paint (4f)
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
  d.plot = plot
end

-- Wakeup: the open Detail's plot as screen pixels for the widget's size, so its paint is
-- one drawLine loop over ready numbers (4f: the sums were ~2.5k of an 11k paint). True when
-- it did the work this tick, so the caller leaves the rest of the tick's heavy work alone.
function D.plotPixels(widget)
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

M.wmdet = D
end
