-- Renders Flight Counter 2's REAL paint calls to SVG (harness/out/*.svg) for
-- every layout and state. The lcd mock records primitives; font metrics are
-- the X20RS 1.6.7 simulator's, so this checks composition, not exact pixels.
-- Also executes main.lua (register + create/read/wakeup/paint/configure/
-- write) and the settings form against a form mock.

local OUT = ...

-- real 1.6.7 X20RS codes (FC Fonts log) and measured "8" sizes
FONT_XS, FONT_XS_BOLD, FONT_S, FONT_S_BOLD = 1280, 1536, 1792, 2048
FONT_STD, FONT_BOLD, FONT_L, FONT_L_BOLD, FONT_XL, FONT_XXL = 0, 256, 2304, 2560, 2816, 3072
DOTTED, SOLID = 85, 255
local FONT_H = { [1280] = 15, [1536] = 16, [1792] = 18, [2048] = 18, [0] = 25, [256] = 25,
                 [2304] = 27, [2560] = 27, [2816] = 37, [3072] = 49 }
local FONT_W = { [1280] = 0.53, [1536] = 0.50, [1792] = 0.50, [2048] = 0.50, [0] = 0.48, [256] = 0.52,
                 [2304] = 0.52, [2560] = 0.56, [2816] = 0.51, [3072] = 0.49 }
local BOLD = { [1536] = true, [2048] = true, [256] = true, [2560] = true }

-- ---------------------------------------------------------------- fake world
local realTime = os.time
local clock = realTime({ year = 2026, month = 9, day = 26, hour = 14, min = 20 })
os.time = function(t) if t then return realTime(t) end return clock end

