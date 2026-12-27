-- wm_detail.lua: the Detail page (one reading of the last flight: its timeline and the
-- last flights as bars against the usual range, W-14). Moved out of wm_screens in 4.1.1
-- so it is held only while open: wm_widget loads it when the Detail opens, before the
-- Detail is built, and lets it go when the Detail is left.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core, draw, wm, H = M.core, M.draw, M.wm, M.wmh
local scr = M.wms
local colour, button = scr.colour, scr.button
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

-- An alarm that went off colours both cylinders (or the sag, for the voltage) red, whatever
-- the usual range says: the words name the alarm, not the range.
local function alarmNote(d)
  if d.key == "sag" then return "The voltage alarm went off in this flight." end
  if d.limit and d.raw and d.raw >= d.limit then return "This cylinder set off the temperature alarm." end
  if d.limit and d.other and d.other >= d.limit then return "The other cylinder set off the temperature alarm." end
  return "The temperature alarm went off in this flight."
end

-- What this flight's colour means, in words, for every status (Gihad, 2026-12-25: a colour
-- means nothing to anyone without them). Worked out once, with the plot, in wakeup.
local function statusNote(d)
  if d.hint then return d.hint, true end
  if d.word == "Alarm" then return alarmNote(d), true end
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
-- With other planes on this radio the graph and the bars are lower, so their values fit
-- under them (4.6.0); alone, they keep the whole page.
local function plotBox(w, h)
  local full, oth = h >= 400, D.hasOthers()
  local R = 92                                 -- right gutter for the range labels
  return 18, full and 48 or (oth and 34 or 36), w - 36 - R, full and (oth and 108 or 150) or (oth and 62 or 82)
end

-- ---------------------------------------------------------------- the other planes (4.6.0)

-- Under the graph: what the same reading usually is on the other planes (Gihad 2026-12-27:
-- "just list the values of the other airplanes there for that metric"; the Compare page is
-- gone). Up to three, the most recently flown first; each value is the median of that
-- plane's last 10 complete flights with the reading. Their M<n>_wm.csv files are read once,
-- a slice per wakeup, while a Detail is open; the few numbers stay (S.others), the files don't.
local KEEP, SHOW = 10, 3
local TAIL = 4                    -- 2 KB chunks kept: the last ~40 flights of a file
local LINES = 5                   -- log lines looked at per wakeup (~500 instructions a flight)
local KEYS = {}
for i, m in ipairs(H.METRICS) do KEYS[i] = m.key end
local FT_MARK = ",sensor,ftRpm,4.0 full-throttle rule"

