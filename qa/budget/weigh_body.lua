local D = "SCRIPTS:/FlightCountData/"
DIRS["SCRIPTS:/FlightCountData"] = true
for k, v in pairs(WEIGH_DATA) do FS[D .. k] = v end
check = function() end
-- C-mocks (build, 4f): each lcd call costs one instruction, as on the radio
for _, k in ipairs({ "color", "font", "pen", "drawText", "drawFilledRectangle", "drawRectangle", "drawFilledCircle", "drawLine" }) do lcd[k] = type end
local R = {}
local function cnt(fn, ...)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  local r = fn(...)
  debug.sethook()
  return n, r
end
-- ---------- phase A: set up the stored settings (assistant on or off), as a pilot would
local app = assert(loadfile("main.lua"))(); app.init()
local w = registered.create()
local function tick(widget, dt, n) for _ = 1, n do clock = clock + dt registered.wakeup(widget) end end
tick(w, 0.05, 200)
registered.configure(w)
if not DIST_MODE and WEIGH_ON then formField("Wingman assistant", "bool").set(true) end
tick(w, 0.05, 100)
local M = app.M
local core = DIST_MODE and M.core or app.core
local wm = DIST_MODE and M.wm or app.wm
core.cfg().switch = switch("trigger")
if WEIGH_ON then wm.cfg().kill = switch("kill"); wm.cfg().live = switch("live") end
registered.write(w)
app, w, M, core, wm, registered = nil, nil, nil, nil, nil, nil
form.clear()
-- ---------- phase B: power-up with those settings
collectgarbage(); collectgarbage()
local kb0 = collectgarbage("count")
local peak = 0
local function sampling(fn, ...)
  local n = 0
  debug.sethook(function()
    n = n + 1
    if n % 500 == 0 then local c = collectgarbage("count") - kb0 if c > peak then peak = c end end
  end, "", 1)
  local r = fn(...)
  debug.sethook()
  return n, r
end
local app2 = assert(loadfile("main.lua"))(); app2.init()
collectgarbage(); collectgarbage()
R.reg_kb = collectgarbage("count") - kb0
local n, w2 = sampling(registered.create)
R.create = n
R.read = sampling(registered.read, w2)
local total, heavy = 0, 0
for i = 1, 400 do          -- the first 20 s after power-up
  clock = clock + 0.05
  local k = sampling(registered.wakeup, w2)
  total = total + k
  if k > heavy then heavy = k end
end
R.boot_total, R.boot_heavy, R.boot_peak_kb = total, heavy, peak
collectgarbage(); collectgarbage()
R.held_kb = collectgarbage("count") - kb0
local function paintAt(W, H)
  WIN_W, WIN_H = W, H
  clock = clock + 1.1
  local n1 = cnt(registered.paint, w2)
  for _=1,8 do clock = clock + 0.05 registered.wakeup(w2) end
  local n2 = cnt(registered.paint, w2)
  return math.max(n1, n2)