local REAL_OPEN = io.open
local FS, DIRS = {}, { ["SCRIPTS:"] = true, ["/models"] = true }
local function dirOf(p) return p:match("^(.*)/[^/]*$") end
local function handle(p, mode)
  local buf, pos = (mode == "w") and "" or (FS[p] or ""), 1
  return {
    write = function(_, v) buf = buf .. tostring(v) end,
    read = function(_, n)
      if pos > #buf then return nil end
      if n == "*line" or n == "l" or n == "*l" then          -- Wingman's history reader (wm_host readTail)
        local e = buf:find("\n", pos, true)
        local line = buf:sub(pos, (e or #buf + 1) - 1)
        pos = (e or #buf) + 1
        return line
      end
      local c = buf:sub(pos, pos + n - 1); pos = pos + #c; return c
    end,
    close = function() if mode ~= "r" then FS[p] = buf end end,
  }
end
io.open = function(p, mode)
  mode = mode or "r"
  if mode == "r" then if FS[p] == nil then return nil end return handle(p, "r") end
  if not DIRS[dirOf(p)] then return nil end
  return handle(p, mode)
end
os.stat = function(p) if FS[p] then return { size = #FS[p] } end if DIRS[p] then return { size = 0 } end return nil end
os.mkdir = function(p) DIRS[p] = true return true end
os.remove = function(p) FS[p] = nil return true end
os.rename = function(a, b) FS[b] = FS[a]; FS[a] = nil; return true end

local MODEL = { name = "Extra 330SC", path = "extra 330sc.bin" }
model = { name = function() return MODEL.name end, path = function() return MODEL.path end,
          id = function() return { 0, 1 } end }
FS["/models/extra 330sc.bin"] = "FRSK"

local SW = { on = false }
local SWITCH = { state = function() return SW.on end, name = function() return "SF" .. "\226\134\147" end }

-- ---------------------------------------------------------------- lcd mock
local DARK = true
local curFont, curCol, ops, CW, CH, curPen = 1792, "#000", {}, 784, 314, 255
local function hex(c) return string.format("#%02x%02x%02x", c[1], c[2], c[3]) end
local function esc(t) return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;")) end
lcd = {
  RGB = function(r, g, b) return { r, g, b } end,
  color = function(c) curCol = hex(c) end,
  font = function(f) assert(FONT_H[f], "unknown font") curFont = f end,
  darkMode = function() return DARK end,
  hasFocus = function() return FOCUS == true end,
  invalidate = function() end,
  getWindowSize = function() return CW, CH end,
  getTextSize = function(t) return #tostring(t) * FONT_H[curFont] * FONT_W[curFont], FONT_H[curFont] end,
  drawText = function(x, y, t)
    ops[#ops + 1] = string.format('<text x="%d" y="%d" font-size="%d" fill="%s" font-weight="%s">%s</text>',
      x, y + math.floor(FONT_H[curFont] * 0.78), math.floor(FONT_H[curFont] * 0.82), curCol,
      BOLD[curFont] and "700" or "400", esc(t))
  end,
  drawFilledRectangle = function(x, y, w, h)
    ops[#ops + 1] = string.format('<rect x="%d" y="%d" width="%d" height="%d" fill="%s"/>', x, y, w, h, curCol)
  end,
  drawRectangle = function(x, y, w, h)
    ops[#ops + 1] = string.format('<rect x="%d" y="%d" width="%d" height="%d" fill="none" stroke="%s"/>', x, y, w, h, curCol)
  end,
  drawLine = function(a, b, c, d)
    ops[#ops + 1] = string.format('<line x1="%d" y1="%d" x2="%d" y2="%d" stroke="%s"%s/>', a, b, c, d, curCol,
      curPen == DOTTED and ' stroke-dasharray="2 3"' or '')
  end,
  pen = function(v) curPen = v end,
  drawFilledTriangle = function(x1, y1, x2, y2, x3, y3)
    ops[#ops + 1] = string.format('<polygon points="%d,%d %d,%d %d,%d" fill="%s"/>', x1, y1, x2, y2, x3, y3, curCol)
  end,
  drawFilledCircle = function(x, y, r)
    -- Ethos fills a (2r+1) px disc; r + 0.5 reproduces that footprint
    ops[#ops + 1] = string.format('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s"/>', x + 0.5, y + 0.5, r + 0.5, curCol)
  end,
}

-- storage + form mocks, recording the settings page
local STORE = {}
storage = { read = function(k) return STORE[k] end, write = function(k, v) STORE[k] = v end }
local FORM = {}
local function field(kind, a) FORM[#FORM + 1] = kind .. " " .. tostring(a or "") return { suffix = function() end } end
form = {
  addLine = function(t) FORM[#FORM + 1] = "line  " .. t return {} end,
  addSwitchField = function(_, _, get) return field("switch", get()) end,
  addNumberField = function(_, _, lo, hi, get) return field("number", get()) end,
  addBooleanField = function(_, _, get) return field("bool", get()) end,
  addChoiceField = function(_, _, opts, get)
    local names = {}
    for _, o in ipairs(opts) do names[#names + 1] = o[1] end
    return field("choice", table.concat(names, " | ") .. " = " .. tostring(get()))
  end,
  addStaticText = function(_, _, t) return field("text", t) end,
  addTextButton = function(_, _, t, fn) assert(type(t) == "string" and type(fn) == "function", "addTextButton args") return field("textbutton", t) end,
}
local REG
system = { registerWidget = function(t) REG = t end, getVersion = function() return { board = "X20RS" } end }

-- ---------------------------------------------------------------- load real code
local main = assert(loadfile("main.lua"))()
main.init()
assert(REG and REG.key == "flcnt20", "widget not registered")

-- ---------------------------------------------------------------- scenarios
local DATA = "SCRIPTS:/FlightCountData/"
local function row(t, kind, n, extra)
  return table.concat({ tostring(t), os.date("%Y-%m-%d", t), kind, tostring(n), extra or "" }, ",") .. "\n"
end

local function writeLog(rows)
  DIRS["SCRIPTS:/FlightCountData"] = true
  FS[DATA .. "models.csv"] = "# idx\nM1,extra 330sc.bin,0|1,Extra 330SC,2025-10-02,\n"
  FS[DATA .. "M1.csv"] = table.concat(rows)
end

local function monthsOfFlying(counts, today)
  -- counts oldest..newest over the 12 months ending September 2026
  local rows = { row(realTime({ year = 2025, month = 10, day = 1, hour = 9 }), "id", 0, "Extra 330SC | extra 330sc.bin") }
  for i, n in ipairs(counts) do
    local mm, yy = 9 + i, 2025
    if mm > 12 then mm = mm - 12; yy = 2026 end
    for k = 1, n do
      local day = (mm == 9 and yy == 2026) and ((k > n - today) and 26 or (1 + k)) or (1 + k % 27)
      rows[#rows + 1] = row(realTime({ year = yy, month = mm, day = day, hour = 10, min = k }), "f", 1)
    end
  end
  return rows
end

local W, CORE, WM   -- current widget instance, its core, Wingman's host (4.0)

local function freshBoot()
  local m = assert(loadfile("main.lua"))()
  m.init()
  CORE = m.core or (m.M and m.M.core)
  APPM = m.M
  WM = m.M   -- the app table; its .wm appears once Wingman loads
  W = REG.create()
  REG.read(W)
  -- 4.0 loads the counter log and the flight history in slices across wakeups (rule 4e):
  -- tick until both are in, as the radio does in its first fraction of a second
  if m.M then
    for _ = 1, 400 do
      REG.wakeup(W)
      local wmod = m.M.wm
      if not CORE.S.job and wmod and wmod.S and not (wmod.S.ld or wmod.S.find)
         and (wmod.S.loadedKey ~= nil or wmod.S.loadError ~= nil) then break end
    end
  end
end

local shots = {}
local function shot(name, w, h, note)
  CW, CH = w, h
  ops = {}
  W.winW, W.winH = w, h       -- the slot's size, known from earlier frames on the radio (4.0 Detail pixels)
  if APPM and APPM.wmph then                      -- 4.2.1: the phase screens are laid out for the size last painted
    REG.paint(W)
    APPM.wmph.P.prepAt = nil
    ops = {}
  end
  REG.wakeup(W)
  REG.paint(W)
  local bg = DARK and "#2c2c2c" or "#dcdcdc"   -- Ethos's own screen colour behind the widget
  local f = assert(REAL_OPEN(OUT .. "/" .. name .. ".svg", "w"))
  f:write(string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="Roboto,Helvetica,Arial,sans-serif"><rect width="%d" height="%d" fill="%s"/>\n',
    w, h, w, h, w, h, bg))
  f:write(table.concat(ops, "\n")); f:write("\n</svg>\n"); f:close()
  for i = #shots, 1, -1 do if shots[i].name == name then table.remove(shots, i) end end   -- a re-shot replaces
  shots[#shots + 1] = { name = name, w = w, h = h, note = note or "" }
end

-- A: long-time user, trigger set, idle
writeLog(monthsOfFlying({ 4, 2, 0, 1, 6, 11, 18, 22, 25, 19, 23, 12 }, 3))
STORE = { switch = SWITCH, delay = 5, onePerCycle = false, border = false }
freshBoot()
SW.on = false; REG.wakeup(W)
shot("full_idle_night", 784, 314, "Full page, idle, night")
shot("fc_std_idle", 784, 294, "FC standard")
shot("fc_fs_idle", 800, 480, "FC full screen")
DARK=false
shot("fc_fs_idle_day", 800, 480, "FC full screen day")
shot("fc_std_idle_day", 784, 294, "FC std day")
DARK=true
shot("wide_idle_night", 784, 152, "Full width half height")
shot("half_idle_night", 388, 152, "Half page, idle")
shot("small_idle_night", 256, 95, "Small (estimated size)")
shot("tiny_idle_night", 190, 56, "Tiny (estimated size)")
DARK = false
shot("full_idle_day", 784, 314, "Full page, day")
shot("half_idle_day", 388, 152, "Half page, day")
DARK = true

-- B: counting (5 s delay, 2 s in)
SW.on = true; REG.wakeup(W); clock = clock + 2
shot("full_counting", 784, 314, "Full page, counting 3 s left")
shot("fc_fs_counting", 800, 480, "x")
shot("fc_std_counting", 784, 294, "x")
shot("half_counting", 388, 152, "Half page, counting")
shot("small_counting", 256, 95, "Small, counting")
-- C: just logged
clock = clock + 3; REG.wakeup(W)
shot("half_just", 388, 152, "Half page, just logged")
shot("fc_std_just", 784, 294, "x")
SW.on = false; clock = clock + 10; REG.wakeup(W)

-- D: one per power cycle, already counted
CORE.cfg().onePerCycle = true
REG.wakeup(W)
shot("half_counted", 388, 152, "Half page, counted this power-up")
CORE.cfg().onePerCycle = false

-- E: no trigger switch
CORE.cfg().switch = nil
shot("half_noswitch", 388, 152, "Half page, no trigger switch")
shot("small_noswitch", 256, 95, "Small, no trigger switch")
CORE.cfg().switch = SWITCH

-- F: unreadable log (the v1 wipe case): dashes
local saved = FS[DATA .. "M1.csv"]
local realOpen = io.open
io.open = function(p, mode) if p:find("M1.csv", 1, true) and (mode or "r") == "r" then return nil end return realOpen(p, mode) end
freshBoot()
shot("half_error", 388, 152, "Half page, flight log unreadable")
shot("full_error", 784, 314, "Full page, flight log unreadable")
shot("fc_std_error", 784, 294, "x")
shot("fc_fs_error", 800, 480, "x")
io.open = realOpen

-- G: fresh install with 150 known flights, install day
FS[DATA .. "M1.csv"] = nil; FS[DATA .. "models.csv"] = nil
clock = realTime({ year = 2026, month = 9, day = 26, hour = 14 })
freshBoot()
W.pending.before = 150
REG.write(W)
shot("full_known_day1", 784, 314, "Known count: install day (150 before)")
shot("fc_std_day1", 784, 294, "x")
shot("fc_fs_day1", 800, 480, "x")
shot("half_known_day1", 388, 152, "Known count: install day, half")

-- H: four months later
for m = 1, 5 do
  local n = ({ 5, 14, 9, 3, 2 })[m]
  local mm, yy = 8 + m, 2026
  if mm > 12 then mm = mm - 12; yy = 2027 end
  for k = 1, n do
    FS[DATA .. "M1.csv"] = FS[DATA .. "M1.csv"] .. row(realTime({ year = yy, month = mm, day = (mm == 1) and 5 or (1 + k), hour = 10, min = k }), "f", 1)
  end
end
clock = realTime({ year = 2027, month = 1, day = 5, hour = 11, min = 30 })
freshBoot()
shot("full_known_later", 784, 314, "Known count: four months later")
shot("wide_known_later", 784, 152, "Known count: wide")
shot("half_known_later", 388, 152, "Known count: half")

-- I: v1 pre-fill notice
FS[DATA .. "M1.csv"] = nil; FS[DATA .. "models.csv"] = nil
FS["SCRIPTS:/FlightCount/Files/Extra 330SC-Lifetime.txt"] = "227   "
FS["SCRIPTS:/FlightCount/Files/Extra 330SC-Preset.txt"] = "23"
clock = realTime({ year = 2026, month = 9, day = 26, hour = 14 })
freshBoot()
shot("half_v1_note", 388, 152, "First boot next to v1: pre-filled 250")

-- settings page for this state
FORM = {}
REG.configure(W)
local f = assert(REAL_OPEN(OUT .. "/settings.txt", "w"))
f:write(table.concat(FORM, "\n")); f:close()

-- W: Wingman on, the last flight where the bars were (2026-11-28). Numbers after the
-- Skywing's flight 154: cylinder 2 at 297, full-throttle RPM 7,290.
do
  FS["SCRIPTS:/FlightCount/Files/Extra 330SC-Lifetime.txt"] = nil
  FS["SCRIPTS:/FlightCount/Files/Extra 330SC-Preset.txt"] = nil
  clock = realTime({ year = 2026, month = 9, day = 26, hour = 14, min = 20 })
  writeLog(monthsOfFlying({ 4, 2, 0, 1, 6, 11, 18, 22, 25, 19, 23, 12 }, 3))
  local ts = {}
  for t in FS[DATA .. "M1.csv"]:gmatch("(%d+),[^,]*,f,") do ts[#ts + 1] = tonumber(t) end
  local function src(name) return { name = function() return name end, value = function() return nil end,
                                    unit = function() return 22 end } end
  local function wmRow(t, v, words, flags)
    -- ts,flight,complete,dur,t1max,t2max,spread,runup,ftRpm,sag,vfr24,vfr9,rssi24,rssi9,flags,limits,reason,ftSec,dropouts,words
    return table.concat({ t, "flight", 1, v.dur, v.t1, v.t2, v.t2 - v.t1, v.ru, v.ft, v.sag, v.vfr24, v.vfr9, v.r24, v.r9,
                          flags or "", "", "kill", 80, 0, words }, ",") .. "\n"
  end
  local KEYS = { "t1max", "t2max", "spread", "runup", "ftRpm", "sag", "vfr24", "vfr9", "rssi24", "rssi9" }
  local function words(over)
    local out = {}
    for _, k in ipairs(KEYS) do out[#out + 1] = k .. ":" .. ((over and over[k]) or "green:Normal") end
    return table.concat(out, ";")
  end
  local lines = {}
  for i = 1, 10 do
    local t = ts[#ts - 11 + i]
    lines[#lines + 1] = wmRow(t, { dur = 420 + i * 7, t1 = 218 + i % 4, t2 = 268 + i % 9, ru = 6220 + (i * 37) % 180,
      ft = 6740 + (i * 53) % 160, sag = 0.22 + (i % 3) / 100, vfr24 = 94 + i % 4, vfr9 = 90 + i % 5, r24 = 60 + i % 4, r9 = 55 + i % 4 },
      words())
  end
  lines[#lines + 1] = wmRow(ts[#ts], { dur = 452, t1 = 223, t2 = 297, ru = "", ft = 7290, sag = 0.24, vfr24 = 96, vfr9 = 92,
    r24 = 62, r9 = 57 }, words({ t2max = "yellow:Up 21", spread = "yellow:Up 18", runup = "grey:Short run-up", ftRpm = "red:Up 390" }),
    "t2max:yellow+;spread:yellow+;ftRpm:red+")
  FS[DATA .. "M1_wm.csv"] = table.concat(lines)
  STORE = { switch = SWITCH, delay = 5, onePerCycle = false, border = false, wmAt = 1, wmOn = true, wmKill = SWITCH }
  for k, n in pairs({ rpm = "ENGINE RPM", t1 = "LEFT TEMP", t2 = "RIGHT TEMP", volt = "RxBatt", vfr24 = "VFR 2.4G",
                      vfr9 = "VFR 900M", rssi24 = "RSSI 2.4G", rssi9 = "RSSI 900M" }) do STORE["wmSrc_" .. k] = src(n) end
  freshBoot()
  for _ = 1, 20 do REG.wakeup(W) end
  shot("full_wingman_night", 784, 294, "Wingman on: the Report is home (night)")
  DARK = false
  shot("full_wingman_day", 784, 294, "Wingman on: the Report is home (day)")
  DARK = true
  FOCUS = true
  W.sel = 5
  shot("full_wingman_focus", 784, 294, "Report with focus, wheel on row 5")
  W.sel = 11
  shot("full_wingman_focus_counts", 784, 294, "Report with focus, wheel on the count tile")
  FOCUS = false
  W.view, W.sel = "counts", 1
  shot("full_wingman_counts", 784, 294, "Count tile opened: the counter page, Flight report button goes back")
  W.view, W.detailKey, W.detailSel = "detail", "runup", nil
  shot("full_wingman_detail_runup", 784, 294, "Run-up detail with no run-up value")
  W.view = "home"
  DARK = false
  shot("full_wingman_314", 784, 314, "Report at 784x314 (day)")
  DARK = true
  shot("fullscreen_wingman_night", 800, 480, "Ethos full-screen layout: the band arrangement")
  FOCUS = true
  W.sel = 4
  shot("fullscreen_wingman_focus", 800, 480, "Full screen, wheel on the run-up row")
  W.sel = 11
  shot("fullscreen_wingman_focus_counts", 800, 480, "Full screen, wheel on the count tile")
  FOCUS = false
  DARK = false
  shot("fullscreen_wingman_day", 800, 480, "Full screen (day)")
  DARK = true
  W.view, W.sel = "counts", 1
  shot("fullscreen_wingman_counts", 800, 480, "Full screen: the counter page")
  W.view, W.detailKey, W.detailSel = "detail", "runup", nil
  shot("fs_detail_runup", 800, 480, "x")
  W.view, W.detailKey, W.detailSel = "detail", "t2max", nil
  shot("std_detail_t2", 784, 294, "x")
  if WM and WM.wm then
    local APP_M = WM
    local WM = WM.wm
    -- 4.0 detail redraw with a timeline: a made-up 12-minute trace for the last flight
    local rep = WM.report()
    local tr = { n = 0, t = {}, rpm = {}, t1 = {}, t2 = {}, volt = {}, vfr24 = {}, vfr9 = {}, rssi24 = {}, rssi9 = {}, eng = {} }
    for i = 1, 300 do
      local s = i * 2.4
      local warm = math.min(1, s / 300)
      tr.n = i
      tr.t[i] = s
      tr.rpm[i] = (i % 25 < 8) and 6650 or 3100
      tr.t1[i] = 150 + 72 * warm + (i % 7)
      tr.t2[i] = 150 + 140 * warm + (i % 9) + ((i > 200 and i < 240) and 8 or 0)
      tr.volt[i], tr.eng[i] = 7.9, 1
      tr.vfr24[i], tr.vfr9[i], tr.rssi24[i], tr.rssi9[i] = false, false, false, false
    end
    WM.S.traceCache, WM.S.detailCache = { ts = rep.ts, trace = tr, counted = 150 }, nil
    for _ = 1, 4 do REG.wakeup(W) end
    shot("std_detail_t2_trace", 784, 294, "4.0 detail with a timeline (made-up trace)")
    W.detailSel = nil
    shot("fs_detail_t2_trace", 800, 480, "4.0 detail at full screen (made-up trace)")
    W.view, W.detailKey, W.detailSel = "detail", "t1max", nil
    for _ = 1, 4 do REG.wakeup(W) end
    shot("std_detail_t1_trace", 784, 294, "4.0 detail, a normal reading")
    -- 4.0: full-throttle RPM right after the upgrade marker: one line where the bars go
    if APP_M and APP_M.wmh then
      local Hh = APP_M.wmh
      Hh.addRow(Hh.sensorLine(os.time() - 86400 * 30, "ftRpm", "4.0 full-throttle rule"))   -- before every flight shown: as on the radio after the upgrade
      WM.S.detailCache, WM.S.reportCache = nil, nil
      W.view, W.detailKey, W.detailSel = "detail", "ftRpm", nil
      for _ = 1, 4 do REG.wakeup(W) end
      shot("std_detail_ft_relearn", 784, 294, "4.0 detail, full-throttle RPM relearning (no bars yet)")
      W.detailSel = nil
      for _ = 1, 2 do REG.wakeup(W) end
      shot("fs_detail_ft_relearn", 800, 480, "4.0 detail, full-throttle RPM relearning at full screen")
    end
    -- 4.0 Compare (W-24): the last 4 flights on setup 1 (new carb, 24x10), the rest
    -- before any setup; a second plane with its own flights
    local last4 = {}
    for i = #ts - 3, #ts do last4[tostring(ts[i])] = true end
    local out = {}
    for line in FS[DATA .. "M1_wm.csv"]:gmatch("[^\n]+") do
      out[#out + 1] = line
      local t = line:match("^(%d+),flight,")
      if t and last4[t] then out[#out + 1] = t .. ",fsetup,1" end
    end
    FS[DATA .. "M1_wm.csv"] = table.concat(out, "\n") .. "\n"
    FS[DATA .. "M1_setups.csv"] = ts[#ts - 3] .. ",setup,1,GP-76,24,10,New carb\n"
    local carf = {}
    for i = 1, 8 do
      carf[#carf + 1] = wmRow(ts[i], { dur = 400, t1 = 278 + i % 5, t2 = 304 + i % 4, ru = 7120 + i * 5, ft = 7380 + i * 7,
        sag = 0.26, vfr24 = 82, vfr9 = 83, r24 = 41, r9 = 46 }, words())
    end
    FS[DATA .. "M2_wm.csv"] = table.concat(carf)
    local idx = CORE.S.index
    idx[#idx + 1] = { key = "M2", file = "carf.bin", rxid = "", name = "CARF EXTRA 330", created = "", v1 = "" }
    WM.S.loadedKey, WM.S.setupKey, WM.S.loadTriedAt = nil, nil, nil
    for _ = 1, 400 do REG.wakeup(W) if WM.S.loadedKey and WM.S.setupKey == CORE.S.key and not WM.S.sj then break end end
    W.view, W.cmp = "compare", nil
    for _ = 1, 400 do REG.wakeup(W) if W.cmp and W.cmp.built then break end end
    shot("std_compare_self", 784, 294, "4.0 Compare: this plane's setup vs its flights before any setup")   -- first: the size reaches wakeup
    shot("std_compare_self", 784, 294, "4.0 Compare: this plane's setup vs its flights before any setup")
    shot("fs_compare_self", 800, 480, "4.0 Compare at full screen")   -- first: the size reaches wakeup
    shot("fs_compare_self", 800, 480, "4.0 Compare at full screen")
    M_EVENT = true
    REG.event(W, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
    for _ = 1, 400 do REG.wakeup(W) if W.cmp and W.cmp.built then break end end
    shot("std_compare_other", 784, 294, "4.0 Compare: against another plane")   -- first: the size reaches wakeup
    shot("std_compare_other", 784, 294, "4.0 Compare: against another plane")
    shot("fs_compare_other", 800, 480, "4.0 Compare: another plane at full screen")   -- first: the size reaches wakeup
    shot("fs_compare_other", 800, 480, "4.0 Compare: another plane at full screen")
    W.view, W.cmp = "home", nil
    table.remove(idx)
    FS[DATA .. "M2_wm.csv"], FS[DATA .. "M1_setups.csv"] = nil, nil
    -- nothing else to compare with: no setups and no other plane with a flight (copy E15)
    WM.S.loadedKey, WM.S.setupKey, WM.S.setup, WM.S.loadTriedAt = nil, nil, nil, nil
    for _ = 1, 400 do REG.wakeup(W) if WM.S.loadedKey and WM.S.setupKey == CORE.S.key and not WM.S.sj then break end end
    W.view, W.cmp = "compare", nil
    for _ = 1, 400 do REG.wakeup(W) if W.cmp and W.cmp.built then break end end
    for _, sz in ipairs({ { "std", 784, 294 }, { "fs", 800, 480 } }) do
      shot(sz[1] .. "_compare_empty", sz[2], sz[3], "4.0 Compare: nothing to compare with yet")   -- first: the size reaches wakeup
      shot(sz[1] .. "_compare_empty", sz[2], sz[3], "4.0 Compare: nothing to compare with yet")
    end
    W.view, W.cmp = "home", nil
  end
  W.view = "home"
  local LV = { ["LEFT TEMP"] = 221, ["RIGHT TEMP"] = 268, ["ENGINE RPM"] = 6290, ["RxBatt"] = 7.9 }
  for k, n in pairs({ rpm = "ENGINE RPM", t1 = "LEFT TEMP", t2 = "RIGHT TEMP", volt = "RxBatt" }) do
    STORE["wmSrc_" .. k] = { name = function() return n end, value = function() return LV[n] end, unit = function() return 22 end, state = function() return true end }
  end
  SW.on = true
  freshBoot()
  for _ = 1, 20 do REG.wakeup(W) end
  -- 4.1 (W-25 to W-29): the phase screens, each forced on and prepared by wakeups
  if WM and WM.wmph and WM.wm then   -- 4.x builds only (the 3.1.0 baseline run has no WM)
    local PH, c = WM.wmph, WM.wm.cfg()
    local OFF = { state = function() return false end, name = function() return "SA" end }
    local ON = { state = function() return true end, name = function() return "SB" end }
    -- the tracker samples five times a second by os.clock: a clock that steps with each wakeup
    local realClock, ck = os.clock, 1000
    os.clock = function() return ck end
    -- a model picture (lcd.drawBitmap drawn as a placeholder: sky, ground, a plane shape)
    local realBitmap, realLoad, realDraw = model.bitmap, lcd.loadBitmap, lcd.drawBitmap
    model.bitmap = function() return "skywing.png" end
    lcd.loadBitmap = function(f)
      if f ~= "/bitmaps/models/skywing.png" then return { width = function() return 0 end, height = function() return 0 end } end
      return { width = function() return 300 end, height = function() return 280 end }
    end
    lcd.drawBitmap = function(x, y, bmp, w, h)
      lcd.color(lcd.RGB(142, 197, 234)) lcd.drawFilledRectangle(x, y, w, h)
      lcd.color(lcd.RGB(59, 107, 58)) lcd.drawFilledRectangle(x, y + h - math.floor(h * 0.16), w, math.floor(h * 0.16))
      local cx, cy, s2 = x + w // 2, y + math.floor(h * 0.45), math.min(w, h) / 220
      lcd.color(lcd.RGB(217, 84, 43))
      lcd.drawFilledRectangle(math.floor(cx - 80 * s2), math.floor(cy - 8 * s2), math.floor(160 * s2), math.floor(16 * s2))
      lcd.drawFilledRectangle(math.floor(cx + 4 * s2), math.floor(cy - 80 * s2), math.floor(16 * s2), math.floor(160 * s2))
    end
    PH.P.pic, PH.P.picTried = nil, nil
    local realTick = PH.tick
    PH.tick = function() end          -- the phase is set by each shot, not by the (idle) tracker
    local function phaseShots(name, phase, note)
      PH.P.phase, W.peek = phase, nil
      W.view = "home"
      for _, sz in ipairs({ { "std", 784, 294 }, { "fs", 800, 480 } }) do
        shot(sz[1] .. "_" .. name, sz[2], sz[3], note)     -- first: the size reaches wakeup
        for _ = 1, 30 do ck = ck + 0.1 REG.wakeup(W) end
        shot(sz[1] .. "_" .. name, sz[2], sz[3], note)
      end
    end
    -- Start: power on, ignition switch still killing (Ignition off)
    PH.P.power, c.kill = true, ON
    phaseShots("phase_start", "start", "4.1 Start: power on, ignition off")
    c.kill = OFF
    phaseShots("phase_start_ready", "start", "4.1 Start: ready to start")
    DARK = false
    phaseShots("phase_start_day", "start", "4.1 Start, day")
    DARK = true
    PH.P.power, c.kill = nil, nil
    phaseShots("phase_start_notset", "start", "4.1 Start: no ignition switch, telemetry unknown")
    PH.P.power, c.kill = false, ON
    phaseShots("phase_start_nosignal", "start", "4.5 Start: no telemetry (OFF, No signal)")
    DARK = false
    phaseShots("phase_start_nosignal_day", "start", "4.5 Start, day: no telemetry")
    DARK = true
    PH.P.power, c.kill = true, OFF
    -- 4.2.0: no Warm-up; Start carries the temps, the voltage and the RPM
    -- the engine running 3 min 10 s (the tracker is idle here: its answer is forced)
    local realRun = WM.wmf.engineRunning
    WM.wmf.engineRunning = function() return (LV["ENGINE RPM"] or 0) > 0 end
    PH.P.engClock = ck - 190
    LV["ENGINE RPM"], LV["LEFT TEMP"], LV["RIGHT TEMP"] = 1910, 214, 222
    phaseShots("phase_start_running", "start", "4.2 Start: engine running, warm")
    LV["LEFT TEMP"], LV["RIGHT TEMP"] = 120, 135
    phaseShots("phase_start_cold", "start", "4.2 Start: engine running, cold")
    LV["ENGINE RPM"], LV["LEFT TEMP"], LV["RIGHT TEMP"], LV["RxBatt"] = 6840, 352, 381, 7.2
    phaseShots("phase_start_hot_vlow", "start", "4.2 Start: hot cylinder 2, battery very low (red)")
    DARK = false
    phaseShots("phase_start_hot_vlow_day", "start", "4.2 Start, day: hot, very low")
    DARK = true
    LV["RxBatt"] = 7.9
    WM.wmf.engineRunning, PH.P.engClock = realRun, nil
    LV["ENGINE RPM"], LV["LEFT TEMP"], LV["RIGHT TEMP"] = 5210, 228, 271
    phaseShots("phase_flight_notimer", "flight", "4.1 Flight, no timer chosen")
    local left = 222
    local realGet = model.getTimer
    model.getTimer = function(i)
      return { value = function() return left end, direction = function() return -1 end, start = function() return 300 end,
               name = function() return "Flight" end }
    end
    c.show, c.timer, c.timY, c.timR = 1, 1, 1, 0
    phaseShots("phase_flight_green", "flight", "4.1 Flight: time left")
    left = 52
    c.modes[1].sw, c.modes[1].text = ON, "Expo tuning"
    phaseShots("phase_flight_yellow", "flight", "4.1 Flight: land soon, tuning badge")
    left = -15
    c.modes[2].sw, c.modes[2].text = ON, "Rates"
    phaseShots("phase_flight_red", "flight", "4.1 Flight: over time, two modes on")
    DARK = false
    phaseShots("phase_flight_red_day", "flight", "4.1 Flight: over time, day")
    DARK = true
    c.modes[1].sw, c.modes[2].sw = nil, nil
    model.getTimer = realGet
    c.show, c.tank = 2, 1000
    c.fuel = { name = function() return "Fuel" end, value = function() return 360 end, unit = function() return 77 end }
    phaseShots("phase_flight_fuel", "flight", "4.1 Flight: fuel left")
    c.fuel = nil
    phaseShots("phase_flight_nofuel", "flight", "4.1 Flight: no fuel data")
    c.show, c.tank, c.timer = 1, 0, 0
    PH.P.power, c.kill = true, OFF
    LV["ENGINE RPM"] = 0
    LV["RxBatt"] = 7.5
    phaseShots("phase_start_lowbatt", "start", "4.2 Start: plane battery low (yellow)")
    LV["RxBatt"] = 6.9
    phaseShots("phase_flight_vlow", "flight", "4.2 Flight: plane battery very low (red tile)")
    LV["RxBatt"] = 7.5
    phaseShots("phase_flight_low", "flight", "4.2 Flight: plane battery low (yellow tile)")
    c.layout = 2
    phaseShots("phase_split_warn", "flight", "4.4 Flight, split: plane battery low")
    LV["RxBatt"] = 7.9
    LV["ENGINE RPM"] = 6290
    phaseShots("phase_split", "flight", "4.4 Flight, split")
    c.layout = 1
    PH.P.phase = "report"
    phaseShots("phase_report", "report", "4.1 Report under the phase strip")
    PH.P.power, c.kill = nil, nil
    os.clock, model.bitmap, lcd.loadBitmap, lcd.drawBitmap = realClock, realBitmap, realLoad, realDraw
    PH.tick = realTick
  else
    -- the 3.1.0 baseline run: its live screen, as before 4.1 (qa/snapshots/wingman-3.1.0)
    STORE.wmLive = SWITCH
    freshBoot()
    for _ = 1, 20 do REG.wakeup(W) end
    shot("std_live", 784, 294, "x")
    shot("fs_live", 800, 480, "x")
    DARK = false
    shot("std_live_day", 784, 294, "x")
    DARK = true
    STORE.wmLive = nil
  end
  SW.on = false
  freshBoot()
  for _ = 1, 20 do REG.wakeup(W) end
  W.view = "home"
  shot("x18_wingman", 472, 260, "Report on a 480x320 radio (estimated slot)")
  -- the same page while a flight is still learning (a new plane)
  local learn = {}
  for i = 1, 3 do
    local over = {}
    for _, k in ipairs(KEYS) do over[k] = "grey:Learning " .. i .. " of 5" end
    over.runup = "grey:No run-up"
    learn[#learn + 1] = wmRow(ts[#ts - 3 + i], { dur = 300 + i, t1 = 220, t2 = 270, ru = 6300, ft = 6800, sag = 0.25,
      vfr24 = 96, vfr9 = 92, r24 = 62, r9 = 57 }, words(over))
  end
  FS[DATA .. "M1_wm.csv"] = table.concat(learn)
  freshBoot()
  for _ = 1, 20 do REG.wakeup(W) end
  shot("full_wingman_learning", 784, 294, "Wingman on, new plane still learning")
  -- drill 2 worst case (PM gate 0): 2 cylinders, red + yellow, Learning 3/5, Not enough data,
  -- 4-digit lifetime, longest model name, deg F
  MODEL.name = "CARF EXTRA 330 SC 2"
  writeLog(monthsOfFlying({ 80, 90, 100, 110, 120, 130, 140, 150, 140, 60, 40, 20 }, 3))
  FS[DATA .. "models.csv"] = "# idx\nM1,extra 330sc.bin,0|1,CARF EXTRA 330 SC 2,2025-10-02,\n"
  local wts = {}
  for t in FS[DATA .. "M1.csv"]:gmatch("(%d+),[^,]*,f,") do wts[#wts + 1] = tonumber(t) end
  local wl = {}
  for i = 1, 10 do
    wl[#wl + 1] = wmRow(wts[#wts - 11 + i], { dur = 420 + i * 7, t1 = 218 + i % 4, t2 = 268 + i % 9, ru = 6220 + (i * 37) % 180,
      ft = 6740 + (i * 53) % 160, sag = 0.22 + (i % 3) / 100, vfr24 = 94 + i % 4, vfr9 = 90 + i % 5, r24 = 60 + i % 4, r9 = 55 + i % 4 },
      words())
  end
  wl[#wl + 1] = wmRow(wts[#wts], { dur = 452, t1 = 223, t2 = 297, ru = 6310, ft = "", sag = 0.24, vfr24 = 96, vfr9 = 92,
    r24 = 49, r9 = 57 }, words({ t2max = "yellow:Up 21", spread = "yellow:Up 18", sag = "grey:Learning 3 of 5",
    ftRpm = "grey:Not enough data", rssi24 = "red:Down 12" }), "t2max:yellow+;spread:yellow+;rssi24:red-")
  FS[DATA .. "M1_wm.csv"] = table.concat(wl)
  STORE = { switch = SWITCH, delay = 5, onePerCycle = false, border = false, wmAt = 1, wmOn = true, wmKill = SWITCH }
  for k, n in pairs({ rpm = "ENGINE RPM", t1 = "LEFT TEMP", t2 = "RIGHT TEMP", volt = "RxBatt", vfr24 = "VFR 2.4G",
                      vfr9 = "VFR 900M", rssi24 = "RSSI 2.4G", rssi9 = "RSSI 900M" }) do STORE["wmSrc_" .. k] = src(n) end
  freshBoot()
  for _ = 1, 20 do REG.wakeup(W) end
  W.view = "home"
  DARK, FOCUS = true, false
  shot("drill2_fs_report_worst_night", 800, 480, "Drill 2: Report home, worst case, 800x480 night")
  MODEL.name = "Extra 330SC"
  FS[DATA .. "M1_wm.csv"] = nil
  STORE = { switch = SWITCH, delay = 5, onePerCycle = false, border = false }
end

-- index page
local html = { '<meta charset="utf-8"><title>Flight Counter 2 renders</title><body style="background:#e9ecf1;font:14px Helvetica;padding:20px">' }
for _, s in ipairs(shots) do
  html[#html + 1] = string.format('<div style="display:inline-block;margin:0 18px 22px 0;vertical-align:top"><div>%s</div><img src="%s.svg" width="%d" height="%d"></div>',
    s.note, s.name, s.w, s.h)
end
html[#html + 1] = '<h3>Settings page (form mock)</h3><pre>' .. esc(table.concat(FORM, "\n")) .. '</pre>'
local idx = assert(REAL_OPEN(OUT .. "/index.html", "w"))
idx:write(table.concat(html, "\n")); idx:close()
print("rendered " .. #shots .. " screens to " .. OUT)