-- { own = this model's key, list = { { name, ts, [i] = median } }, i = next in the index, done }
local function othersData()
  local o = wm.S.others
  if o and o.own == core.S.key then return o end
  return nil
end

function D.hasOthers()
  for _, r in ipairs(core.S.index or {}) do if r.key ~= core.S.key then return true end end
  return false
end

local job = nil                   -- the one file being read
local function closeJob()
  if job and job.f then pcall(function() job.f:close() end) end
  job = nil
end
D.unload = closeJob
function D.othersFailed()         -- a file that faults is left out, never tried again and again
  closeJob()
  local o = othersData()
  if o then o.i = o.i + 1 end
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- One line, walking from the newest back: ts,flight,complete,dur,<10 readings>,...
local function otherLine(j, line)
  local ts, kind, rest = string.match(line, "^(%d+),(%a+),(.*)$")
  if kind == "sensor" then
    -- a sensor change restarts that reading's history: what is older came from another sensor
    local m = string.match(rest, "^(%w+)")
    if m then j.stop[m] = true end
    return
  end
  if kind ~= "flight" or tonumber(ts) > 4e9 then return end      -- a glued date is no date (wm_history)
  -- the same field count as wm_history: a half line with the next one glued on is no flight
  local commas = select(2, string.gsub(rest, ",", ""))
  if commas < #KEYS + 4 or commas > #KEYS + 7 then return end
  local pos, n, done = 1, 0, nil
  local v = {}
  while n < 12 do
    local c = string.find(rest, ",", pos, true)
    if not c then return end                          -- a half-written line
    local s = string.sub(rest, pos, c - 1)
    if n == 0 then done = s elseif n >= 2 then v[n - 1] = tonumber(s) end
    n, pos = n + 1, c + 1
  end
  j.ts = j.ts or tonumber(ts)                         -- the newest flight, complete or not
  if done ~= "1" then return end
  local full = true
  for i, k in ipairs(KEYS) do
    local l = j.v[i]
    if #l < KEEP and not j.stop[k] then
      if v[i] then l[#l + 1] = v[i] end
      if #l < KEEP then full = false end
    end
  end
  j.full = full
end

local function finishOther(o)
  local j = job
  if j.ts then
    local p = { name = j.name, ts = j.ts }
    for i = 1, #KEYS do p[i] = median(j.v[i]) end
    local at = #o.list + 1
    for i, q in ipairs(o.list) do if p.ts > q.ts then at = i break end end
    table.insert(o.list, at, p)
  end
  closeJob()
  o.i = o.i + 1
end

local function readOther(o)
  local j = job
  if j.f then
    for _ = 1, 2 do
      local s = j.f:read(2048)
      if s == nil or s == "" then
        pcall(function() j.f:close() end)
        j.f = nil
        j.buf, j.tail = table.concat(j.tail), nil
        -- full-throttle RPM from before the 4.0 rule reads ~85 RPM low: a file without the
        -- marker has only those. With it, its own sensor line stops the walk.
        if not j.marked then j.stop.ftRpm = true end
        j.stopAt = #j.buf
        return
      end
      if not j.marked then
        j.marked = string.find((j.last or "") .. s, FT_MARK, 1, true) ~= nil
        j.last = string.sub(s, -40)
      end
      local t = j.tail
      t[#t + 1] = s
      if #t > TAIL then table.remove(t, 1) end
    end
    return
  end
  -- the lines, from the last one back
  local buf = j.buf
  for _ = 1, LINES do
    if j.full or j.stopAt < 1 then finishOther(o) return end
    local e = j.stopAt
    local from = math.max(1, e - 599)                 -- a line is under 300 characters
    local seg = string.sub(buf, from, e)
    local p = string.match(seg, ".*\n()") or 1
    local a = from + p - 2                            -- the newline before the line
    local line = string.sub(seg, p)
    j.stopAt = a - 1
    if a > 0 or #buf < TAIL * 2048 then otherLine(j, (string.gsub(line, "\r$", ""))) end   -- the first piece of a cut file is half a line
  end
end

-- Wakeup, while a Detail is open and drawn: one slice of a file, then the line's layout.
function D.othersTick(widget)
  local own = core.S.key
  local cache = wm.S.detailCache
  local d = widget.detailKey and cache and cache[widget.detailKey]
  if not (own and d and widget.winW) then return end
  local o = othersData()
  if not o then
    closeJob()
    o = { own = own, list = {}, i = 1 }
    wm.S.others = o
  end
  if not o.done then
    if job then readOther(o) return end
    local idx = core.S.index or {}
    local r = idx[o.i]
    while r and r.key == own do o.i = o.i + 1 r = idx[o.i] end
    if not r then o.done = true
    else
      local f = io.open(core.S.dir .. r.key .. "_wm.csv", "r")
      if not f then o.i = o.i + 1 return end
      job = { f = f, name = (r.name ~= "" and r.name) or r.key, tail = {}, stop = {}, v = {} }
      for i = 1, #KEYS do job.v[i] = {} end
      return
    end
  end
  local w, full = widget.winW, widget.winH >= 400
  local L = d.others
  if L and L.w == w and L.full == full then return end
  L = { w = w, full = full }
  local ki
  for i, k in ipairs(KEYS) do if k == d.key then ki = i end end
  local vf, nf, gap = full and "std" or "sb", full and "std" or "s", full and 44 or 32
  local x0 = 18 + (full and 0 or math.floor(draw.measure("s", "Other planes")) + gap)
  local vals, room = 0, w - 14 - x0
  for _, p in ipairs(o.list) do
    if #L < SHOW and p[ki] then
      local v = wm.fmtValue(d.key, p[ki])
      local vw = math.floor(draw.measure(vf, v))
      L[#L + 1] = { name = p.name, v = v, vw = vw }
      vals = vals + vw
    end
  end
  -- a long name is cut only when the three don't fit beside each other
  local g2 = full and 10 or 8
  room = room - vals - #L * g2 - (#L - 1) * gap
  local names = 0
  for _, q in ipairs(L) do q.nw = math.floor(draw.measure(nf, q.name)) names = names + q.nw end
  local x = x0
  for _, q in ipairs(L) do
    if names > room then
      q.name = draw.fit(q.name, math.floor(room / #L), nf)
      q.nw = math.floor(draw.measure(nf, q.name))
    end
    q.x, q.vx = x, x + q.nw + g2
    x = q.vx + q.vw + gap
  end
  d.others = L
  widget.wantPaint = true
  lcd.invalidate()
end

local function paintOthers(d, w, full, p)
  local y = full and 340 or 219
  local L = d.others
  draw.rect(18, y, w - 32, 1, p.grid)
  draw.text(18, y + (full and 8 or 6), full and "Other planes, typical over their last 10 flights" or "Other planes", p.sub, "s")
  local ty = y + (full and 36 or 6)
  if not L or #L == 0 then
    draw.text(full and 18 or 150, ty, L and "No flights with this reading yet" or "Loading...", p.sub, "s")
    return
  end
  for _, q in ipairs(L) do
    draw.text(q.x, ty, q.name, p.sub, full and "std" or "s")
    draw.text(q.vx, ty, q.v, p.text, full and "std" or "sb")
  end
end

function D.paint(widget, w, h, p)
  local full = h >= 400
  local yb = h - (full and 42 or 32)
  widget.dBack = { x = w - 118, y = yb, w = 104, h = 28 }
  local d = widget.detailKey and wm.detail(widget.detailKey)
  if not d then
    draw.text(18, 10, widget.detailKey and "Loading..." or "Nothing to show", p.sub, "s")
    button(widget.dBack, "Back", p, true)
    return
  end
  local flagged = d.colour == "yellow" or d.colour == "red"
  local head = d.label .. (d.number and ", flight " .. d.number or "") .. ": " .. d.value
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
      draw.text(px + pw + 12, ly - 7, "Alarm", p.sub, "xs")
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
  local oth = D.hasOthers()
  local bh = full and (oth and 86 or 136) or (oth and 48 or 62)
  if tall then
    by = ty + (full and 44 or 38)
    bh = (full and (oth and 316 or 408) or (oth and 188 or 224)) - by   -- down to where the bars always end
  end
  if n > 0 then
    draw.text(18, ty, n == 1 and "Last flight" or "Last " .. n .. " flights", p.sub, "xs")     -- copy D10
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
  if oth then paintOthers(d, w, full, p) end
  -- 3. note and Back
  local note = d.note
  if note then
    local nw = widget.dBack.x - 30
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
  button(widget.dBack, "Back", p, true)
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