end
R.paint_boot_fs = paintAt(800, 480)
R.paint_boot_std = paintAt(784, 294)
-- steady idle
local sTot, sMax = 0, 0
for i = 1, 200 do clock = clock + 0.05 local k = cnt(registered.wakeup, w2) sTot = sTot + k if k > sMax then sMax = k end end
R.idle_avg, R.idle_max = sTot // 200, sMax
-- a flight (smoke's profile), Live switch on for the in-air paint
-- build asked (2026-12-23): settings and a reading's page load on first use; visit both, as a pilot
-- would before flying, then measure what stays held and the flight's peak with them visited
do
  registered.configure(w2)                         -- settings open (wm_settings loads)
  for _ = 1, 20 do clock = clock + 0.05 sampling(registered.wakeup, w2) end
  form.clear()
  WIN_W, WIN_H = 800, 480
  registered.paint(w2)                              -- the first paint after the form closes
  for _ = 1, 20 do clock = clock + 0.05 sampling(registered.wakeup, w2) end
  -- a reading's page with three other planes on the radio, each with this plane's own history
  -- (4.6.0): their files are read a slice at a time, their medians stay
  local core2 = app2.M.core
  for i = 1, 3 do
    core2.S.index[#core2.S.index + 1] = { key = "M9" .. i, file = "p" .. i .. ".bin", rxid = "", name = "OTHER PLANE " .. i, created = "", v1 = "" }
    FS[D .. "M9" .. i .. "_wm.csv"] = WEIGH_DATA["M1_wm.csv"]
  end
  w2.view, w2.detailKey = "detail", "t1max"
  local most, open = 0, false
  for _ = 1, 600 do
    clock = clock + 0.05
    local k = sampling(registered.wakeup, w2)
    if k > most then most = k end
    if _ % 10 == 0 then registered.paint(w2) end
    local o = app2.M.wm.S.others
    if o and o.done then open = #o.list >= 3 end
    if open then break end
  end
  for _ = 1, 10 do clock = clock + 0.05 sampling(registered.wakeup, w2) end
  R.paint_others_fs = paintAt(800, 480)
  R.paint_others_std = paintAt(784, 294)
  R.others_max, R.view_others = most, tostring(w2.view) .. " others=" .. tostring(open)
  registered.event(w2, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  for _ = 1, 40 do clock = clock + 0.05 sampling(registered.wakeup, w2) end
  registered.paint(w2)
  R.view_after_visit = tostring(w2.view)
  if FUEL_ON then       -- the fullest Flight screen: a countdown and the fuel, both moving
    local c = app2.M.wm.cfg()
    c.timer, c.tank = 1, 1000
    c.fuel = { name = function() return "Fuel" end, value = function() return (clock * 3) % 1000 end, unit = function() return 1 end }
    model.getTimer = function() return { value = function() return 480 - clock % 480 end, direction = function() return -1 end,
      start = function() return 480 end, name = function() return "T" end, running = function() return true end } end
  end
end
collectgarbage(); collectgarbage()
R.held_visited_kb = collectgarbage("count") - kb0
peak = 0
if GARBAGE > 0 then local g = string.rep("x", math.floor(GARBAGE * R.held_visited_kb * 1024)) g = nil end   -- the collector starts from another moment
local fTot, fN, fMax, livePaint = 0, 0, 0, 0
local flightSeen, livePaintStd = false, 0
local function st(dt, n)
  for _ = 1, n do clock = clock + dt local k = sampling(registered.wakeup, w2) fTot, fN = fTot + k, fN + 1 if k > fMax then fMax = k end end
end
SW.trigger, SW.kill = false, false; VAL.rpm, VAL.thr = 0, -1024; st(0.05, 40)
VAL.rpm = 1500; st(0.05, 60)
VAL.thr, VAL.rpm = 1000, 6400; st(0.05, 120)
do  -- 4.2: Start with the engine running (temps, voltage and RPM digits; was Warm-up in 4.1), both full-page sizes
  local wm4 = 0
  for _, sz in ipairs({ { 800, 480 }, { 784, 294 } }) do
    WIN_W, WIN_H = sz[1], sz[2]
    for _ = 1, 2 do for _=1,8 do clock = clock + 0.05 registered.wakeup(w2) end local k = cnt(registered.paint, w2); if k > wm4 then wm4 = k end end
  end
  R.paint_warm = wm4   -- key kept for the report's history
end
VAL.thr, VAL.rpm = -1024, 1500; st(0.05, 40)
SW.trigger = true; st(0.05, 40)
VAL.rpm = 6700
SW.live = true
for i = 1, 240 do
  VAL.thr = (i % 60) < 20 and 1000 or -1024
  local warm = math.min(1, i / 120)
  VAL.t1 = 150 + 70 * warm; VAL.t2 = 150 + 130 * warm
  VAL.volt = (i >= 100 and i < 104) and 7.6 or 7.9
  st(0.5, 2)
  if i % 30 == 0 then WIN_W, WIN_H = 800, 480 registered.paint(w2) for _=1,8 do clock = clock + 0.05 registered.wakeup(w2) end local k = cnt(registered.paint, w2) if k > livePaint then livePaint = k end
    if app2.M.wmph and app2.M.wmph.P.d and app2.M.wmph.P.d.split and (not FUEL_ON or app2.M.wmph.P.d.fuel) then flightSeen = true end
    WIN_W, WIN_H = 784, 294 registered.paint(w2) for _=1,8 do clock = clock + 0.05 registered.wakeup(w2) end
    k = cnt(registered.paint, w2) if k > livePaintStd then livePaintStd = k end
  end
end
SW.live = false
SW.kill = true; st(0.05, 40)
VAL.rpm = 0; st(0.5, 20)
st(0.05, 200)
R.flight_seen, R.paint_live_std = tostring(flightSeen), livePaintStd
R.flight_avg, R.flight_max, R.flight_peak_kb, R.paint_live_fs = fTot // fN, fMax, peak, livePaint
collectgarbage(); collectgarbage()
R.after_kb = collectgarbage("count") - kb0
R.view_after = tostring(w2.view)
R.paint_report_fs = paintAt(800, 480)
R.paint_report_std = paintAt(784, 294)
-- a detail page
WIN_W, WIN_H = 800, 480
registered.event(w2, EVT_KEY, KEY_ENTER_BREAK, 0, 0)
for i = 1, 60 do clock = clock + 0.05 registered.wakeup(w2) end
R.view_detail = tostring(w2.view)
R.paint_detail_fs = paintAt(800, 480)
local parts = {}
for k, v in pairs(R) do parts[#parts + 1] = string.format("%q:%s", k, type(v) == "string" and string.format("%q", v) or string.format("%.1f", v)) end
return "{" .. table.concat(parts, ",") .. "}"
