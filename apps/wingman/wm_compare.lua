-- Compare planes (W-24, Gihad 2026-12-21; mockups section 9, compare.js). Opened on
-- demand from the settings page's "Compare planes" button: the button marks the widget,
-- and the screen shows as a full widget screen once settings close (probe P5a,
-- X20RS 1.6.6). Each side is a SETUP (a plane's engine + prop + note, spec 1.1); its
-- figure per reading is the median of that setup's last 10 complete flights, whenever
-- they were flown. Right minus left in the Difference column. No ranges, no spread.
--
-- Data: this model's and the shown model's M<n>_wm.csv and every model's
-- M<n>_setups.csv, read in slices in wakeup (rule 4e) and kept per model while the
-- screen is open. Paint only draws what wakeup prepared. Loaded lazily (rule 4c).

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local wm, H, draw, core = M.wm, M.wmh, M.draw, M.core
local C = {}

local KEEP = 10          -- flights per side (the median of the last 10)
local LINES = 10         -- log lines parsed per wakeup (~450-600 instructions each under the harness)
local KEYS, LABELS = {}, {}
for i, m in ipairs(H.METRICS) do KEYS[i], LABELS[i] = m.key, m.label end

local data = {}          -- per model key: { setups = {id = row}, ids = {desc}, groups = {id = group}, log = bool }
local job = nil          -- the one file read under way
local prepare            -- defined with paint below

local function closeJob()
  if job and job.f then pcall(function() job.f:close() end) end
  job = nil
end

-- ---------------------------------------------------------------- reading

local function group(d, id)
  local g = d.groups[id]
  if not g then
    g = { n = 0, ts = {}, v = {} }
    for _, k in ipairs(KEYS) do g.v[k] = {} end
    d.groups[id] = g
  end
  return g
end

-- One complete flight into its setup's group: the last KEEP values per reading.
local function addFlight(d, fl, id)
  local g = group(d, id or 0)
  g.n = g.n + 1
  local ts = g.ts
  ts[#ts + 1] = fl.ts
  if #ts > KEEP then table.remove(ts, 1) end
  for i, k in ipairs(KEYS) do
    local v = fl[i]
    -- full-throttle RPM from before the 4.0 rule (first second dropped) reads ~85 RPM low:
    -- not comparable, so only values after the plane's upgrade marker count
    if v and k == "ftRpm" and not d.ftNew then d.ftOld = true v = nil end
    if v then
      local list = g.v[k]
      list[#list + 1] = v
      if #list > KEEP then table.remove(list, 1) end
    end
  end
end

local BOUNDS = {}
-- ts,flight,complete,dur,<10 readings>,... : only the first 14 fields are cut out.
local function parseFlight(line)
  local n, pos = 1, 1
  BOUNDS[1] = 1
  while n < 15 do
    local c = string.find(line, ",", pos, true)
    if not c then BOUNDS[n + 1] = #line + 2 break end
    n = n + 1
    BOUNDS[n] = c + 1
    pos = c + 1
  end
  if n < 15 then return nil end
  if string.sub(line, BOUNDS[3], BOUNDS[4] - 2) ~= "1" then return false end   -- incomplete: not compared
  local fl = { ts = tonumber(string.sub(line, 1, BOUNDS[2] - 2)) }
  for i = 1, #KEYS do fl[i] = tonumber(string.sub(line, BOUNDS[4 + i], BOUNDS[5 + i] - 2)) end
  return fl
end

local function logLine(d, line)
  local kind = string.match(line, "^%d+,(%a+)")
  if kind == "fsetup" then
    local ts, id = string.match(line, "^(%d+),fsetup,(%d*)")
    local p = job.pend
    if p and tostring(p.ts) == ts then addFlight(d, p, tonumber(id)) job.pend = nil end
    return
  end
  if job.pend then addFlight(d, job.pend, nil) job.pend = nil end   -- no fsetup row: "No setup recorded"
  if kind == "sensor" and string.find(line, ",sensor,ftRpm,4.0 full-throttle rule", 1, true) then d.ftNew = true end
  if kind == "flight" then
    local fl = parseFlight(line)
    if fl then job.pend = fl end
  end
end

local function setupLine(d, line)
  local r = wm.parseSetup(line)
  if r then
    if not d.setups[r.id] then d.ids[#d.ids + 1] = r.id end
    d.setups[r.id] = r
  end
end

local function startJob(k, what)
  local d = data[k] or { setups = {}, ids = {}, groups = {} }
  data[k] = d
  local path = what == "setups" and wm.setupsPath(k) or (core.S.dir .. k .. "_wm.csv")
  job = { key = k, what = what, d = d, buf = "", pos = 1, f = io.open(path, "r") }
end

local function finishJob()
  local d, what = job.d, job.what
  if what == "log" then
    if job.pend then addFlight(d, job.pend, nil) end
    d.log = true
  else
    table.sort(d.ids, function(a, b) return a > b end)
    d.setupsRead = true
  end
  closeJob()
end

-- One slice: up to LINES lines; a chunk is read only when no whole line is left.
local function stepJob()
  if not job.f then finishJob() return end
  local done = 0
  while done < LINES do
    local nl = string.find(job.buf, "\n", job.pos, true)
    if not nl then
      local s = job.f:read(2048)
      if s == nil or s == "" then
        local rest = string.sub(job.buf, job.pos)
        if rest ~= "" then
          if job.what == "log" then logLine(job.d, rest) else setupLine(job.d, rest) end
        end
        finishJob()
        return
      end
      job.buf, job.pos = string.sub(job.buf, job.pos) .. s, 1
    else
      local e = nl - 1
      if string.byte(job.buf, e) == 13 then e = e - 1 end
      local line = string.sub(job.buf, job.pos, e)
      job.pos = nl + 1
      if job.what == "log" then logLine(job.d, line) else setupLine(job.d, line) end
      done = done + 1
    end
  end
end

-- ---------------------------------------------------------------- sides

local function modelName(k)
  for _, r in ipairs(core.S.index or {}) do if r.key == k then return r.name or k end end
  return k
end

-- Candidates for the right side: this plane's earlier setups (newest first, then its
-- flights with no setup), then every other model's setups and its no-setup flights.
local function candidates(own, ownId)
  local list = {}
  local d = data[own]
  for _, id in ipairs(d.ids) do if id ~= ownId then list[#list + 1] = { key = own, id = id } end end
  if ownId ~= 0 then list[#list + 1] = { key = own, id = 0 } end
  for _, r in ipairs(core.S.index or {}) do
    if r.key ~= own then
      local od = data[r.key]
      for _, id in ipairs(od and od.ids or {}) do list[#list + 1] = { key = r.key, id = id } end
      list[#list + 1] = { key = r.key, id = 0 }
    end
  end
  return list
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  local s = {}
  for i = 1, n do s[i] = list[i] end
  table.sort(s)
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

-- Month first, like the rest of the app (copy, C27): "Sep 3"
local function day(ts) return os.date("%b ", ts) .. (string.gsub(os.date("%d", ts), "^0", "")) end

-- Header and figures of one side (built in wakeup).
local function side(k, id)
  local d = data[k]
  local su = d and d.setups[id]
  local g = d and d.groups[id]
  local s = { name = modelName(k), med = {}, n = g and math.min(KEEP, g.n) or 0 }
  if id == 0 or not su then
    s.line = "No setup recorded"                                    -- copy E15
  else
    local eng = su.engine ~= "" and su.engine or "No engine set"    -- copy E14
    local prop = (su.dia > 0 or su.pitch > 0) and (wm.inches(su.dia) .. "x" .. wm.inches(su.pitch)) or "prop not set"
    -- the note rides on the setup line ("GP-76, 24x10, New carb", cut to fit), so the
    -- third line always has the count and dates (PM, W-24.5)
    s.line = eng .. ", " .. prop .. (su.note ~= "" and (", " .. su.note) or "")
  end
  if g and g.n > 0 then
    for _, key in ipairs(KEYS) do s.med[key] = median(g.v[key]) end
    local a, b = g.ts[1], g.ts[#g.ts]
    local span = a and day(a) or ""
    if a and b and day(a) ~= day(b) then
      -- "Sep 3 to 9" within one month, "Nov 28 to Dec 3" across two (copy, step 5)
      if os.date("%b%Y", a) == os.date("%b%Y", b) then span = day(a) .. " to " .. (string.gsub(os.date("%d", b), "^0", ""))
      else span = day(a) .. " to " .. day(b) end
    end
    -- the third line: "{n} flights, {dates}", "{n} flights, last {date}", "{n} flights"
    local cnt = s.n .. (s.n == 1 and " flight" or " flights")
    -- then the newest flight's date, so a date always shows (PM W-24.5; copy)
    s.whens = { cnt .. ", " .. span, cnt .. ", last " .. day(b or a), cnt }
  end
  return s
end

-- Values as shown (whole units, volts to 0.01), so the Difference is always the
-- difference of the two numbers on screen.
local function shown(k, v)
  for _, m in ipairs(H.METRICS) do
    if m.key == k and m.unit == "V" then return math.floor(v * 100 + 0.5) / 100 end
  end
  return math.floor(v + 0.5)
end

local function signed(k, a, b)
  local v = shown(k, b) - shown(k, a)
  local r = math.abs(v)
  if r < 0.005 then r = 0 end
  local t = wm.fmtValue(k, r)
  if r == 0 then return t end
  return (v > 0 and "+" or "-") .. t
end

local function build(st)
  local own = st.own
  local L = side(own, st.leftId or st.ownId)
  if st.standIn and L.whens then
    -- copy E20: the stand-in says these are the flights before the current setup
    for i, x in ipairs(L.whens) do L.whens[i] = "Earlier: " .. x end
  elseif L.n == 0 then
    L.whens = { "No flights yet" }                         -- copy E21: why the column is empty
  end
  local R = st.cands[st.ci] and side(st.cands[st.ci].key, st.cands[st.ci].id) or nil
  if R and R.n == 0 then R.whens = { "No flights yet" } end    -- copy E21: why the column is empty
  local rows = {}
  for i, k in ipairs(KEYS) do
    local a, b = L.med[k], R and R.med[k]
    -- full-throttle RPM stays as a row of dashes while only pre-4.0 values exist, so it
    -- doesn't vanish from the table after the upgrade
    local ftOld = k == "ftRpm" and ((data[own] and data[own].ftOld) or
      (st.cands[st.ci] and data[st.cands[st.ci].key] and data[st.cands[st.ci].key].ftOld))
    if a or b or ftOld then
      rows[#rows + 1] = { label = LABELS[i], short = M.wms.shortLabel(LABELS[i]),
        left = a and wm.fmtValue(k, shown(k, a)) or "--", right = b and wm.fmtValue(k, shown(k, b)) or "--",
        diff = (a and b) and signed(k, a, b) or "--" }
    end
  end
  st.L, st.R, st.rows = L, R, rows
  st.version = (st.version or 0) + 1
end

-- ---------------------------------------------------------------- wakeup, paint, event

-- Wakeup: one file slice, then whatever can be built. widget.cmp holds the screen.
function C.wakeup(widget)
  local own = core.S.key
  if not own then return end
  local st = widget.cmp
  if not st or st.own ~= own then
    local su = wm.setup()
    st = { own = own, ownId = su and su.id or 0, ci = 1, dir = 1 }
    widget.cmp = st
    for k in pairs(data) do data[k] = nil end          -- fresh files every time the screen opens
    closeJob()
  end
  if job then stepJob() return end
  -- what is still needed, in order: this plane's setups and log, every model's setups,
  -- then the log of the model on the right
  local need = nil
  local d = data[own]
  if not (d and d.setupsRead) then need = { own, "setups" }
  elseif not d.log then need = { own, "log" }
  else
    for _, r in ipairs(core.S.index or {}) do
      local od = data[r.key]
      if not (od and od.setupsRead) then need = { r.key, "setups" } break end
    end
  end
  if not need then
    if not st.cands then
      -- a current setup not flown yet: the left side stands in with the plane's most
      -- recently flown setup (or its flights before any setup), labelled as earlier
      -- flights, so Compare is never empty for a plane already flown (Gihad, 23:49)
      st.leftId = st.ownId
      local g = d.groups[st.ownId]
      if not (g and g.n > 0) then
        local best, bestTs = nil, nil
        for id, og in pairs(d.groups) do
          local last = og.n > 0 and og.ts[#og.ts]
          if last and id ~= st.ownId and (not bestTs or last > bestTs) then best, bestTs = id, last end
        end
        if best then st.leftId, st.standIn = best, true end
      end
      st.cands = candidates(own, st.leftId)
    end
    local c = st.cands[st.ci]
    if c and not data[c.key].log then need = { c.key, "log" }
    elseif c and c.id == 0 and not (data[c.key].groups[0] and data[c.key].groups[0].n > 0) then
      -- "no setup recorded" with no complete flight is no side at all: skipped, in the
      -- direction the pilot went. A real setup with no flights (left after an erase)
      -- stays and shows dashes (PM, W-20 AC, brief rev 98).
      table.remove(st.cands, st.ci)
      if st.dir < 0 then st.ci = st.ci - 1 end
      if st.ci < 1 then st.ci = #st.cands end
      if st.ci > #st.cands then st.ci = 1 end
      st.built = nil
      return
    end
  end
  if need then startJob(need[1], need[2]) return end
  if not st.built then build(st) st.built = true return end
  local size = widget.cmpSize
  if size and not (st.prep and st.prep.key == size and st.prep.version == st.version) then
    local w, h = string.match(size, "^(%d+)x(%d+)$")
    prepare(st, tonumber(w), tonumber(h))
    pcall(lcd.invalidate)
  end
end

local EMPTY = { "Nothing to compare yet", "Fly another plane", "with Wingman" }   -- copy E15 (Gihad 2026-12-22)
local TAP_HINT = "Tap to change"     -- copy draft (Gihad 2026-12-21: instead of the arrows)

local function headerBox(w, full)
  local c2, c3 = full and 470 or 420, full and 668 or 650
  return { x = c2 - 10, y = 4, w = c3 - c2 - 4, h = full and 70 or 54 }
end

local function cols(full)
  return 18, full and 260 or 200, full and 470 or 420, full and 668 or 650, 200
end

-- Every string fitted to its column and every font picked, in wakeup, for this screen
-- size (build: paint only draws, no measuring). Redone when the size or the data change.
prepare = function(st, w, h)
  local full = h >= 400
  local cL, c1, c2, c3, colW = cols(full)
  local fsub = full and "s" or "xs"
  local function sideText(s, box)
    if not s then return nil end
    -- inside the box everything stays clear of its right edge and of the arrows
    -- (Gihad's X20RS, 1.6.6: the name ran into the left arrow, the dates past the box)
    -- no arrows in the box (the hint sits under "right vs left"), so every line gets
    -- the box's full width
    local nw = box and (c3 - c2 - 22) or colW - 8
    local room = box and (c3 - c2 - 22) or colW - 10
    local room3 = room
    local t = { nameFont = full and "b" or "sb" }
    if full then
      for _, fn in ipairs({ "lb", "b", "sb" }) do
        if draw.measure(fn, s.name) <= nw then t.nameFont = fn break end
      end
    end
    t.name = draw.fit(s.name, nw, t.nameFont)
    -- a setup line too wide at S (a long note) drops to XS before it is cut (design)
    t.lineFont = fsub
    if fsub ~= "xs" and draw.measure(fsub, s.line) > room then t.lineFont = "xs" end
    t.line = draw.fit(s.line, room, t.lineFont)
    -- the third line (count and dates, or the note) on every size: in a screen with the
    -- title bar the slot is under 400 px, and without it two setups of one plane look
    -- the same (QA sim, X20RS 26.2.1)
    do
      if s.whens then
        t.when = s.whens[#s.whens]
        for _, x in ipairs(s.whens) do if draw.measure("xs", x) <= room3 then t.when = x break end end
        t.when = draw.fit(t.when, room3, "xs")
      end
    end
    return t
  end
  local P = { key = w .. "x" .. h, version = st.version, L = sideText(st.L, false), R = sideText(st.R, true), rows = {} }
  if not P.R then
    -- no other plane or setup with a complete flight: say why, and what to do (copy E15,
    -- Gihad 2026-12-22). The second sentence goes over two lines; the heading takes the
    -- largest font that fits. No box is drawn, so the text may run to the gap before
    -- the Difference column.
    local room = c3 - c2 - 12
    local fonts = full and { "b", "sb", "xs" } or { "sb", "xs" }   -- S regular runs wider than S bold (copy)
    local e = { font = fonts[#fonts] }
    for _, fn in ipairs(fonts) do
      if draw.measure(fn, EMPTY[1]) <= room then e.font = fn break end
    end
    e[1] = draw.fit(EMPTY[1], room, e.font)
    local wide = math.max(draw.measure(fsub, EMPTY[2]), draw.measure(fsub, EMPTY[3]))
    e.subFont = (fsub ~= "xs" and wide > room) and "xs" or fsub
    e[2] = draw.fit(EMPTY[2], room, e.subFont)
    e[3] = draw.fit(EMPTY[3], room, e.subFont)
    P.empty = e
  end
  P.hint = draw.measure("xs", TAP_HINT) <= w - c3 - 12     -- else it drops before the dates do (PM)
  -- one name size for both sides, the largest at which both fit, so the pair reads as a
  -- pair (design, after the radio photo)
  if full and P.L then
    local cL2, c12, c22, c32, colW2 = cols(full)
    local nwL, nwR = colW2 - 8, c32 - c22 - 22
    local font = "sb"
    for _, fn in ipairs({ "lb", "b", "sb" }) do
      if draw.measure(fn, st.L.name) <= nwL and (not P.R or draw.measure(fn, st.R.name) <= nwR) then font = fn break end
    end
    P.L.nameFont, P.L.name = font, draw.fit(st.L.name, nwL, font)
    if P.R then P.R.nameFont, P.R.name = font, draw.fit(st.R.name, nwR, font) end
  end
  local fs = full and "std" or "s"
  for i, r in ipairs(st.rows) do
    P.rows[i] = draw.fit(full and r.label or r.short, c1 - cL - 10, fs)
  end
  st.prep = P
end

-- Paint: draws what prepare() made. Until wakeup has prepared this size it shows
-- "Loading..." (one tick).
function C.paint(widget, w, h, p)
  local st = widget.cmp
  local full = h >= 400
  local f, fs, fsub = full and "l" or "s", full and "std" or "s", full and "s" or "xs"
  local cL, c1, c2, c3 = cols(full)
  widget.cmpSize = w .. "x" .. h
  draw.text(cL, full and 12 or 8, "Median of up to", p.sub, "xs")       -- copy E19
  draw.text(cL, full and 28 or 22, "the last 10 flights", p.sub, "xs")
  local P = st and st.built and st.prep
  if not (P and P.key == widget.cmpSize and P.version == st.version) then
    draw.text(cL, full and 100 or 70, "Loading...", p.sub, "s")
    return
  end
  local function head(t, x, box)
    if box then
      local b = headerBox(w, full)
      draw.round(b.x, b.y, b.w, b.h, 6, p.tile)
    end
    draw.text(x, full and 8 or 4, t.name, p.text, t.nameFont)
    draw.text(x, full and 36 or 24, t.line, p.sub, t.lineFont or fsub)
    if t.when then draw.text(x, full and 54 or 40, t.when, p.sub, "xs") end
  end
  head(P.L, c1, false)
  if P.R then head(P.R, c2, true)
  else
    local e = P.empty
    draw.text(c2, full and 8 or 4, e[1], p.sub, e.font)              -- copy E15
    draw.text(c2, full and 36 or 24, e[2], p.sub, e.subFont)
    draw.text(c2, full and 54 or 40, e[3], p.sub, e.subFont)
  end
  draw.text(c3, full and 8 or 4, "Difference", p.text, full and "b" or "sb")
  draw.text(c3, full and 36 or 24, "right vs left", p.sub, fsub)
  -- "Tap to change" on line 3 of the Difference column, beside the box it refers to
  -- (Gihad chose it over arrows; design put it here so both boxes keep count and dates)
  if P.R and P.hint then draw.text(c3, full and 54 or 40, TAP_HINT, p.sub, "xs") end
  local top = full and 92 or 66
  draw.rect(12, top - 6, w - 24, 1, p.grid)
  local rows = st.rows
  if #rows == 0 then
    draw.text(cL, top + 8, "No flights to compare yet", p.sub, "s")   -- across the table body (copy)
    return
  end
  local rh = math.floor((h - top - 6) / math.max(#rows, 6))
  local bold = full and "b" or "sb"
  for i, r in ipairs(rows) do
    local y = top + (i - 1) * rh + math.floor((rh - (full and 27 or 18)) / 2)
    draw.text(cL, y + (full and 1 or 0), P.rows[i], p.text, fs)
    draw.text(c1, y, r.left, r.left == "--" and p.sub or p.text, f)
    draw.text(c2, y, r.right, r.right == "--" and p.sub or p.text, f)
    draw.text(c3, y, r.diff, r.diff == "--" and p.sub or p.text, bold)
  end
end

local function move(widget, dir)
  local st = widget.cmp
  if not (st and st.cands and #st.cands > 0) then return end
  st.dir = dir
  st.ci = st.ci + dir
  if st.ci < 1 then st.ci = #st.cands end
  if st.ci > #st.cands then st.ci = 1 end
  st.built = nil
  pcall(lcd.invalidate)          -- "Loading..." at once, not the old side until the next repaint
end

-- The wheel (or a tap on the right side's box) picks the next setup; RTN, Enter or a tap
-- anywhere else goes back to the Report (probe P5a: tap and RTN work on 1.6.6).
function C.event(widget, category, value, x, y)
  local isKey = category == EVT_KEY
  if isKey and value == KEY_ROTARY_RIGHT then move(widget, 1) return true end
  if isKey and value == KEY_ROTARY_LEFT then move(widget, -1) return true end
  local touch = category == EVT_TOUCH and value == TOUCH_END
  if touch and x and y then
    local w, h = lcd.getWindowSize()
    local b = headerBox(w, h >= 400)
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
      move(widget, (x < b.x + b.w / 2) and -1 or 1)
      return true
    end
  end
  if touch or (isKey and (value == KEY_RTN_BREAK or value == KEY_EXIT_BREAK or value == KEY_ENTER_BREAK)) then
    widget.view, widget.cmp = "home", nil
    closeJob()
    for k in pairs(data) do data[k] = nil end
    return true
  end
  return false
end

-- Leaving Compare (4.1.1): an open file is closed before the module is let go.
function C.unload() closeJob() end

C._data = data      -- harness access (read only)
M.wmcmp = C
end
