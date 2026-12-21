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

local function day(ts) return (string.gsub(os.date("%d %b", ts), "^0", "")) end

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
    s.line = eng .. " \194\183 " .. prop
    s.note = su.note ~= "" and su.note or nil
  end
  if g and g.n > 0 then
    for _, key in ipairs(KEYS) do s.med[key] = median(g.v[key]) end
    local a, b = g.ts[1], g.ts[#g.ts]
    local span = a and day(a) or ""
    if a and b and day(a) ~= day(b) then
      -- "3 to 9 Sep" within one month, "28 Nov to 3 Dec" across two
      if os.date("%b%Y", a) == os.date("%b%Y", b) then span = (string.gsub(os.date("%d", a), "^0", "")) .. " to " .. day(b)
      else span = day(a) .. " to " .. day(b) end
    end
    s.when = s.n .. (s.n == 1 and " flight, " or " flights, ") .. span
    if s.note then s.when = s.note .. " \194\183 " .. s.when end
  else
    s.when = s.note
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
  local L = side(own, st.ownId)
  local R = st.cands[st.ci] and side(st.cands[st.ci].key, st.cands[st.ci].id) or nil
  local rows = {}
  for i, k in ipairs(KEYS) do
    local a, b = L.med[k], R and R.med[k]
    if a or b then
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
    if not st.cands then st.cands = candidates(own, st.ownId) end
    local c = st.cands[st.ci]
    if c and not data[c.key].log then need = { c.key, "log" }
    elseif c and not (data[c.key].groups[c.id] and data[c.key].groups[c.id].n > 0) then
      -- a side with no complete flight is skipped, in the direction the pilot went
      table.remove(st.cands, st.ci)
      if st.dir < 0 then st.ci = st.ci - 1 end
      if st.ci < 1 then st.ci = #st.cands end
      if st.ci > #st.cands then st.ci = 1 end
      st.built = nil
      return
    end
  end
  if need then startJob(need[1], need[2]) return end
  if not st.built then build(st) st.built = true end
end

local function headerBox(w, full)
  local c2, c3 = full and 470 or 420, full and 668 or 650
  return { x = c2 - 10, y = 4, w = c3 - c2 - 4, h = full and 70 or 52 }
end

function C.paint(widget, w, h, p)
  local st = widget.cmp
  local full = h >= 400
  local f, fs, fsub = full and "l" or "s", full and "std" or "s", full and "s" or "xs"
  local cL, c1, c2, c3, colW = 18, full and 260 or 200, full and 470 or 420, full and 668 or 650, 200
  draw.text(cL, full and 12 or 8, "Median of the last", p.sub, "xs")    -- copy E13
  draw.text(cL, full and 28 or 22, "10 flights", p.sub, "xs")
  if not (st and st.built) then
    draw.text(cL, full and 100 or 70, "Loading...", p.sub, "s")
    return
  end
  local function head(s, x, box)
    if box then
      local b = headerBox(w, full)
      draw.round(b.x, b.y, b.w, b.h, 6, p.tile)
      -- previous / next arrows drawn as triangles (no glyph needed)
      local ax, ay = c3 - 44, full and 14 or 10
      lcd.color(p.sub)
      pcall(lcd.drawFilledTriangle, ax, ay + 5, ax + 8, ay, ax + 8, ay + 10)
      pcall(lcd.drawFilledTriangle, ax + 26, ay, ax + 34, ay + 5, ax + 26, ay + 10)
    end
    draw.text(x, full and 8 or 4, s.name, p.text, full and "b" or "sb", box and colW - 34 or colW - 8)
    draw.text(x, full and 36 or 24, s.line, p.sub, fsub, colW - 10)
    if full and s.when then draw.text(x, 54, s.when, p.sub, "xs", colW - 10) end
  end
  head(st.L, c1, false)
  if st.R then head(st.R, c2, true)
  else draw.text(c2, full and 8 or 4, "No other setup yet", p.sub, full and "b" or "sb", colW) end   -- copy E15
  draw.text(c3, full and 8 or 4, "Difference", p.text, full and "b" or "sb")
  draw.text(c3, full and 36 or 24, "right vs left", p.sub, fsub)
  local top = full and 92 or 64
  draw.rect(12, top - 6, w - 24, 1, p.grid)
  local rows = st.rows
  if #rows == 0 then
    draw.text(cL, top + 8, "No flights to compare yet", p.sub, "s")
    return
  end
  local rh = math.floor((h - top - 6) / math.max(#rows, 6))
  for i, r in ipairs(rows) do
    local y = top + (i - 1) * rh + math.floor((rh - (full and 27 or 18)) / 2)
    draw.text(cL, y + (full and 1 or 0), full and r.label or r.short, p.text, fs, c1 - cL - 10)
    draw.text(c1, y, r.left, r.left == "--" and p.sub or p.text, f)
    draw.text(c2, y, r.right, r.right == "--" and p.sub or p.text, f)
    draw.text(c3, y, r.diff, r.diff == "--" and p.sub or p.text, full and "b" or "sb")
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

M.wmcmp = C
end
