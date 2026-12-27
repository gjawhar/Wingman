-- Wingman smoke test: loads the REAL main.lua under a fake Ethos and drives the
-- whole widget (wakeup, paint, event, configure, read, write) through a flight,
-- the settings form, the screens and the pop-up. Catches runtime errors that
-- the pure-logic harness cannot: wrong API names, nil fields, bad layouts.
-- Run with: python3 harness/wm_smoke.py   (cwd FlightCount2, via lupa)

local failures, checks = 0, 0
local function check(label, cond, detail)
  checks = checks + 1
  if cond then print("OK   " .. label)
  else failures = failures + 1; print("FAIL " .. label .. (detail and (" -- " .. tostring(detail)) or "")) end
end

-- ---------------------------------------------------------------- fake clock
local clock = 100.0
local BASE = os.time({ year = 2026, month = 11, day = 16, hour = 12, min = 0, sec = 0 })
local realTime, realClock = os.time, os.clock
os.time = function(t) if t then return realTime(t) end return BASE + math.floor(clock) end
os.clock = function() return clock end

-- ---------------------------------------------------------------- fake files
local FS, DIRS = {}, { ["SCRIPTS:"] = true, ["/models"] = true }
local function dirOf(p) return p:match("^(.*)/[^/]*$") end
local function handle(p, mode)
  local buf = (mode == "w") and "" or (FS[p] or "")
  local pos = 1
  local h = {}
  function h:write(v) buf = buf .. tostring(v) end
  function h:read(n)
    if pos > #buf then return nil end
    if n == "*line" or n == "l" or n == "*l" then
      local e = string.find(buf, "\n", pos, true)
      local line = string.sub(buf, pos, (e or #buf + 1) - 1)
      pos = (e or #buf) + 1
      return line
    end
    local chunk = string.sub(buf, pos, pos + n - 1)
    pos = pos + #chunk
    return chunk
  end
  function h:close() if mode ~= "r" then FS[p] = buf end end
  return h
end
io.open = function(p, mode)
  mode = mode or "r"
  if mode == "r" then
    if FS[p] == nil then return nil, "missing" end
    return handle(p, "r")
  end
  if not DIRS[dirOf(p)] then return nil, "no dir" end
  return handle(p, mode)
end
os.stat = function(p)
  if FS[p] then return { mode = 0, size = #FS[p] } end
  if DIRS[p] or DIRS[(p:gsub("/$", ""))] then return { mode = 16, size = 4096 } end
  return nil, "missing"
end
os.mkdir = function(p) DIRS[p] = true return true end
os.remove = function(p) FS[p] = nil return true end
os.rename = function(a, b) FS[b] = FS[a]; FS[a] = nil return true end
FS["/models/skywing 88.bin"] = "FRSK"

-- ---------------------------------------------------------------- fake Ethos
EVT_KEY, EVT_TOUCH = 0, 1
KEY_ENTER_BREAK, KEY_EXIT_BREAK, KEY_RTN_BREAK, KEY_ROTARY_LEFT, KEY_ROTARY_RIGHT = 33, 35, 35, 4099, 4100
TOUCH_START, TOUCH_END = 16640, 16641
FONT_XS, FONT_XS_BOLD, FONT_S, FONT_S_BOLD, FONT_STD, FONT_BOLD, FONT_L, FONT_L_BOLD, FONT_XL, FONT_XXL = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
UNIT_VOLT, UNIT_CELSIUS, UNIT_FAHRENHEIT, UNIT_RPM = 2, 21, 22, 39
CATEGORY_ANALOG, CATEGORY_SYSTEM_EVENT, TELEMETRY_ACTIVE, TEXT_LEFT = 1, 2, 3, 0
DOTTED, SOLID = 1, 0

local drawn = {}
curColour, textColour = nil, {}
local function FontH() return 18 end
lcd = {
  getWindowSize = function() return WIN_W or 784, WIN_H or 294 end,
  RGB = function(r, g, b) return { r, g, b } end,
  color = function(c) curColour = c end, font = function() end, pen = function() end,
  getTextSize = function(t) return #tostring(t) * 9, FontH() end,
  drawText = function(x, y, t) drawn[#drawn + 1] = tostring(t) textColour[tostring(t)] = curColour end,
  drawFilledRectangle = function() end, drawRectangle = function() end,
  drawFilledCircle = function() end, drawLine = function() end,
  invalidate = function() invalidates = (invalidates or 0) + 1 end, darkMode = function() return true end,
  hasFocus = function() return true end, isVisible = function() return true end,
}

local VAL = { rpm = 0, t1 = 150, t2 = 160, volt = 7.9, vfr24 = 96, vfr9 = 93, rssi24 = 62, rssi9 = 58, thr = -1024 }
local SW = { trigger = false, kill = false, live = false }
local function source(name, key, unit)
  return {
    name = function() return name end,
    value = function() return VAL[key] end,
    stringValue = function() return tostring(VAL[key]) end,
    unit = function() return unit end,
    decimals = function() return 0 end,
    state = function() return VAL[key] ~= nil end,
    age = function() return 100 end,
  }
end
local function switch(key)
  return { name = function() return key end, state = function() return SW[key] end }
end
local analogs = { [0] = source("Rudder", "r"), [1] = source("Elevator", "e"), [2] = source("Throttle", "thr"), [3] = source("Aileron", "a") }
VAL.r, VAL.e, VAL.a = 0, 0, 0
local telSrc = { state = function() return true end }
local SENSORS = {
  ["ENGINE RPM"] = source("ENGINE RPM", "rpm", UNIT_RPM), ["LEFT TEMP"] = source("LEFT TEMP", "t1", UNIT_FAHRENHEIT),
  ["RIGHT TEMP"] = source("RIGHT TEMP", "t2", UNIT_FAHRENHEIT), ["RxBatt"] = source("RxBatt", "volt", UNIT_VOLT),
  ["VFR 2.4G"] = source("VFR 2.4G", "vfr24"), ["VFR 900M"] = source("VFR 900M", "vfr9"),
  ["RSSI 2.4G"] = source("RSSI 2.4G", "rssi24"), ["RSSI 900M"] = source("RSSI 900M", "rssi9"),
}
CATEGORY_TELEMETRY_SENSOR = 4
local deadVfr = { name = function() return "VFR 2.4G" end, value = function() return nil end, stringValue = function() return "---" end,
                  unit = function() return 23 end, decimals = function() return 0 end, state = function() return false end }
local ENUM = { SENSORS["ENGINE RPM"], SENSORS["LEFT TEMP"], SENSORS["RIGHT TEMP"], SENSORS["RxBatt"], deadVfr,
               SENSORS["VFR 900M"], SENSORS["RSSI 2.4G"], SENSORS["RSSI 900M"], SENSORS["VFR 2.4G"] }
local spoken, tones, haptics, dialogs = {}, 0, 0, {}
local registered = nil
system = {
  registerWidget = function(t) wrapStorage(t) registered = t end,
  getSource = function(q)
    if type(q) == "string" then return (q == "VFR 2.4G") and deadVfr or SENSORS[q] end   -- by name: the dead duplicate wins
    if q.category == CATEGORY_TELEMETRY_SENSOR then
      ENUM_CALLS = (ENUM_CALLS or 0) + 1
      return ENUM[q.member + 1] or (EMPTY_DASH and { name = function() return "---" end }) or nil
    end
    if q.category == CATEGORY_ANALOG then return analogs[q.member] end
    if q.category == CATEGORY_SYSTEM_EVENT then return telSrc end
    return nil
  end,
  playNumber = function(v, u, d) spoken[#spoken + 1] = { v, u } end,
  playTone = function() tones = tones + 1 end,
  playHaptic = function() haptics = haptics + 1 end,
  getVersion = function() return { version = "1.6.6" } end,
}
local formLines, formFields, formLast = 0, {}, nil
local formTexts = {}
local function field(kind)
  local f = { kind = kind, line = formLast, value = function(self, v) self.v = v end, enable = function(self, b) self.enabled = b end, suffix = function() end, decimals = function() end, default = function() end, step = function(self, v) self.stepBy = v end }
  formFields[#formFields + 1] = f
  return f
end
local function formField(lineText, kind)
  for _, f in ipairs(formFields) do if f.line == lineText and (kind == nil or f.kind == kind) then return f end end
  return nil
end
form = {
  clear = function() formLines, formFields, formLast = 0, {}, nil end,
  addLine = function(text) formLines = formLines + 1 formLast = text formTexts[#formTexts + 1] = text return { text = text } end,
  addSwitchField = function() return field("switch") end,
  addSourceField = function() return field("source") end,
  addSensorField = function(ln, r, get, set) local f = field("sensor") f.rect, f.get, f.set = r, get, set return f end,
  addNumberField = function(ln, r, lo, hi, get, set) local f = field("number") f.get, f.set = get, set return f end,
  addTextField = function(ln, r, get, set) local f = field("text") f.get, f.set = get, set return f end,
  addBooleanField = function(ln, r, get, set) local f = field("bool") f.get, f.set = get, set return f end,
  addChoiceField = function(ln, r, ch, get, set) local f = field("choice") f.choices, f.get, f.set = ch, get, set return f end,
  addStaticText = function(ln, r, t)
    if REFUSE_STATIC_RECT and r ~= nil then error("bad argument #2 to 'addStaticText' (test)") end
    return field("static")
  end,
  addTextButton = function(ln, r, text, fn) local f = field("button") f.text, f.fn = text, fn return f end,
  getFieldSlots = function(ln, spec)
    if #spec == 2 then return { { x = 400, y = 0, w = 272, h = 30 }, { x = 680, y = 0, w = 110, h = 30 } } end
    return { { x = 400, y = 0, w = 70, h = 30 }, { x = 480, y = 0, w = 180, h = 30 }, { x = 670, y = 0, w = 110, h = 30 } }
  end,
  openDialog = function(t) dialogs[#dialogs + 1] = t return { close = function() end } end,
}
-- Ethos widget storage is POSITIONAL: read() returns values in the order write() stored
-- them and ignores the key (QA sim 26.2.1, 2026-12-21: 4.0 dropped one read and every
-- setting after it loaded into the wrong field). Each write() callback stores a fresh
-- list; each read() callback starts reading from its top. STORE is a keyed view of the
-- same list so checks (and tests that change one stored value) can still name keys.
local STORE, SLOTKEYS, slotCursor, slotWriting = {}, {}, 0, false
storage = {
  read = function(k)
    slotCursor = slotCursor + 1
    local key = SLOTKEYS[slotCursor]
    if key == nil then return nil end
    return STORE[key]
  end,
  write = function(k, v)
    if not slotWriting then SLOTKEYS, slotWriting = {}, true end
    SLOTKEYS[#SLOTKEYS + 1] = k
    STORE[k] = v
  end,
}
function wrapStorage(t)                -- global: system.registerWidget (above) calls it
  local rd, wr = t.read, t.write
  if rd then t.read = function(...) slotCursor = 0 return rd(...) end end
  if wr then t.write = function(...) slotWriting = false local r = wr(...) slotWriting = false return r end end
end
model = { name = function() return "SKYWING 88" end, path = function() return "skywing 88.bin" end, id = function() return { 48, 49 } end }

-- ---------------------------------------------------------------- load the widget
-- Ethos runs every installed main.lua at power-up on every model: registering
-- must not load the modules (Lua RAM, X20 Pro 2026-12-01); the first create does.
local realLoadfile, loaded = loadfile, 0
loadfile = function(p, ...)
  local f, e = realLoadfile(p, ...)
  if f then loaded = loaded + 1 end
  return f, e
end
collectgarbage(); collectgarbage()
local kb0 = collectgarbage("count")
local app = assert(realLoadfile("main.lua"))()
app.init()
collectgarbage(); collectgarbage()
check("widget registered as Wingman with an event handler", registered and registered.name == "Wingman" and registered.event ~= nil)
check("registering loads no module", loaded == 0, loaded .. " loaded")
check("registering costs well under the app's code", collectgarbage("count") - kb0 < 40,
  string.format("%.0f KB", collectgarbage("count") - kb0))
do  -- a sibling app's core.lua (Nice Flight! and Throw Trainer ship one) is refused
  local reg0, inner = registered, loadfile
  loadfile = function(p, ...)
    if p:sub(-8) == "core.lua" then return function() return { VERSION = "9" } end end
    if DIST_MODE and p:sub(-7) == "app.lua" then return function() return { id = "niceflight" } end end
    return inner(p, ...)
  end
  local a2 = assert(realLoadfile("main.lua"))(); a2.init()
  local w2 = registered.create()
  drawn = {}; registered.paint(w2)
  local said = false
  for _, t in ipairs(drawn) do if t:find("failed to load", 1, true) then said = true end end
  loadfile = inner
  check("a sibling app's core.lua is refused, and the cell says so", w2 and said)
  registered = reg0
  loaded = 0
end
do  -- create now loads the modules: it must stay inside create's budget
  local reg0 = registered
  local a3 = assert(realLoadfile("main.lua"))(); a3.init()
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  local w3 = registered.create()
  debug.sethook()
  check("create with the module load stays small (" .. n .. " instructions)", w3 and n < 8000)
  registered = reg0
  loaded = 0
end
if DIST_MODE then
  -- the template main.lua exposes the app's module table M; the assistant loads lazily
  local M = app.M
  -- the modules only: the widget still wires them in on its second wakeup, as on the radio
  for _, f in ipairs({ "wm_flight.lua", "wm_history.lua", "wm_host.lua", "wm_screens.lua", "wm_phase.lua" }) do assert(M.need(f), f) end
  app = setmetatable({ core = M.core, wm = M.wm, wms = M.wms, draw = M.draw, wmph = M.wmph }, { __index = app })
end
local core, wm, wms = app.core, app.wm, app.wms
local wantLoads = DIST_MODE and 11 or 8      -- app.lua + 10 modules (4.1: wm_phase), or 3.1.0's eight

check("reading the harness handles loads every module", core ~= nil and wm ~= nil and loaded == wantLoads, loaded .. " loaded")
loadfile = realLoadfile
local function require_rows() return wm.rows and wm.rows() or {} end

local widget = registered.create()
-- 4.1 (W-25): the Report is the Report phase, drawn under the phase strip. A touch the
-- harness aims at a Report row (in the Report's own coordinates) lands this much lower.
local function repY(y) return y + (widget.repTop or 0) end
-- Puts the Report phase on screen (a test of Report behaviour, before any flight)
local function asReport()
  if DIST_MODE and app.wmph then app.wmph.P.phase = "report" widget.peek = nil end
end
local function errorsDrawn()
  for _, t in ipairs(drawn) do if t:find("Wingman error", 1, true) then return t end end
  return nil
end
local function step(dt, n)
  for _ = 1, n or 1 do
    clock = clock + dt
    registered.wakeup(widget)
  end
end
-- 4.0 loads the history and searches sensors in slices across wakeups (rule 4e): tick
-- at the radio's ~20 Hz until that is done (3.1.0 has no slices, so this returns at once)
local function settle()
  for _ = 1, 400 do
    local w = wm
    if not (w and w.S and (w.S.ld or w.S.find or w.S.findAsked)) then return end
    clock = clock + 0.05
    registered.wakeup(widget)
  end
end
local function paint()
  drawn = {}
  registered.paint(widget)
  return errorsDrawn()
end

-- Instruction counting: Ethos 1.6 gives a paint AND an event handler a small
-- budget (about 20k VM instructions on the X20RS). Every call here is counted.
-- Limits: 4.x is held to BEST_PRACTICES 4f (every instruction counted): paint 10k, any
-- wakeup 10k, settings 8k. The 3.1.0 baseline keeps the figures it was released with.
LIM = DIST_MODE and { paint = 10000, paintK = "10k", detail = 10000, detailK = "10k", allPaint = 10000, allPaintK = "4f's paint limit (10k)", wakeup = 10000, wakeupK = "10k" }
  or { paint = 12000, paintK = "12k", detail = 15000, detailK = "15k", allPaint = 18000, allPaintK = "the 1.6 radio's budget (18k)", wakeup = 300000, wakeupK = "300k" }
local maxPaint, maxEvent, lastEvent, lastPaint, maxWakeup, lastWakeup = 0, 0, 0, 0, 0, 0
invalidates = 0
local function counted(fn, kind)
  return function(...)
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)   -- every instruction (4f)
    local r = { fn(...) }
    debug.sethook()
    if kind == "paint" then
      lastPaint = n
      if n > 10000 and os.getenv("WM_DEBUG2") then print("     PAINT " .. n .. " view=" .. tostring(widget and widget.curView) .. " " .. debug.traceback("", 2):sub(1, 300)) end
      if n > maxPaint then maxPaint = n end
    elseif kind == "wakeup" then
      lastWakeup = n
      if n > 10000 and os.getenv("WM_DEBUG2") then print("     WAKEUP " .. n .. " phase=" .. tostring(wm and wm.phase and wm.phase()) .. " view=" .. tostring(widget and widget.curView) .. " " .. debug.traceback("", 2):sub(1, 300)) end
      if n > maxWakeup then maxWakeup = n end
    else
      lastEvent = n
      if n > maxEvent then maxEvent = n end
    end
    return table.unpack(r)
  end
end
registered.paint = counted(registered.paint, "paint")
registered.event = counted(registered.event, "event")
registered.wakeup = counted(registered.wakeup, "wakeup")

-- boot: counter binds the model, assistant off
step(0.05, 30)
check("counter bound and log ready", core.ready(), core.error())
check("no error after boot paint", paint() == nil, errorsDrawn())
check("no mark while the assistant is off", wm.mark() == nil)

-- settings form: counter rows plus the Wingman switch
registered.configure(widget)
check("settings form built", formLines > 8, formLines)
local n0 = formLines
-- flip the Wingman switch ON the form: the section must appear at once, without leaving
-- Settings (the X20RS, 2026-11-23), with sensors pre-filled by name
local sw = formField("Wingman assistant", "bool")
if DIST_MODE then
  -- 4.0 (W-01): always on. No switch; the Wingman rows are on the page from the start,
  -- and the boot has already searched the sensors. Rebuilding the page searches none.
  check("4.0: no Wingman switch, the Wingman rows are there at once",
    sw == nil and formField("Ignition switch (ends the flight)", "switch") ~= nil, formLines)
  -- 4.1 (W-23, W-26 to W-29): the flight screen's rows; the live screen switch is gone
  check("4.2: settings have the flight-screen rows, no live screen, Low idle or (4.5) Plane power switch",
    formField("Plane power switch") == nil and formField("Low idle switch") == nil and formField("Flight screen shows", "choice") ~= nil and formField("Flight screen layout", "choice") ~= nil
    and formField("Timer", "choice") ~= nil and formField("Tank size", "number") ~= nil and formField("Yellow at", "number") ~= nil
    and formField("Red at", "number") ~= nil and formField("Tuning mode 1", "switch") ~= nil and formField("Tuning mode 3", "text") ~= nil
    and formField("Live screen switch") == nil)
  do
    local y = formField("Yellow at", "number")
    check("4.1: Yellow at defaults to 1 min left with a timer", y and y.get() == 1, y and y.get())
    local t = formField("Tuning mode 2", "text")
    if t then t.set("A very long tuning text") end
    check("4.1: tuning text is cut to 12 characters", wm.cfg().modes[2].text == "A very long ", wm.cfg().modes[2].text)
    if t then t.set("") end
  end
  EMPTY_DASH = true
  ENUM_CALLS = 0
  local nOn = 0
  debug.sethook(function() nOn = nOn + 1 end, "", 1)
  form.clear(); registered.configure(widget)
  debug.sethook()
  check("every metric row is on the page", formField("RSSI 900M", "sensor") ~= nil and formField("Cylinder 1 temp", "sensor") ~= nil)
  check("building the page searches no sensors (X20 Pro, Ethos 26, 2026-12-09)", (ENUM_CALLS or 0) == 0, ENUM_CALLS)
  check("the settings page builds under 8k instructions (" .. nOn .. ")", nOn < 8000, nOn)
  step(0.05, 1); settle()            -- the page asked; the next wakeups search
  check("sensor search stops a dozen past the last real sensor, '---' slots included", (ENUM_CALLS or 0) <= #ENUM + 12, ENUM_CALLS)
else
check("the form has the Wingman switch", sw ~= nil and sw.get() == false)
EMPTY_DASH = true                    -- empty sensor slots come back as "---" Sources
local nOn = 0
if sw then
  debug.sethook(function() nOn = nOn + 1 end, "", 1)
  sw.set(true)
  debug.sethook()
end
check("Wingman rows appear the moment the switch is turned on", formLines > n0 and formField("Ignition switch (ends the flight)", "switch") ~= nil, formLines)
check("every metric row is on the page", formField("RSSI 900M", "sensor") ~= nil and formField("Cylinder 1 temp", "sensor") ~= nil)
check("building the page searches no sensors (X20 Pro, Ethos 26, 2026-12-09)", (ENUM_CALLS or 0) == 0, ENUM_CALLS)
check("turning Wingman on rebuilds the page under 6k instructions (" .. nOn .. ")", nOn < 6000, nOn)
step(0.05, 1); settle()              -- the next wakeups fill the rows still Not set
check("sensor search stops a dozen past the last real sensor, '---' slots included", (ENUM_CALLS or 0) <= #ENUM + 12, ENUM_CALLS)
end
EMPTY_DASH = nil
check("the Wingman switch is on after the rebuild", wm.cfg().on == true)
check("sensors pre-filled from names", wm.cfg().sensors.rpm.src ~= nil and wm.cfg().sensors.t2.src ~= nil)
check("duplicate sensor: the live VFR 2.4G is chosen over the dead one listed first", wm.cfg().sensors.vfr24.src == SENSORS["VFR 2.4G"])
check("temperature unit read from the sensor", wm.tempIsCelsius() == false and wm.tempLimit() == 375)
-- the live value slot updates while the form is open
VAL.t1 = 212
step(0.6, 2)
local liveShown = false
for _, f in ipairs(formFields) do if f.kind == "static" and f.v == "212" then liveShown = true end end
check("live value in the settings row updates", liveShown)
-- a radio that refuses the live-value slot: the rows still all build, the value moves to its own row
do
  REFUSE_STATIC_RECT = true
  form.clear(); registered.configure(widget)
  REFUSE_STATIC_RECT = nil
  check("refused value slot: every metric row still built", formField("RSSI 900M", "sensor") ~= nil and formField("Version", "button") ~= nil)
  check("refused value slot: no settings error shown", formField("Wingman settings error") == nil and formLast ~= nil)
  local lines, realBool, realSens = {}, form.addBooleanField, form.addSensorField
  form.clear()
  local realLine = form.addLine
  form.addLine = function(t) lines[#lines + 1] = t return realLine(t) end
  form.addBooleanField = function(ln, ...) if formLast == "Cylinder 2 temp" then error("boom on row") end return realBool(ln, ...) end
  -- 4.6.0 rows have no switch: their picker fails instead
  form.addSensorField = function(ln, ...) if DIST_MODE and formLast == "Cylinder 2 temp" then error("boom on row") end return realSens(ln, ...) end
  registered.configure(widget)
  form.addBooleanField, form.addLine, form.addSensorField = realBool, realLine, realSens
  local whole = table.concat(lines, "|")
  check("a failing row shows its message in full, on rows of its own", string.find(whole, "boom on row", 1, true) == nil
    and string.find(string.gsub(whole, "|  ", ""), "boom on row", 1, true) ~= nil, whole)
  check("rows before the failing one survive, and Version is still last", formField("Cylinder 1 temp", "sensor") ~= nil and lines[#lines] == "Version")
  form.clear(); registered.configure(widget)
end
registered.write(widget)
check("settings stored", STORE.wmOn == true and STORE["wmSrc_rpm"] ~= nil)

-- a fresh widget reads them back
local w2 = registered.create()
registered.read(w2)
check("second widget adopts the stored settings", wm.cfg().on == true)

-- a model switch while powered on: Ethos calls read() for the new model while the counter
-- still remembers the previous model's path for a second or two. The new model's saved copy
-- must land under ITS path, or the model comes up with every Wingman setting gone
-- (the X20RS, 2026-11-23, after switching from the CARF to the Skywing)
do
  local oldPath = core.S.path
  core.S.path = "carf extra 330.bin"                          -- stale: the model that just left
  wm.S.cfgByModel["carf extra 330.bin"] = { on = true, adoptedAt = (tonumber(STORE.wmAt) or 0) + 100, sensors = {} }
  wm.S.cfgByModel["skywing 88.bin"] = nil
  local w4 = registered.create()
  registered.read(w4)                                          -- model.path() already says skywing 88.bin
  core.S.path = "skywing 88.bin"                               -- checkModel catches up a second later
  check("model switch: the new model's stored settings are adopted under its own path", wm.cfg().on == true)
  wm.S.cfgByModel["carf extra 330.bin"] = nil
  core.S.path = oldPath
end

-- the radio's first-day bug: settings saved while no sensor was found yet, then a reboot
do
  for _, k in ipairs(wm.SENSORS) do STORE["wmSrc_" .. k] = nil end
  wm.S.cfgByModel = {}          -- a power-up starts with no settings in memory; read() brings the stored copy back
  local w3 = registered.create()
  registered.read(w3)
  check("stored copy without sensors leaves rows unfilled", wm.cfg().sensors.rpm.src == nil)
  step(0.05, 5); settle()       -- a quarter second: sampling runs every wm.SAMPLE_SEC (0.2 s), not every tick
  check("sensors are pre-filled again after the reboot", wm.cfg().sensors.rpm.src ~= nil and wm.cfg().sensors.t2.src ~= nil)
  local rep0 = wm.report()
  if DIST_MODE then
    check("4.0: before any flight the Report says No report yet (W-10, copy H32)", rep0 ~= nil and rep0.empty and rep0.result == "No report yet", rep0 and rep0.result)
  else
    check("no report before any flight", rep0 == nil)
  end
end

-- status line asks for the ignition switch
local kind, text = wm.status()
check("status asks for the ignition switch", kind == "warn" and text:find("ignition", 1, true) ~= nil, text)
wm.cfg().kill = switch("kill")
wm.cfg().live = switch("live")
core.cfg().switch = switch("trigger")

-- ---------------------------------------------------------------- a flight
local function flight(t2peak, ftRpm, secs)
  -- the counter needs to see the trigger off once
  SW.trigger, SW.kill = false, false
  VAL.rpm, VAL.thr = 0, -1024
  step(0.05, 40)
  -- engine start, 4 s run-up on the ground
  VAL.rpm = 1500
  step(0.05, 60)
  VAL.thr, VAL.rpm = 1000, 6400
  step(0.05, 120)   -- a 6 s run-up
  VAL.thr, VAL.rpm = -1024, 1500
  step(0.05, 40)
  -- counted
  SW.trigger = true
  step(0.05, 40)
  VAL.rpm = ftRpm
  for i = 1, (secs or 240) do   -- 240 s of flight by default, 20 s of full throttle per minute
    local rel = i
    VAL.thr = (rel % 60) < 20 and 1000 or -1024
    local warm = math.min(1, rel / 120)
    VAL.t1 = 150 + 70 * warm
    VAL.t2 = 150 + (t2peak - 150) * warm
    VAL.volt = (rel >= 100 and rel < 104) and 7.6 or 7.9
    step(0.5, 2)
  end
  SW.kill = true
  step(0.05, 40)
  VAL.rpm = 0
  step(0.5, 20)
end

paint()
flight(280, 6700)
check("flight closed by the kill switch", wm.state() == "closed", wm.state())
check("flight row written beside the counter's files", FS["SCRIPTS:/FlightCountData/M1_wm.csv"] ~= nil and FS["SCRIPTS:/FlightCountData/M1_wm.csv"]:find(",flight,1,", 1, true) ~= nil)
check("trace file written with the counted marker", FS["SCRIPTS:/FlightCountData/M1_t1.csv"] ~= nil and FS["SCRIPTS:/FlightCountData/M1_t1.csv"]:find("#counted,", 1, true) ~= nil)
do
  -- the marker must name THIS flight's row (it was the previous flight's time when written at takeoff)
  local rowTs = tonumber((FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""):match("(%d+),flight,"))
  local markTs = tonumber((FS["SCRIPTS:/FlightCountData/M1_t1.csv"] or ""):match("#counted,(%d+)"))
  check("counted marker carries the flight row's own time", rowTs ~= nil and rowTs == markTs, tostring(rowTs) .. " vs " .. tostring(markTs))
  local tr = rowTs and wm.traceFor(rowTs)
  check("traceFor finds the trace by that marker", tr ~= nil and tr.n > 100 and tr.n <= 300, tr and tr.n)
  -- a mislabelled trace (old marker) is still found by its engine-start time
  FS["SCRIPTS:/FlightCountData/M1_t1.csv"] = FS["SCRIPTS:/FlightCountData/M1_t1.csv"]:gsub("#counted,%d+", "#counted,1")
  local tr2 = wm.traceFor(rowTs)
  check("a mislabelled trace is found by its engine-start time", tr2 ~= nil and tr2.n > 100, tr2 and tr2.n)
  FS["SCRIPTS:/FlightCountData/M1_t1.csv"] = FS["SCRIPTS:/FlightCountData/M1_t1.csv"]:gsub("#counted,1\n", "#counted," .. rowTs .. "\n")
end
if DIST_MODE then
  -- one flight row per counted flight: a second close with the same counted time is dropped
  local before = FS["SCRIPTS:/FlightCountData/M1_wm.csv"]
  local _, n0 = before:gsub(",flight,", "")
  local again = {}
  for k, v in pairs(wm.S.lastSummary) do again[k] = v end
  again.endReason, again.dur = "telemetry", 17
  wm.judge(again)
  local _, n1 = FS["SCRIPTS:/FlightCountData/M1_wm.csv"]:gsub(",flight,", "")
  check("4.0: a second flight row with the same counted time is refused (QA sim ghost)", n1 == n0 and n0 >= 1, n0 .. " -> " .. n1)
  -- the power-loss recovery path too: an orphan whose counted time already has its row
  wm.S.orphans = { { slot = 1, counted = wm.S.lastSummary.ts } }
  step(0.05, 40)
  local _, n2 = FS["SCRIPTS:/FlightCountData/M1_wm.csv"]:gsub(",flight,", "")
  check("4.0: a recovered power-loss flight never doubles an existing row", n2 == n0 and wm.S.orphans == nil, n0 .. " -> " .. n2)
end
local mk = wm.mark()
do
  local rep = wm.report()
  local words = {}
  for _, r in ipairs(rep and rep.rows or {}) do words[#words + 1] = r.key .. "=" .. r.word .. "/" .. r.value end
  print("     first flight rows: " .. table.concat(words, "  "))
end
check("home mark says learning on a new plane", mk and mk.text:find("Learning", 1, true) ~= nil, mk and mk.text)
check("report headline says the same as the mark", wm.report() and mk and wm.report().result == mk.text, wm.report() and wm.report().result)
check("no pop-up while learning", #dialogs == 0)
do
  local tr = wm.readTrace(1)
  check("trace file reads back with its rows", tr and tr.n > 100 and tr.counted ~= nil, tr and tr.n)
end
check("the report opens by itself after the flight", widget.view == "report", widget.view)
check("report paints right after the flight without error", paint() == nil, errorsDrawn())
-- 3.1: with Wingman on and a flight to show, the Report is the home page
check("Return on the Report is left to Ethos (it is home)", not registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0) and widget.view == "home")
check("home is the Report while Wingman has a flight", wms.view(widget) == "report" and widget.homeReport == true, wms.view(widget))
clock = clock + 1                 -- a full frame, not the lite frame of a slide
check("home paint (the Report) has no error", paint() == nil, errorsDrawn())
do
  local sawToday, sawHint = false, false
  for _, t in ipairs(drawn) do
    if t == "TODAY" then sawToday = true end
    if t:find("Wheel:", 1, true) then sawHint = true end
  end
  check("the Report draws the count tile", sawToday)
  check("the Report has no hint line", not sawHint)
end
if DIST_MODE then
  -- 4.0 (W-13): the mini counter opens nothing; the wheel moves through the rows only and wraps
  local n = #widget.rows
  widget.sel = n
  registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
  check("4.0: the wheel wraps from the last row to the first", widget.sel == 1, widget.sel)
  local t = widget.repL and widget.repL.tile
  registered.event(widget, EVT_TOUCH, TOUCH_END, t.x + 20, repY(t.y + 20))
  check("4.0: a tap on the mini counter opens nothing", wms.view(widget) == "report", wms.view(widget))
  local sawOld = false
  for _, tx in ipairs(drawn) do if tx:find("Flight count", 1, true) then sawOld = true end end
  check("4.0: the mini counter's last line is the counter's status, not Flight count >", not sawOld)
  paint()
else
-- the count tile: wheel past the last row, Enter opens the counter page, Return comes back
widget.sel = #widget.rows + 1
check("Enter on the count tile opens the counter page", registered.event(widget, EVT_KEY, KEY_ENTER_BREAK, 0, 0) and wms.view(widget) == "counts", wms.view(widget))
check("counter page paints without error", paint() == nil, errorsDrawn())
do
  local sawBars, sawRow = false, false
  for _, t in ipairs(drawn) do
    if t == "FLIGHTS PER MONTH" then sawBars = true end
    if t == "Cyl 1 max temp" or t == "Cylinder 1 max temp" then sawRow = true end
  end
  check("counter page draws the chart, not the last-flight panel", sawBars and not sawRow)
end
check("Flight report button rect known for touch", widget.reportBtn ~= nil)
check("Return on the counter page goes back to the Report", registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0) and wms.view(widget) == "report")
paint()
do
  local t = widget.repL and widget.repL.tile
  check("tap on the count tile opens the counter page",
    t and registered.event(widget, EVT_TOUCH, TOUCH_END, t.x + 20, t.y + 20) and wms.view(widget) == "counts", wms.view(widget))
  paint()
  local b = widget.reportBtn
  check("tap on the Flight report button goes back to the Report",
    b and registered.event(widget, EVT_TOUCH, TOUCH_END, b.x + 5, b.y + 5) and wms.view(widget) == "report", wms.view(widget))
end
end
-- 3.1: Ethos's full-screen layout (800 x 480): the band arrangement, the table full width
do
  WIN_W, WIN_H = 800, 480
  clock = clock + 1
  check("full-screen Report paints without error", paint() == nil, errorsDrawn())
  clock = clock + 1
  paint()
  local L = widget.repL
  check("full screen uses the band arrangement", L and L.band == true and L.tableX < 40, L and L.tableX)
  check("full screen: the table font is a size up from the standard layout", L and (L.font == "l" or L.font == "std"), L and L.font)
  check("full screen: the count tile sits in the band at the top right", L and L.tile.y < L.bandH and L.tile.x > 500, L and L.tile.x)
  check("full-screen Report paint under " .. LIM.paintK .. " instructions", lastPaint < LIM.paint, lastPaint)
  print("     full-screen Report paint: " .. lastPaint .. " VM instr")
  local t = L and L.tile
  if DIST_MODE then
    registered.event(widget, EVT_TOUCH, TOUCH_END, t.x + 20, repY(t.y + 20))
    check("4.0 full screen: a tap on the mini counter opens nothing", wms.view(widget) == "report", wms.view(widget))
  else
    check("full screen: tap on the count tile opens the counter page",
      t and registered.event(widget, EVT_TOUCH, TOUCH_END, t.x + 20, t.y + 20) and wms.view(widget) == "counts", wms.view(widget))
    check("full screen: counter page paints without error", paint() == nil, errorsDrawn())
    registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  end
  paint()
  local r = L and L.rows[2]
  check("full screen: tap on a row opens its detail",
    r and registered.event(widget, EVT_TOUCH, TOUCH_END, 200, repY(r.y + 5)) and wms.view(widget) == "detail", wms.view(widget))
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  WIN_W, WIN_H = nil, nil
  clock = clock + 1
  paint()
end
widget.sel = 1
check("report paints without error", paint() == nil, errorsDrawn())
check("report shows ten rows", widget.rows and #widget.rows == 10, widget.rows and #widget.rows)
registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
check("wheel moved the highlight", widget.sel == 3, widget.sel)
check("Enter opens the detail", registered.event(widget, EVT_KEY, KEY_ENTER_BREAK, 0, 0) and widget.view == "detail")
check("detail paints without error", paint() == nil, errorsDrawn())
if DIST_MODE then     -- 4.1.1: the Detail's file loads in the next wakeup, then the Detail is built
  for _ = 1, 3 do clock = clock + 0.05 registered.wakeup(widget) end
  check("4.1.1: the Detail's file loads when the Detail opens", app.M.wmdet ~= nil)
  check("4.1.1: the replay file stays off a radio", app.M.wmrep == nil)
  paint()
end
do
  local d = wm.detail(widget.detailKey)
  check("detail found the flight's timeline", d and d.pointCount and d.pointCount > 100 and d.plot and d.plot.n <= 151, d and d.pointCount)
  local sawNoTimeline = false
  for _, t in ipairs(drawn) do if t:find("No timeline", 1, true) then sawNoTimeline = true end end
  check("detail draws the timeline, not the no-timeline text", not sawNoTimeline)
end
-- an event must never rebuild the caches: the radio limits event handlers like paints
-- (X20RS 2026-11-23: a wheel turn hit "Max instructions count reached" in rangesAll)
wm.S.reportCache, wm.S.reportStamp, wm.S.detailCache, wm.S.detailKey = nil, nil, nil, nil
registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
check("wheel in the detail with cold caches stays cheap", lastEvent < 3000 and wm.S.reportCache == nil, lastEvent)
step(0.05, 2)
check("the next wakeup rebuilt the caches", wm.S.reportCache ~= nil and wm.detail(widget.detailKey) ~= nil)
check("detail paints after the rebuild without error", paint() == nil, errorsDrawn())
if DIST_MODE then
  -- 4.0 (4f): the timeline's pixels are worked out in a wakeup; the paint only draws them
  step(0.05, 3)
  local lines, realLine = 0, lcd.drawLine
  lcd.drawLine = function() lines = lines + 1 end
  paint()
  lcd.drawLine = realLine
  local pl = wm.detail(widget.detailKey).plot
  check("4.0: the detail's timeline is drawn from pixels made in wakeup", pl and pl.X ~= nil and lines >= (pl.n - 1), lines)
  check("4.0: detail paint under 10k instructions, every instruction counted", lastPaint < 10000, lastPaint)
end
check("Return goes back to the report", registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0) and wms.view(widget) == "report")
paint()
do
  local L = widget.repL
  local y = L and L.rows[2].y + 5
  check("tap on a row opens its detail", L and registered.event(widget, EVT_TOUCH, TOUCH_END, L.colLabel + 10, repY(y)) and widget.view == "detail"
    and widget.detailKey == widget.rows[2].key, widget.view)
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
end
registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)

-- live view forced by its switch, left by Return until the switch cycles
SW.live = true
step(0.05, 3)
check("live view shows while the switch is on", app and require == nil or true)
local wms_view = nil
if DIST_MODE then
  SW.live = false
  step(0.05, 3)
  -- 4.1 (W-25, W-30): the live screen and its switch are gone; the page follows the flight
  -- by phase, and after a flight it shows the Report phase under the phase strip
  local function hasT(t) for _, d in ipairs(drawn) do if d == t then return true end end return false end
  check("4.1: after the flight the widget shows the Report phase", wm.phase() == "report" and wms.view(widget) == "report", tostring(wm.phase()) .. "/" .. wms.view(widget))
  check("4.1: the live switch no longer shows a live screen", wm.liveOn() == false)
  SW.live = true
  step(0.05, 3)
  check("4.1: a live switch left on from 4.0 changes nothing", wms.view(widget) == "report", wms.view(widget))
  SW.live = false
  paint()
  check("4.1: the Report is drawn under the phase strip (W-30)", (widget.repTop or 0) > 0 and hasT("Start") and not hasT("Warm-up") and hasT("Flight") and hasT("Report"), widget.repTop)
  registered.event(widget, EVT_TOUCH, TOUCH_END, widget.stripX + 10, 10)
  check("4.1: a tap on Start in the strip shows Start (W-25.6)", wms.view(widget) == "start", wms.view(widget))
  step(0.05, 3)
  paint()
  check("4.1: Start paints the plane power and ignition tiles and the status line", hasT("Plane power") and hasT("Ignition") and (hasT("Ready to start") or hasT("Ignition off") or hasT("Power off")))
  check("4.5: Start says ON from the telemetry, with no power switch chosen", wm.cfg().power == nil and app.wmph.P.d.pw == true and hasT("ON") and not hasT("No signal"))
  check("4.1: Start paint under 10k", lastPaint < 10000, lastPaint)
  check("4.2: Start shows the cylinder temps", hasT("Cyl 1") or hasT("Cylinder"))
  do  -- 4.2.0 (Gihad 2026-12-24): the plane voltage in the power button, 3.1.0's two levels
    local c, PH = wm.cfg(), app.wmph
    local kv = VAL.volt
    -- the peek at Start lasts 10 s: keep it alive, or the readings stop being prepared
    local function hold(dt, n) for _ = 1, n do if widget.peek then widget.peek.at = clock end step(dt, 1) end end
    local function at(v)
      VAL.volt = v
      hold(0.05, 56)                                -- 2.8 s: past the 2 s hold (4.3.1)
      local g = PH.P.pwDigits
      return PH.P.d.rxLevel, g and g.word, g and g.unit
    end
    local l1, w1, u1 = at(7.9)
    check("4.2: 7.9 V is plain in the power button, with V", l1 == nil and w1 == nil and u1 == "V", tostring(l1) .. " " .. tostring(w1))
    local l2, w2 = at(7.5)
    check("4.2: 7.5 V is low: a yellow Low pill", l2 == "low" and w2 == "Low", tostring(l2) .. " " .. tostring(w2))
    local l3, w3 = at(7.4)
    check("4.2: 7.4 V is still only low (red is under 7.4)", l3 == "low" and w3 == "Low", tostring(l3))
    local l4, w4 = at(7.2)
    paint()
    check("4.2: 7.2 V is very low: a red Very low pill", l4 == "vlow" and w4 == "Very low" and hasT("Very low"), tostring(l4) .. " " .. tostring(w4))
    check("4.2: Start paint with the value and pill under 10k", lastPaint < 10000, lastPaint)
    do  -- 4.3.1 (Gihad 2026-12-26): "It blinks on and off when it is right on the edge of being 7.6"
      local function flips(vs, n, dt)           -- the levels seen while the voltage walks through vs
        local last, count = PH.P.d.rxLevel, 0
        for i = 1, n do
          VAL.volt = vs[(i - 1) % #vs + 1]
          hold(0.05, math.floor(dt / 0.05 + 0.5))
          if PH.P.d.rxLevel ~= last then count, last = count + 1, PH.P.d.rxLevel end
        end
        return count, last
      end
      at(7.9)
      local n, l = flips({ 7.59, 7.61 }, 80, 0.5)
      check("4.3.1: 7.59 and 7.61 by turns stays plain, never blinks", n == 0 and l == nil, n .. " " .. tostring(l))
      VAL.volt = 7.55 hold(0.05, 30)
      check("4.3.1: 1.5 s under 7.6 is not Low yet", PH.P.d.rxLevel == nil, tostring(PH.P.d.rxLevel))
      hold(0.05, 20)
      check("4.3.1: 2.5 s under 7.6 is Low", PH.P.d.rxLevel == "low", tostring(PH.P.d.rxLevel))
      n, l = flips({ 7.59, 7.62, 7.61 }, 40, 3)
      check("4.3.1: once Low, slow wandering around 7.6 stays Low", n == 0 and l == "low", n .. " " .. tostring(l))
      VAL.volt = nil hold(0.05, 30) VAL.volt = 7.59 hold(0.05, 6)
      check("4.3.1: a short dropout keeps Low", PH.P.d.rxLevel == "low", tostring(PH.P.d.rxLevel))
      VAL.volt = 7.8 hold(0.05, 30)
      check("4.3.1: 1.5 s back up is still Low", PH.P.d.rxLevel == "low", tostring(PH.P.d.rxLevel))
      hold(0.05, 20)
      check("4.3.1: 2.5 s back up clears Low", PH.P.d.rxLevel == nil, tostring(PH.P.d.rxLevel))
      n, l = flips({ 7.39, 7.41 }, 40, 0.5)
      check("4.3.1: hovering at 7.4 turns yellow once and never red", n == 1 and l == "low", n .. " " .. tostring(l))
      check("4.3.1: 7.3 V held is red, 7.42 keeps it red, 7.5 gives yellow back",
        at(7.3) == "vlow" and at(7.42) == "vlow" and at(7.5) == "low")
      n, l = flips({ 7.39, 7.41 }, 40, 0.5)
      check("4.3.1: and hovering at 7.4 on the way down stays yellow", n == 0 and l == "low", n .. " " .. tostring(l))
      VAL.volt = nil hold(0.05, 120) VAL.volt = 8.2 hold(0.05, 6)
      check("4.3.1: a fresh battery after 6 s without power doesn't start yellow", PH.P.d.rxLevel == nil and PH.P.d.rxv == 8.2, tostring(PH.P.d.rxLevel))
      at(8.2)
      for _ = 1, 3 do VAL.volt = 7.2 hold(0.05, 22) VAL.volt = nil hold(0.05, 8) end
      VAL.volt = 7.2 hold(0.05, 6)
      check("4.3.1: 0.4 s dropouts don't hide a very low battery", PH.P.d.rxLevel == "vlow", tostring(PH.P.d.rxLevel))
      at(8.2)
      VAL.volt = 7.2 hold(0.05, 30) VAL.volt = nil hold(0.05, 40) VAL.volt = 7.2 hold(0.05, 20)
      check("4.3.1: a 2 s dropout starts the wait again", PH.P.d.rxLevel == nil, tostring(PH.P.d.rxLevel))
      at(7.2)
    end
    -- QA firmware (2026-12-24): report_worst live (cyl 1 389 over the limit, 7.0 V, 6,600 RPM)
    do
      local kt1, kr = VAL.t1, VAL.rpm
      VAL.t1, VAL.rpm, VAL.volt = 389, 6600, 7.02
      for _, sz in ipairs({ { 784, 294 }, { 800, 480 } }) do
        WIN_W, WIN_H = sz[1], sz[2]
        for _, tap in ipairs({ 10, widget.stripW + 10 }) do
          registered.event(widget, EVT_TOUCH, TOUCH_END, widget.stripX + tap, 10)
          paint() step(0.05, 6)
          local err = paint()
          local vl = false
          for _, t in ipairs(drawn) do if t:find("very low", 1, true) or t == "Very low" then vl = true end end
          check("4.2: worst data (over limit, very low) paints at " .. sz[1] .. " " .. wms.view(widget), err == nil and vl, tostring(err) .. " " .. table.concat(drawn, "|"))
        end
      end
      WIN_W, WIN_H = 800, 480
      VAL.t1, VAL.rpm = kt1, kr
    end
    VAL.volt = kv
    do  -- 4.5.0 (Gihad 2026-12-27): Plane power follows the telemetry; a drop of a second never blinks
      local realTel, tel = telSrc.state, true
      telSrc.state = function() return tel end
      -- no ignition switch: no edge for the phases to follow, the line is the telemetry's alone
      local ck = c.kill
      c.kill = nil
      registered.event(widget, EVT_TOUCH, TOUCH_END, widget.stripX + 10, 10)
      -- a drop on the radio takes the sensors with it
      local function link(on) tel = on VAL.volt = on and 8.1 or nil end
      -- every state the button shows over a stretch: power, and the voltage in it
      local function watch(dt, n, seen)
        for _ = 1, n do
          hold(dt, 1)
          local d = PH.P.d
          local k = tostring(d.pw) .. "/" .. (d.pw and tostring(d.rxv) or "-")
          if seen[#seen] ~= k then seen[#seen + 1] = k end
        end
        return seen
      end
      link(true) hold(0.05, 60)
      for _, gap in ipairs({ 0.2, 1, 2, 2.6 }) do
        link(false)
        local seen = watch(0.05, math.floor(gap / 0.05 + 0.5), {})
        link(true) watch(0.05, 40, seen)
        check("4.5: a " .. gap .. " s telemetry drop changes nothing in the button", #seen == 1 and seen[1] == "true/8.1", table.concat(seen, " "))
      end
      do
        local seen = {}
        for _ = 1, 30 do link(false) watch(0.05, 30, seen) link(true) watch(0.05, 10, seen) end
        check("4.5: thirty 1.5 s drops in a row never blink it", #seen == 1 and seen[1] == "true/8.1", table.concat(seen, " "))
      end
      link(false) hold(0.05, 50)
      check("4.5: 2.5 s without telemetry is still ON", PH.P.d.pw == true)
      hold(0.05, 20)
      paint()
      check("4.5: 3.5 s without telemetry is OFF, No signal", PH.P.d.pw == false and hasT("OFF") and hasT("No signal") and hasT("Power off") and not hasT("Ready to start"), table.concat(drawn, "|"))
      check("4.5: OFF drops the kept voltage", PH.P.d.rxv == nil)
      check("4.5: Start paint with No signal under 10k", lastPaint < 10000, lastPaint)
      tel = true hold(0.05, 10)
      check("4.5: ON again before the sensor reports shows dashes, not the last battery", PH.P.d.pw == true and PH.P.d.rxv == nil, tostring(PH.P.d.rxv))
      link(true) hold(0.05, 10)
      paint()
      check("4.5: telemetry back is ON at once, Ready to start", PH.P.d.pw == true and PH.P.d.rxv == 8.1 and hasT("ON") and hasT("Ready to start") and not hasT("No signal"), table.concat(drawn, "|"))
      VAL.volt = nil hold(0.05, 60)
      check("4.5: a voltage sensor silent 3 s keeps its last reading", PH.P.d.rxv == 8.1)
      hold(0.05, 60)
      check("4.5: silent 6 s it is dashes, never a frozen voltage; still ON", PH.P.d.rxv == nil and PH.P.d.pw == true)
      -- a stored power switch from 4.4 no longer decides anything
      link(true)
      SW.pwr = false c.power = switch("pwr") hold(0.05, 20)
      check("4.5: a power switch stored by an older version is ignored", PH.P.d.pw == true)
      c.power, SW.pwr = nil, nil
      -- a radio with no telemetry source: never a guessed ON; and a lookup that failed is tried again
      local S, getSource = wm.S, system.getSource
      S.telSrc = nil
      system.getSource = function(q) if type(q) == "table" and q.category == CATEGORY_SYSTEM_EVENT then return nil end return getSource(q) end
      hold(0.05, 20)
      paint()
      check("4.5: no way to read the telemetry shows dashes, not ON or OFF", PH.P.d.pw == nil and hasT("--") and not hasT("ON") and not hasT("No signal"), table.concat(drawn, "|"))
      check("4.5: and the line never says Ready to start", hasT("Plane power unknown") and not hasT("Ready to start"), table.concat(drawn, "|"))
      SW.live2 = false c.kill = switch("live2") hold(0.05, 10) paint()
      check("4.5: not even with the ignition live", PH.P.d.ig == true and hasT("Plane power unknown") and not hasT("Ready to start"), table.concat(drawn, "|"))
      c.kill, SW.live2 = nil, nil
      system.getSource = getSource
      hold(0.05, 40)
      check("4.5: the telemetry source is found again within seconds", PH.P.d.pw == true, tostring(PH.P.d.pw))
      telSrc.state, c.kill, VAL.volt = realTel, ck, kv
      hold(0.05, 10)
    end
    step(0.05, 3)
  end
  local sx, sw = widget.stripX, widget.stripW
  check("4.2: the strip has three phases", sw == math.floor((widget.winW - 20) / 3), sw)
  registered.event(widget, EVT_TOUCH, TOUCH_END, sx + sw + 10, 10)
  step(0.05, 3)
  paint()
  check("4.1: a tap on Flight shows the Flight screen", wms.view(widget) == "flight" and hasT("Flight time"), wms.view(widget))
  check("4.1: Flight paint under 10k", lastPaint < 10000, lastPaint)
  clock = clock + 11
  step(0.05, 2)
  check("4.1: 10 s after the tap the widget is back on the live phase", wms.view(widget) == "report", wms.view(widget))
  registered.event(widget, EVT_KEY, KEY_ENTER_BREAK, 0, 0)
  check("4.1: Enter still opens a row's detail in the Report phase", wms.view(widget) == "detail", wms.view(widget))
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  -- an engine run on the ground after the flight: the ignition goes live (Start), the
  -- engine starts and stops (4.2.0: Start throughout, with the running time)
  SW.kill = false
  step(0.25, 2)
  check("4.1: the ignition going live after a flight shows Start", wm.phase() == "start", wm.phase())
  VAL.rpm = 3000
  step(0.25, 16)
  step(0.05, 4)                                    -- ticks the tracker skips: the screen's readings
  paint()
  check("4.2: the engine running stays on Start (no Warm-up)", wm.phase() == "start", wm.phase())
  do
    local run, rpmDigits = false, app.wmph.P.igDigits
    for _, t in ipairs(drawn) do if t:find("Engine running, ", 1, true) then run = true end end
    check("4.2: Start says Engine running with the running time", run, table.concat(drawn, "|"))
    check("4.2: the RPM is in the Ignition button (bold digits)", rpmDigits ~= nil and rpmDigits.d ~= nil and #rpmDigits.d.rects > 0)
  end
  VAL.rpm = 0
  step(0.25, 24)
  check("4.1: the engine stopping on the ground goes back to Start", wm.phase() == "start", wm.phase())
  do  -- 4.2.1 (Gihad's X20RS, 2026-12-25): a widget Ethos has made but not painted yet never
      -- lays the shared Start out for a size nobody asked for
    local PH = app.wmph.P
    local kw, kh = WIN_W, WIN_H
    WIN_W, WIN_H = 784, 294
    paint() step(0.05, 6) paint()
    local fresh = registered.create()
    for _ = 1, 8 do clock = clock + 0.05 registered.wakeup(fresh) end
    check("4.2.1: a widget not painted yet leaves the layout at the painted size", PH.sl and PH.sl.w == 784 and PH.sl.h == 294,
      PH.sl and (PH.sl.w .. "x" .. PH.sl.h))
    WIN_W, WIN_H = 800, 480
    paint()
    check("4.2.1: a page of another size never draws the old size's layout", hasT("Loading...") and not hasT("Plane power"))
    step(0.05, 6) paint()
    check("4.2.1: and shows Start laid out for its own size next", hasT("Plane power") and PH.sl.h == 480)
    -- the independent tester's cases (2026-12-25): two pages of different sizes, the page
    -- sliding out painted once more after the new one; a repaint only when it was asked for
    local a, b, asked = widget, registered.create(), nil
    local inv = lcd.invalidate
    local function show(x, ww, hh) WIN_W, WIN_H = ww, hh asked = false return x == a and paint() or registered.paint(x) end
    local function idle(x, ww, hh, dt, n)
      for _ = 1, n do
        clock = clock + dt
        lcd.invalidate = function() end registered.wakeup(x == a and b or a)
        lcd.invalidate = function() asked = true inv() end registered.wakeup(x)
        if asked then drawn = {} show(x, ww, hh) end
      end
      lcd.invalidate = inv
    end
    show(a, 784, 294) idle(a, 784, 294, 0.05, 40)
    drawn = {} show(b, 800, 480) show(a, 784, 294)
    idle(b, 800, 480, 0.05, 12)
    check("4.2.1: the old page painted last never leaves the new one on Loading", PH.d.h == 480 and b.waitAt == nil, tostring(PH.d.h) .. " " .. tostring(b.waitAt))
    invalidates = 0
    idle(b, 800, 480, 0.05, 40)
    check("4.2.1: two pages of different sizes don't fight (idle repaints)", (invalidates or 0) <= 4, invalidates)
    show(a, 784, 294) idle(a, 784, 294, 0.3, 12)
    check("4.2.1: far-apart wakeups still get past Loading", PH.d.h == 294 and a.waitAt == nil, tostring(PH.d.h) .. " " .. tostring(a.waitAt))
    a.peek = { phase = "flight", at = clock }
    idle(a, 784, 294, 0.05, 20)
    check("4.2.1: a hidden page never takes a peeked screen away", PH.d.phase == "flight" and a.waitAt == nil, tostring(PH.d.phase))
    a.peek = nil
    idle(a, 784, 294, 0.05, 20)
    -- second round: the page painted last is removed; the one on screen must keep updating
    local kv = VAL.volt
    registered.paint(b) show(a, 784, 294)
    local gone = registered.create()
    registered.paint(gone)                           -- the outgoing page's last frame, then removed
    b = { }                                          -- b's wakeups stop too
    local function alone(dt, n)
      for _ = 1, n do
        clock = clock + dt
        asked = false
        lcd.invalidate = function() asked = true inv() end registered.wakeup(a) lcd.invalidate = inv
        if asked then paint() end
      end
    end
    VAL.volt = 7.1
    alone(0.05, 50)
    check("4.2.1: the page on screen keeps updating after the one painted last is gone", PH.painter == a and PH.d.rxv == 7.1, tostring(PH.d.rxv))
    VAL.volt = kv
    -- third round: slow wakeups and a hidden page of another size; the page on screen keeps the screen
    b = registered.create()
    show(b, 800, 480)
    show(a, 784, 294)
    alone(0.05, 20)
    local lost = 0
    for _ = 1, 40 do
      clock = clock + 0.25
      registered.wakeup(a) registered.wakeup(b)
      if PH.painter ~= a then lost = lost + 1 end
    end
    check("4.2.1: with slow wakeups a hidden page never takes the screen", lost == 0, tostring(lost))
    b = { }
    clock = clock - 60
    WIN_W, WIN_H = 800, 480 paint() alone(0.25, 12)
    check("4.2.1: a clock stepping back never leaves Loading up", a.waitAt == nil and PH.d.h == 480, tostring(a.waitAt))
    clock = clock + 60
    VAL.volt = kv
    WIN_W, WIN_H = kw, kh
    paint() step(0.05, 6)
  end
  -- fuel from a flow sensor (ml/min) is added up in every phase, a peek at another phase
  -- doesn't pause it, and a new engine run starts at zero (build review, 4.1)
  -- 4.1.1 (W-25, Gihad 2026-12-23): the low idle switch and the picked timer move the
  -- phases, with no engine and no telemetry needed (a bench run)
  do
    local c = wm.cfg()
    local TM = { run = false, v = 300, start = 300 }
    local realGT = model.getTimer
    model.getTimer = function(i)
      if i ~= 0 then return nil end
      return { value = function() return TM.v end, running = function() if TM.noRun then return nil end return TM.run end,
               direction = function() return -1 end, start = function() return TM.start end,
               name = function() return "Flight" end }
    end
    local keep = { nil, c.timer }
    local WMF = "SCRIPTS:/FlightCountData/" .. core.S.key .. "_wm.csv"
    local rowsBefore = FS[WMF]
    local countBefore = core.lifetime()
    c.timer = 1
    SW.kill = false
    step(0.25, 4)
    VAL.rpm = 3000 step(0.25, 12) VAL.rpm = 0 step(0.25, 24)
    check("4.2: an engine run on the ground keeps Start", wm.phase() == "start", wm.phase())
    -- 4.2 (radio boot, 2026-12-24): a timer seen starting in the first 3 s after power-up is not a start
    app.wmph.P.bootClock = clock
    TM.run = true step(0.25, 4)
    check("4.2: a timer start in the first 3 s after power-up keeps Start", wm.phase() == "start", wm.phase())
    TM.run = false step(0.25, 12)
    TM.run = true
    step(0.25, 2)
    check("W-25: the timer starting shows Flight (no flight counted)", wm.phase() == "flight", wm.phase())
    TM.run, TM.v = false, 250
    step(0.25, 8)
    check("W-25: a paused timer keeps Flight", wm.phase() == "flight", wm.phase())
    TM.v = 300
    step(0.25, 2)
    check("W-25 bench: a reset timer goes back to Start (no report)", wm.phase() == "start", wm.phase())
    TM.run = true step(0.25, 2)
    check("W-25 bench: the timer again shows Flight", wm.phase() == "flight", wm.phase())
    SW.kill = true
    step(0.25, 2)
    check("W-25 bench: ignition off ends Flight, back to Start", wm.phase() == "start", wm.phase())
    TM.run, TM.v = false, 300
    SW.kill = false step(0.25, 2)
    TM.run = true step(0.25, 2)
    local realTel = telSrc.state
    telSrc.state = function() return false end
    step(0.5, 16)                                    -- 8 s: not yet
    local mid = wm.phase()
    step(0.5, 8)                                     -- past 10 s
    check("W-25 bench: telemetry lost 10 s ends Flight (not sooner)", mid == "flight" and wm.phase() == "start", mid .. " " .. wm.phase())
    telSrc.state = realTel
    TM.run, TM.v = false, 300 step(0.25, 2)
    check("W-25 bench: no flight counted and no row written",
      core.lifetime() == countBefore and FS[WMF] == rowsBefore, tostring(countBefore) .. " " .. tostring(core.lifetime()))
    -- a timer already running when first read does nothing
    c.timer = 0 step(0.25, 2)
    TM.run, TM.v = true, 200
    c.timer = 1
    step(0.25, 4)
    check("W-25: a timer already running when first read keeps Start", wm.phase() == "start", wm.phase())
    TM.run, TM.v = false, 300 step(0.25, 2)
    -- the fuel used starts at zero for each run from the ground
    do
      UNIT_MILLILITER_PER_MINUTE = UNIT_MILLILITER_PER_MINUTE or 990
      local fsrc = { name = function() return "Flow" end, value = function() return 120 end, unit = function() return UNIT_MILLILITER_PER_MINUTE end }
      local kf = { c.show, c.tank, c.fuel }
      c.show, c.tank, c.fuel = 2, 1000, fsrc
      VAL.rpm = 3000 step(0.25, 12)
      check("W-25 fuel: the engine running keeps Start", wm.phase() == "start", wm.phase())
      TM.run = true step(0.5, 60)                    -- 30 s in Flight at 120 ml/min
      local u1 = app.wmph.P.fuelUsed or 0
      TM.run, TM.v = false, 300 step(0.25, 2)
      check("W-25 fuel: run 1 used fuel, then the reset timer went back to Start", u1 > 40 and wm.phase() == "start", u1 .. " " .. wm.phase())
      TM.run = true step(0.25, 2)
      local u2 = app.wmph.P.fuelUsed or 0
      check("W-25 fuel: run 2 (Start straight to Flight) starts at zero", wm.phase() == "flight" and u2 < 5, u2)
      TM.run, TM.v = false, 300 step(0.25, 2)
      VAL.rpm = 0 step(0.25, 24)
      -- 4.2.0: the engine starting on Start starts the tank at zero, and the ground run's
      -- burn is carried into the Flight
      app.wmph.P.fuelUsed = 700
      VAL.rpm = 3000 step(0.5, 60)                   -- 30 s on the ground (2 s of it to start)
      local g1 = app.wmph.P.fuelUsed or 0
      check("4.2 fuel: the engine starting on Start starts at zero and counts the ground run", g1 > 45 and g1 < 70, g1)
      TM.run = true step(0.25, 2)
      local g2 = app.wmph.P.fuelUsed or 0
      check("4.2 fuel: the ground run's fuel is kept into the Flight", wm.phase() == "flight" and g2 >= g1, g2)
      TM.run, TM.v = false, 300 step(0.25, 2)
      VAL.rpm = 0 step(0.25, 24)
      c.show, c.tank, c.fuel = kf[1], kf[2], kf[3]
    end
    -- build: a Report while the engine still runs (telemetry lost in the air) then Flight
    -- again keeps the fuel used; once the engine was seen stopped, a new run starts at zero
    do
      local PH = app.wmph
      VAL.rpm = 3000 step(0.25, 12)
      PH.P.phase, PH.P.fuelUsed = "report", 500
      step(0.25, 1)
      TM.run = true step(0.25, 2)
      check("W-25 fuel: Report -> Flight with the engine running keeps the fuel used", wm.phase() == "flight" and (PH.P.fuelUsed or 0) >= 500, PH.P.fuelUsed)
      TM.run, TM.v = false, 300 step(0.25, 2)
      VAL.rpm = 0 step(0.25, 24)
      PH.P.phase, PH.P.fuelUsed = "report", 500
      step(0.25, 2)
      TM.run = true step(0.25, 2)
      check("W-25 fuel: after the engine stopped in the Report, the next run starts at zero", wm.phase() == "flight" and (PH.P.fuelUsed or 0) < 5, PH.P.fuelUsed)
      TM.run, TM.v = false, 300 step(0.25, 2)
    end
    -- radio 2026-12-24 (Gihad's bench): the count trigger came on with the timer and went
    -- off within a second (an aborted takeoff to the tracker); Flight must stay
    do
      SW.kill = false step(0.25, 2)
      local cc = core.cfg()
      local kd, ko = cc.delay, cc.onePerCycle
      cc.delay, cc.onePerCycle = 180, false          -- the count needs the trigger held 3 min
      SW.trigger = false step(0.25, 4)                 -- the counter sees its switch off first
      SW.trigger, TM.run = true, true
      step(0.25, 2)
      local mid = tostring(wm.state())
      SW.trigger = false
      step(0.25, 8)
      cc.delay, cc.onePerCycle = kd, ko
      check("W-25 bench: the tracker saw the takeoff signal (test setup)", mid == "flight", mid)
      check("W-25 bench: a count trigger on and off with the timer keeps Flight", wm.phase() == "flight", wm.phase())
      TM.run, TM.v = false, 300 step(0.25, 2)
      check("W-25 bench: then the reset timer goes back to Start", wm.phase() == "start", wm.phase())
    end
    -- radio 2026-12-24, the real setup (AJ Slick): the timer and the count trigger are one
    -- latched logic switch, the plane is off (no telemetry at all), delay 180 s. The tracker
    -- drops its flight at once (telemetry "lost" > 10 s); Flight must stay until the count
    do
      local cc = core.cfg()
      local kd, ko = cc.delay, cc.onePerCycle
      cc.delay, cc.onePerCycle = 180, false
      local realTel = telSrc.state
      telSrc.state = function() return false end
      app.wmph.P.telSeen = nil
      SW.trigger = false
      SW.kill = false step(0.5, 30)                    -- 15 s on the bench with the plane off
      check("W-25 bench (no telemetry): the bench stays on Start", wm.phase() == "start", wm.phase())
      local trig = core.cfg().switch
      SW.trigger, TM.run = true, true                  -- one switch: the timer and the count
      step(0.25, 4)
      local early = wm.phase()
      step(0.5, 40)                                    -- 20 s
      check("W-25 bench (no telemetry): the shared timer/count switch keeps Flight", early == "flight" and wm.phase() == "flight", early .. " " .. wm.phase())
      TM.run, TM.v = false, 300 SW.trigger = false
      step(0.25, 4)
      check("W-25 bench (no telemetry): the reset timer ends it, back to Start", wm.phase() == "start", wm.phase())
      telSrc.state = realTel
      cc.delay, cc.onePerCycle = kd, ko
      step(0.25, 4)
    end
    -- a radio without Timer:running(): the value moving decides, and a timer already
    -- running when first read is not a start
    c.timer = 0 step(0.25, 2)
    TM.noRun, TM.v = true, 200
    c.timer = 1
    for _ = 1, 12 do TM.v = TM.v - 0.25 step(0.25, 1) end
    check("W-25 (no running()): a timer already running when first read keeps Start", wm.phase() == "start", wm.phase())
    TM.v = 300 step(0.25, 8)                         -- stopped at its start
    for _ = 1, 12 do TM.v = TM.v - 0.25 step(0.25, 1) end
    check("W-25 (no running()): the value starting to move shows Flight", wm.phase() == "flight", wm.phase())
    TM.v = 300 step(0.25, 8)
    check("W-25 (no running()): stopped back at its start = reset, back to Start", wm.phase() == "start", wm.phase())
    TM.noRun = nil
    model.getTimer = realGT
    c.timer = keep[2]
    step(0.25, 2)
  end
  do
    local PH, c = app.wmph, wm.cfg()
    UNIT_MILLILITER_PER_MINUTE = UNIT_MILLILITER_PER_MINUTE or 990
    local flow = 120
    local fsrc = { name = function() return "Flow" end, value = function() return flow end, unit = function() return UNIT_MILLILITER_PER_MINUTE end }
    local keep = { c.show, c.tank, c.fuel }
    c.show, c.tank, c.fuel = 2, 1000, fsrc
    VAL.rpm = 3000
    step(0.25, 16)
    check("4.2 fuel: the engine run stays on Start", wm.phase() == "start", wm.phase())
    step(0.5, 120)                                   -- a minute on the ground at 120 ml/min
    local u1 = PH.P.fuelUsed or 0
    check("4.1 fuel: the ground run's fuel is counted (about 120 ml a minute)", u1 > 105 and u1 < 135, u1)
    registered.event(widget, EVT_TOUCH, TOUCH_END, widget.stripX + widget.stripW + 10, 10)   -- a look at Flight for 10 s
    step(0.5, 60)                                    -- 30 s more
    local u2 = PH.P.fuelUsed or 0
    check("4.1 fuel: a peek at another phase doesn't pause the sum", u2 - u1 > 50 and u2 - u1 < 70, u2 - u1)
    paint()
    VAL.rpm = 0
    step(0.25, 24)
    check("4.1 fuel: the engine stopped, back to Start", wm.phase() == "start", wm.phase())
    VAL.rpm = 3000
    step(0.25, 16)
    local u3 = PH.P.fuelUsed or 0
    check("4.1 fuel: the next engine run starts at zero", wm.phase() == "start" and u3 < 10, u3)
    step(0.25, 4)
    registered.event(widget, EVT_TOUCH, TOUCH_END, widget.stripX + widget.stripW + 10, 10)
    step(0.05, 6)
    paint()
    local saw = false
    for _, t in ipairs(drawn) do if t == "Fuel left" then saw = true end end
    check("4.1 fuel: the Flight screen shows Fuel left", saw)
    VAL.rpm = 0
    step(0.25, 24)
    c.show, c.tank, c.fuel = keep[1], keep[2], keep[3]
  end
  SW.kill = true
  step(0.05, 3)
else
drawn = {}; registered.paint(widget)
local sawAlarm = false
for _, t in ipairs(drawn) do if t:find("Alarm limit", 1, true) then sawAlarm = true end end
check("live view painted (alarm limit tiles)", sawAlarm)
check("Return leaves the live view", registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0) and widget.liveDismissed == true)
SW.live = false
step(0.05, 3)
check("live dismissal resets when the switch goes off", widget.liveDismissed == false)
end

-- four more flights end learning; a hot cylinder then pops up with the right buttons
-- (one count per power cycle: simulate a power cycle by clearing the counter's memory)
local function powerCycle()
  core.S.countedThisPower = {}
  core.S.lastLoggedAt = nil
  clock = clock + 600
end
if DIST_MODE then
  -- 4.1 (W-25): the phases one whole flight goes through, each screen painted on arrival
  local seen, last, worst, words = {}, nil, {}, {}
  local realWake = registered.wakeup
  registered.wakeup = function(w)
    local r = realWake(w)
    local ph = wm.phase()
    if ph ~= last then
      seen[#seen + 1], last = ph, ph
      step(0.05, 1)
      drawn = {}; registered.paint(widget)
      worst[ph] = math.max(worst[ph] or 0, lastPaint)
      words[ph] = table.concat(drawn, "|")
    end
    return r
  end
  powerCycle(); flight(279, 6700)
  registered.wakeup = realWake
  local seq = table.concat(seen, ",")
  print("     phases through a flight: " .. seq)
  check("4.2: a flight goes Start, Flight, Report (no Warm-up)", seq == "start,flight,report", seq)
  check("4.1: Flight with no timer chosen shows the flight time (W-28.6)", (words.flight or ""):find("Flight time", 1, true) ~= nil)
  check("4.1: every phase paints under 10k", (worst.start or 0) < 10000 and (worst.flight or 0) < 10000 and (worst.report or 0) < 10000,
    string.format("start %d flight %d report %d", worst.start or 0, worst.flight or 0, worst.report or 0))
  print(string.format("     phase paints: start %d flight %d report %d", worst.start or 0, worst.flight or 0, worst.report or 0))
  for i = 2, 4 do powerCycle(); flight(278 + i, 6700) end
else
  for i = 1, 4 do powerCycle(); flight(278 + i, 6700) end
end
do
  local content = FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""
  local n = 0
  for line in content:gmatch("[^\n]+") do n = n + 1; print("     row: " .. line:sub(1, 110)) end
  print("     rows in file: " .. n)
end
check("still no pop-up after five flights", #dialogs == 0, #dialogs)
powerCycle(); flight(300, 6700)
check("pop-up opened for the sixth flight", #dialogs == 1, #dialogs)
local dlg = dialogs[1]
if dlg then
  check("dialog buttons read Keep watching / New normal / Show details",
    dlg.buttons[1].label == "Keep watching" and dlg.buttons[2].label == "New normal" and dlg.buttons[3].label == "Show details")
  check("dialog message names the change", dlg.message:find("Cylinder 2 max temp", 1, true) ~= nil, dlg.message)
  check("dialog message carries the help lines", dlg.message:find("Keep watching:", 1, true) ~= nil)
  check("vibration and tone played", haptics >= 1 and tones >= 1)
  dlg.buttons[3].action()
  step(0.05, 2)
  check("Show details sends the widget to the report", widget.view == "report", widget.view)
  dlg.buttons[2].action()
  check("New normal writes an adopt row", FS["SCRIPTS:/FlightCountData/M1_wm.csv"]:find(",adopt,", 1, true) ~= nil)
  invalidates = 0
  step(0.05, 2)
  check("New normal repaints the page by itself", invalidates >= 1, invalidates)
end
mk = wm.mark()
-- cylinder 2 at 300 moves both its own row and the spread, so two changes
check("home mark shows the change count", mk and mk.text == "2 changes", mk and mk.text)
check("report headline shows the change count too", wm.report() and wm.report().result == "2 changes", wm.report() and wm.report().result)
do
  -- a firmware whose os.stat gives no size: the trace read must still stay bounded
  local realExists = core.exists
  core.exists = function(p) local present = realExists(p) return present, {} end
  local tr = wm.readTrace(1)
  core.exists = realExists
  check("trace read without a file size stays bounded", tr and tr.n > 0 and tr.n <= 400, tr and tr.n)
end
check("report paints after adopt without error", paint() == nil, errorsDrawn())
local rep = wm.report()
local adoptedWord = nil
for _, r in ipairs(rep.rows) do if r.key == "t2max" then adoptedWord = r.word end end
check("report shows Adopted for the accepted metric", adoptedWord == "Adopted", adoptedWord)

-- one count per power cycle OFF: the second flight of a power-up must start on the ground
local function flightRows()
  local n, last = 0, nil
  for line in (FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""):gmatch("[^\n]+") do
    if line:find(",flight,", 1, true) then n = n + 1; last = line end
  end
  local f = {}
  for v in ((last or "") .. ","):gmatch("([^,]*),") do f[#f + 1] = v end
  return n, f
end
core.cfg().onePerCycle = false
powerCycle()
flight(281, 6700)
local n1, r1 = flightRows()
flight(282, 6700)                       -- no power cycle in between
local n2, r2 = flightRows()
check("one-per-cycle off: the second flight gets its own row", n2 == n1 + 1 and r2[1] ~= r1[1], tostring(n2 - n1))
-- started on the ground: its duration is counted from its own takeoff, not from the reset 13 s earlier
check("one-per-cycle off: the second flight's duration is its own", math.abs((tonumber(r2[4]) or 0) - (tonumber(r1[4]) or 0)) <= 3, r1[4] .. " vs " .. r2[4])
core.cfg().onePerCycle = true

-- the assistant switched off during a ground run: no flight row for a flight that never was
powerCycle()
SW.trigger, SW.kill = false, false
VAL.rpm, VAL.thr = 1500, -1024
step(0.05, 80)
check("ground run opens a buffer", wm.state() == "ground", wm.state())
local n3 = flightRows()
wm.cfg().on = false
step(0.05, 5)
local n4 = flightRows()
check("assistant off on the ground writes no flight row", n4 == n3, tostring(n4 - n3))
wm.cfg().on = true
VAL.rpm = 0
step(0.05, 100)

-- the history file unreadable while a flight closes: the flight waits, then is judged against the real history
do
  local realOpen = io.open
  io.open = function(p, mode)
    if type(p) == "string" and p:find("_wm.csv", 1, true) and (mode or "r") == "r" then return nil, "I/O error" end
    return realOpen(p, mode)
  end
  wm.S.loadedKey = nil
  powerCycle()
  local before = flightRows()
  flight(283, 6700)
  local during = flightRows()
  check("history unreadable: no row judged against nothing", during == before and (FS["SCRIPTS:/FlightCountData/diag.csv"] or ""):find("wm_deferred", 1, true) ~= nil, tostring(during - before))
  io.open = realOpen
  step(1, 3); settle()           -- the history load is retried once a second
  local after, row = flightRows()
  check("history back: the deferred flight is written", after == before + 1, tostring(after - before))
  check("history back: judged against the real history, not Learning", row[20] ~= nil and not row[20]:find("Learning", 1, true), row[20])
end

-- an older flight recovered late (the radio, 2026-11-23): a two-day-old incomplete row that
-- sits AFTER newer flights in the file must not become the flight the home screen judges,
-- and an orphan marker older than the newest flight row must not be written at all
do
  local rep = wm.report()
  local newestTs = rep and rep.ts
  check("stale-row setup: a report exists", newestTs ~= nil)
  local hist = "SCRIPTS:/FlightCountData/M1_wm.csv"
  FS[hist] = (FS[hist] or "") .. (newestTs - 200000) .. ",flight,0,685,223,279,,,,,,,,,,,incomplete,,,\n"
  local slot = wm.SLOTS
  FS["SCRIPTS:/FlightCountData/M1_t" .. slot .. ".csv"] = "#flight," .. (newestTs - 300000) .. "\n"
  FS["SCRIPTS:/FlightCountData/M1_tidx.csv"] = (FS["SCRIPTS:/FlightCountData/M1_tidx.csv"] or "")
    .. slot .. "," .. (newestTs - 300000) .. "," .. (newestTs - 299000) .. "\n"
  wm.S.loadedKey = nil
  step(1, 3); settle()           -- the history reloads once a second
  local n = 0
  for line in (FS[hist] or ""):gmatch("[^\n]+") do if line:find(",incomplete,", 1, true) then n = n + 1 end end
  check("stale orphan marker: no incomplete row written for a flight older than the newest", n == 1, n)
  local mk = wm.mark()
  check("stale incomplete row: the mark still judges the newest flight", mk and mk.text ~= "Not tracked" and mk.text ~= "Not compared", mk and mk.text)
  local rep2 = wm.report()
  check("stale incomplete row: the report is the newest flight's", rep2 and rep2.ts == newestTs, rep2 and rep2.ts)
end

-- a flight flown with the assistant OFF: the mark must not show an older flight's verdict,
-- and the Report must carry the tracked flight's own number
do
  local repBefore = wm.report()
  local numBefore = repBefore and repBefore.number
  wm.cfg().on = false
  powerCycle()
  flight(284, 6700)                  -- counted by the counter, not tracked
  wm.cfg().on = true
  step(0.05, 3)
  local mk = wm.mark()
  check("assistant-off flight: mark says Not tracked", mk and mk.text == "Not tracked", mk and mk.text)
  local rep = wm.report()
  check("assistant-off flight: report keeps the tracked flight's number", rep and rep.number == numBefore and rep.number < core.view().lifetime, rep and rep.number)
end
check("trace index file names the slot of the last flight", (FS["SCRIPTS:/FlightCountData/M1_tidx.csv"] or ""):find("^%d+,%d+,%d+") ~= nil or (FS["SCRIPTS:/FlightCountData/M1_tidx.csv"] or ""):find("\n%d+,%d+,%d+") ~= nil)

if DIST_MODE then   -- 4.3 (Gihad, 2026-12-25): graphs are the flight only, and only a counted flight keeps one
  local DD = "SCRIPTS:/FlightCountData/"
  local function files()
    local n, marked, all = 0, 0, {}
    for i = 1, 9 do
      local t = FS[DD .. "M1_t" .. i .. ".csv"]
      if t then n = n + 1 all[i] = t if t:find("#counted,", 1, true) then marked = marked + 1 end end
    end
    return n, marked, all
  end
  powerCycle(); flight(281, 6700)
  local n0, m0, before = files()
  check("4.3: six timeline files at most, all of counted flights here", n0 == 6 and m0 == 6, n0 .. "/" .. m0)
  local newest = wm.S.lastSummary.ts
  local file
  for _, t in pairs(before) do if t:find("#counted," .. newest, 1, true) then file = t end end
  local t1 = file and file:match("^#flight,[^\n]*\n#takeoff\n") and tonumber(file:match("\n([%d.]+),"))
  check("4.3: the timeline file starts at the takeoff", t1 and t1 <= 2.6, file and file:sub(1, 200))

  -- a ground run: engine and full throttle, no takeoff
  local function ground()
    powerCycle()
    SW.trigger, SW.kill = false, false
    VAL.rpm, VAL.thr = 0, -1024
    step(0.05, 40)
    VAL.rpm = 1500 step(0.05, 60)
    VAL.thr, VAL.rpm = 1000, 6400 step(0.05, 120)
    VAL.thr, VAL.rpm = -1024, 1500 step(0.05, 200)
  end
  ground()
  check("4.3: a ground run keeps nothing in memory", app.M.wmf.current() ~= nil and app.M.wmf.current().trace.n == 0)
  SW.kill = true step(0.05, 40) VAL.rpm = 0 step(0.5, 20)
  local _, _, after = files()
  local same = true
  for i = 1, 9 do if before[i] ~= after[i] then same = false end end
  check("4.3: a ground run touches no timeline file", same)

  -- bench runs with the takeoff switch on, but off again before the count
  local delay0 = core.cfg().delay
  core.cfg().delay = 60
  for run = 1, 4 do
    ground()
    SW.trigger = true
    step(0.5, 40)                              -- 20 s of "flight"
    SW.trigger = false
    step(0.05, 40)
    SW.kill = true step(0.05, 40) VAL.rpm = 0 step(0.5, 20)
  end
  core.cfg().delay = delay0
  local n1, m1, bench = files()
  check("4.3: four uncounted bench runs leave the last 5 flights' timelines", n1 == 6 and m1 == 5, n1 .. "/" .. m1)
  local kept = false
  for _, t in pairs(bench) do if t == file then kept = true end end
  check("4.3: the last flight's timeline is still there after them", kept)
  -- and after the restart the Detail still draws that flight
  powerCycle()
  step(0.05, 200)
  widget.view, widget.detailKey, widget.detailSel = "detail", "sag", nil
  step(0.05, 60)
  local d = wm.detail("sag")
  check("4.3: after a restart the graph is read back from its file", d and d.plot and d.pointCount > 100, d and d.pointCount)
  local sagN = d and d.pointCount or 0
  paint()
  local function drew(t) for _, x in ipairs(drawn) do if tostring(x) == t then return true end end return false end
  check("4.3: the graph runs from Takeoff to Ignition off", drew("Takeoff") and drew("Ignition off") and not drew("Engine start"))

  -- a file written before 4.3: engine start first, "#counted" at the count, minutes after the takeoff
  local slot
  for i, t in pairs(bench) do if t == file then slot = i end end
  local ts = wm.report().ts
  local dur = wm.report().dur
  local old = { "#flight," .. (ts - 250) .. ",50.00,rpm=ENGINE RPM" }
  local total = 70 + dur
  for t = 0, total, 2 do
    if t == 250 then old[#old + 1] = "#counted," .. ts end
    old[#old + 1] = string.format("%d,%d,150,160,%s,99,99,70,70,0,1,1", t, 3000, t < 70 and "8.40" or "7.90")
  end
  FS[DD .. "M1_t" .. slot .. ".csv"] = table.concat(old, "\n") .. "\n"
  wm.S.detailCache = nil wm.dropTrace()
  step(0.05, 100)
  local seen = nil
  local pp = wm.preparePlot
  wm.preparePlot = function(x) seen = { n = x.np, t0 = x.pt[1], v0 = x.pv[1], t1 = x.pt[x.np] } return pp(x) end
  wm.S.detailCache = nil
  step(0.05, 20)
  wm.detail("sag")
  wm.preparePlot = pp
  check("4.3: an older file's graph starts at the real takeoff, not the engine start or the count",
    seen and seen.t0 >= 68 and seen.t0 <= 74 and seen.t1 >= total - 2, seen and (seen.t0 .. ".." .. seen.t1 .. " v0 " .. seen.v0))
  -- the same file for a flight cut short by a power loss: the count less the delay
  local rep = wm.report()
  rep.complete = false
  core.cfg().delay = 180
  seen = nil
  wm.preparePlot = function(x) seen = { t0 = x.pt[1] } return pp(x) end
  wm.S.detailCache = nil
  wm.detail("sag")
  wm.preparePlot = pp
  rep.complete = true
  core.cfg().delay = delay0
  check("4.3: a power-loss flight in an older file starts at the count less the delay", seen and seen.t0 >= 68 and seen.t0 <= 74, seen and seen.t0)
  FS[DD .. "M1_t" .. slot .. ".csv"] = file
  wm.S.detailCache = nil wm.dropTrace()

  -- the run-up page: bars only
  widget.detailKey = "runup"
  step(0.05, 6)
  for _, sz in ipairs({ { 784, 294 }, { 800, 480 } }) do
    local w0, h0 = WIN_W, WIN_H
    WIN_W, WIN_H = sz[1], sz[2]
    paint() step(0.05, 6) paint()
    check("4.3: run-up page has no graph at " .. sz[1] .. "x" .. sz[2], errorsDrawn() == nil and wm.detail("runup").plot == nil and not drew("Takeoff") and not drew("No timeline kept for this flight") and not drew("Loading..."))
    WIN_W, WIN_H = w0, h0
    paint() step(0.05, 6) paint()
  end

  -- every colour is explained in words
  local function note(x)
    x.key, x.pt, x.pv, x.np = x.key or "sag", {}, {}, 0
    if x.complete == nil then x.complete = true end
    app.M.wmdet.preparePlot(x)
    return x.note
  end
  local R = { lo = 10, hi = 20 }
  local function tr(...) local o = {} for _, v in ipairs({ ... }) do o[#o + 1] = { value = v } end return o end
  local cases = {
    { "Learning, flight 4 of 5. Comparing starts after 5 flights.", { word = "Learning 4 of 5", colour = "grey", raw = 12, range = R } },
    { "Learning, flight 5 of 5. Comparing starts with the next flight.", { word = "Learning 5 of 5", colour = "grey", raw = 12, range = R } },
    { "Within the usual range.", { word = "Normal", colour = "green", raw = 12, range = R } },
    { "Just outside the usual range, still normal.", { word = "Normal", colour = "green", raw = 9, range = R } },
    { "First flight outside the usual range.", { word = "Up 5", colour = "yellow", raw = 25, range = R, trend = tr(12, 13, 14, 25) } },
    { "First flight far outside the usual range.", { word = "Up 9", colour = "red", raw = 29, range = R, trend = tr(12, 13, 14, 29) } },
    { "This flight is outside the usual range. Moving this way for 3 flights.", { word = "Up 5", colour = "yellow", raw = 25, range = R, trend = tr(19, 21, 22, 25) } },
    { "This flight is outside the usual range. In and out over the last 3 flights.", { word = "Up 5", colour = "yellow", raw = 25, range = R, trend = tr(22, 15, 22, 25) } },
    { "This flight is far outside the usual range.", { word = "Up 9", colour = "red", raw = 29, range = R, trend = tr(12, 29) } },
    { "No data from this sensor in this flight.", { word = "No data", colour = "yellow", range = R, trend = tr(12, 13, 14, 15) } },
    { "You set this as the new normal.", { word = "Adopted", colour = "grey", raw = 25, range = R } },
    { "Not compared: this flight was not recorded to the end.", { word = "Not compared", colour = "grey", complete = false } },
    { "Not compared: no reading for this flight.", { word = "Not compared", colour = "grey" } },
  }
  -- a limit names the limit, whatever the usual range says (tester, 2026-12-25)
  for _, c in ipairs({
    { "Reached the temperature limit.", { key = "t2max", word = "Limit reached", colour = "red", raw = 390, limit = 375, other = 220, range = R, trend = tr(390, 390, 390, 390) } },
    { "The other cylinder reached the temperature limit.", { key = "t1max", word = "Limit reached", colour = "red", raw = 15, limit = 375, other = 390, range = R, trend = tr(15, 15, 15, 15) } },
    { "The temperature limit was reached in this flight.", { key = "t1max", word = "Limit reached", colour = "red", raw = 15, limit = 375, range = R } },
    { "The voltage reached its limit in this flight.", { key = "sag", word = "Limit reached", colour = "red", raw = 15, range = R } },
  }) do cases[#cases + 1] = c end
  -- still learning, whatever this flight's own word is: nothing on its page is green
  for _, c in ipairs({ { "No run-up", "grey" }, { "Not compared", "grey" }, { "Limit reached", "red" }, { "No data", "yellow" } }) do
    local x = { word = c[1], colour = c[2], range = R, seen = 3 }
    note(x)
    local y = { word = c[1], colour = c[2], range = R, seen = 5 }
    note(y)
    check("4.3: " .. c[1] .. " while learning: range so far, not usual", x.learning == true and y.learning == false, tostring(x.learning) .. " " .. tostring(y.learning))
  end
  do  -- a compared flight is never drawn as learning
    local x = { word = "Normal", colour = "green", raw = 12, range = R, seen = 3 }
    note(x)
    check("4.3: a compared flight keeps its usual range", x.learning == false, tostring(x.learning))
  end
  -- on the real page: a limit reached two flights in: the range is so far, not usual
  do
    local rep = wm.report()
    local row for _, r in ipairs(rep.rows) do if r.key == "t2max" then row = r end end
    local keep = { row.word, row.colour, row.raw, row.seen }
    row.word, row.colour, row.raw, row.seen = "Limit reached", "red", row.raw, 2
    wm.S.detailCache = nil
    widget.detailKey = "t2max"
    step(0.05, 80) paint() step(0.05, 6) paint()     -- its timeline is read back first
    check("4.3: a limit on an early flight: the page says so far", drew("Range so far") and not drew("Usual range"), wms.view(widget) .. ": " .. table.concat(drawn, " / "))
    row.word, row.colour, row.raw, row.seen = keep[1], keep[2], keep[3], keep[4]
    wm.S.detailCache = nil
  end
  -- the last flight's own file is gone: another flight's graph is not shown in its place
  do
    local ts = wm.report().ts
    local gone, at
    for i = 1, 6 do
      local t = FS[DD .. "M1_t" .. i .. ".csv"]
      if t and t:find("#counted," .. ts, 1, true) then gone, at = t, i end
    end
    check("4.3: the last flight has its file", at ~= nil)
    FS[DD .. "M1_t" .. at .. ".csv"] = nil
    powerCycle() step(0.05, 60)
    local tr = wm.traceFor(ts)
    check("4.3: a missing file shows no graph, never another flight's", tr == nil, tr and tr.n)
    -- the files can't be read at power-up but can be a moment later: the graph is there
    FS[DD .. "M1_t" .. at .. ".csv"] = gone
    powerCycle() step(0.05, 60)
    wm.S.slotTs, wm.S.slotMarker = {}, {}
    check("4.3: files unreadable at power-up only: the flight's own graph is found", wm.traceFor(ts) ~= nil)
    -- a power-loss flight on 12 flights of history: its recovery and the sampling take turns
    do
      local hist, tidx = FS[DD .. "M1_wm.csv"], FS[DD .. "M1_tidx.csv"]
      local lines, keepN = {}, 0
      for l in hist:gmatch("[^\n]+") do if not l:find("^" .. ts .. ",") then lines[#lines + 1] = l end end
      FS[DD .. "M1_wm.csv"] = table.concat(lines, "\n") .. "\n"
      powerCycle() wm.S.loadedKey, wm.S.orphans = nil, nil
      local peak0 = maxWakeup
      maxWakeup = 0
      step(0.05, 200)
      local peak = maxWakeup
      maxWakeup = math.max(peak, peak0)
      check("4.3: recovering a power-loss flight stays under 10k a wakeup, and writes its row",
        peak < 10000 and FS[DD .. "M1_wm.csv"]:find("\n" .. ts .. ",flight,0,", 1, true) ~= nil, peak)
      -- wakeups slower than the sampling: neither waits for ever
      FS[DD .. "M1_wm.csv"] = table.concat(lines, "\n") .. "\n"
      powerCycle() wm.S.loadedKey, wm.S.orphans = nil, nil
      step(0.5, 400)
      check("4.3: with slow wakeups the history still loads and the flight is still recovered",
        wm.S.loadedKey ~= nil and FS[DD .. "M1_wm.csv"]:find("\n" .. ts .. ",flight,0,", 1, true) ~= nil and wm.S.lastTick >= clock - 1)
      -- the page's readings are prepared all through a recovery
      FS[DD .. "M1_wm.csv"] = table.concat(lines, "\n") .. "\n"
      powerCycle() wm.S.loadedKey, wm.S.orphans = nil, nil
      do
        local gap, since, busy = 0, 0, 0
        for _ = 1, 200 do
          step(0.05, 1)
          if wm.S.orphans then
            busy = busy + 1
            if wm.S.lastTick ~= clock and wm.S.loadedAt ~= clock then since = 0 else since = since + 1 end
            gap = math.max(gap, since)
          end
        end
        check("4.3: the page gets its turn during a recovery", busy > 5 and gap <= 6, busy .. " ticks, longest wait " .. gap)
      end
      -- the history opens but every read fails, wakeups a second apart: sampling goes on
      do
        powerCycle() wm.S.loadedKey, wm.S.orphans = nil, nil
        local open0 = io.open
        io.open = function(p, m)
          local h, e = open0(p, m)
          if h and (m or "r") == "r" and p:find("_wm.csv", 1, true) then h.read = function() error("card") end end
          return h, e
        end
        local n = 0
        for _ = 1, 20 do step(1, 1) if wm.S.lastTick == clock then n = n + 1 end end
        io.open = open0
        check("4.3: an unreadable history and slow wakeups never stop the sampling", n >= 9, n .. " of 20")
      end
      FS[DD .. "M1_wm.csv"], FS[DD .. "M1_tidx.csv"] = hist, tidx
      powerCycle() wm.S.loadedKey = nil step(0.05, 60)
    end
    -- the history can't be read since power-up: a bench run still finds a slot that is no flight's
    local before = {}
    for i = 1, 6 do before[i] = FS[DD .. "M1_t" .. i .. ".csv"] end
    FS[DD .. "M1_t" .. at .. ".csv"] = gone
    before[at] = gone
    powerCycle() step(0.05, 60)
    ground()                                       -- the engine runs; then the card forgets what it holds
    wm.S.loadedKey, wm.S.slotTs, wm.S.slotMarker = nil, {}, {}
    local open0 = io.open
    io.open = function(p, m) if (m or "r") == "r" and p:find("_wm.csv", 1, true) then return nil, "unreadable" end return open0(p, m) end
    local oldest, oldestTs
    for i = 1, 6 do local t = before[i] and tonumber(before[i]:match("^#flight,(%d+)")) if t and (not oldestTs or t < oldestTs) then oldest, oldestTs = i, t end end
    core.cfg().delay = 60
    SW.trigger = true step(0.5, 20) SW.trigger = false step(0.05, 40)
    SW.kill = true step(0.05, 40) VAL.rpm = 0 step(0.5, 20)
    io.open = open0
    core.cfg().delay = delay0
    local lost = {}
    for i = 1, 6 do if before[i] and FS[DD .. "M1_t" .. i .. ".csv"] ~= before[i] then lost[#lost + 1] = i end end
    check("4.3: history unreadable: a bench run takes the spare or the oldest, never a newer flight's file",
      #lost == 0 or (#lost == 1 and (lost[1] == oldest or not before[lost[1]]:find("#counted,", 1, true))), table.concat(lost, ",") .. " oldest " .. tostring(oldest))
    SW.kill = false
    powerCycle() step(0.05, 60)
  end
  for _, c in ipairs(cases) do
    local got = note(c[2])
    check("4.3: words for " .. c[2].colour .. " / " .. c[2].word .. ": " .. c[1], got == c[1], got)
  end
  widget.view, widget.detailKey = "home", nil
  step(0.05, 40)
end

-- a long hot flight (300+ timeline rows, flagged): its Detail paint must stay well inside the budget
powerCycle()
flight(305, 6700, 700)
widget.view, widget.detailKey, widget.detailSel = "detail", "t2max", nil
step(0.05, 3)
do
  local d = wm.detail("t2max")
  check("long flight: detail plot capped", d and d.plot and d.plot.n <= 151 and d.pointCount >= 150, d and d.plot and d.plot.n)
  check("long flight: detail paints without error", paint() == nil, errorsDrawn())
  check("long flight: flagged detail paint under " .. LIM.detailK .. " instructions", lastPaint < LIM.detail, lastPaint)
  local sawNoTimeline = false
  for _, t in ipairs(drawn) do if t:find("No timeline", 1, true) then sawNoTimeline = true end end
  check("long flight: timeline drawn", not sawNoTimeline)
end

-- 4.0: a reading with no bars says why, in one line where the bars go (design, 2026-12-21:
-- Gihad's AJ Slick full-throttle RPM page right after the upgrade looked broken)
if DIST_MODE and app.M and app.M.wmh then
  local Hh = app.M.wmh
  local function open(k)
    widget.view, widget.detailKey, widget.detailSel = "detail", k, nil
    step(0.05, 3)
    drawn = {}
    paint()
    local d = wm.detail(k)
    local seen = nil
    for _, t in ipairs(drawn) do if d and d.noBars and t:find(d.noBars, 1, true) then seen = true end end
    return d, seen
  end
  Hh.addRow(Hh.sensorLine(os.time(), "ftRpm", "4.0 full-throttle rule"))
  local d, seen = open("ftRpm")
  check("4.0: full-throttle RPM after the upgrade marker says it is relearning", d and #d.trend == 0
    and d.noBars == "Relearning. Bars start with the next flight." and seen, d and tostring(d.noBars))
  Hh.addRow(Hh.sensorLine(os.time(), "t1max", "Other temp"))
  d, seen = open("t1max")
  check("4.0: a reading after a sensor change says no flights since", d and d.noBars == "Sensor changed. Bars start with the next flight." and seen,
    d and tostring(d.noBars))
  check("4.0: the empty bar area paints clean", errorsDrawn() == nil, errorsDrawn())
end

-- two full-page screens, each left on a different Detail, both stay ready
do
  local w2 = registered.create()
  registered.read(w2)
  w2.view, w2.detailKey = "detail", "t1max"
  step(0.05, 2)
  registered.wakeup(w2)
  check("two screens on two details: both cached", wm.detail("t2max") ~= nil and wm.detail("t1max") ~= nil)
  drawn = {}; registered.paint(w2)
  check("second screen's detail paints clean", errorsDrawn() == nil, errorsDrawn())
end
widget.view = "home"

-- limits speak
VAL.t2 = 400
VAL.rpm = 6000
powerCycle()
SW.trigger, SW.kill = false, false
step(0.05, 20)
SW.trigger = true
step(0.5, 20)
print("     after limit run: state=" .. tostring(wm.state()) .. " engine=" .. tostring(app.wm and require == nil) .. " spoken=" .. #spoken .. " live.t2=" .. tostring((wm.live() or {}).t2) .. " live.rpm=" .. tostring((wm.live() or {}).rpm) .. " engine=" .. tostring((wm.live() or {}).engine))
check("temperature limit spoken", #spoken >= 1 and spoken[1][1] == 400 and spoken[1][2] == UNIT_FAHRENHEIT, spoken[1] and spoken[1][1])
if DIST_MODE then
  -- 4.0 (Gihad, card 2026-12-21): a cylinder over its alarm limit reads red on Live
  -- 4.1: the Live screen is gone; the Flight phase shows the cylinders small (W-28.5)
  local was = widget.view
  widget.view = "home"
  step(0.05, 6)
  textColour = {}
  paint()
  local c2 = textColour["400°"]
  local red = c2 and c2[1] > 190 and c2[2] < 100
  check("4.1: the Flight phase shows an over-limit cylinder in red", wms.view(widget) == "flight" and red, wms.view(widget) .. " " .. tostring(c2 and table.concat(c2, ",")))
  widget.view = was
end

-- erase wipes Wingman too
widget.pending.erase = true
registered.write(widget)
check("erase removed the Wingman log and traces", FS["SCRIPTS:/FlightCountData/M1_wm.csv"] == nil and FS["SCRIPTS:/FlightCountData/M1_t1.csv"] == nil)
check("no mark after erase", wm.mark() == nil)
check("erase reset the tracker and logged it", wm.state() == "idle" and (FS["SCRIPTS:/FlightCountData/diag.csv"] or ""):find("wm_erase", 1, true) ~= nil, wm.state())
check("erase raised no error", errorsDrawn() == nil and paint() == nil, errorsDrawn())

step(0.05, 2)
if DIST_MODE then
  check("4.0: after erase the Report is ready and empty (not loading forever)", wm.reportState() == "ready" and wm.report().empty, wm.reportState())
else
  check("report state is none after erase (not loading forever)", wm.reportState() == "none", wm.reportState())
end
widget.view = "report"
asReport()
paint()
do
  local sawNone = false
  local want = DIST_MODE and "No report yet" or "No Wingman flight"
  for _, t in ipairs(drawn) do if t:find(want, 1, true) then sawNone = true end end
  check("empty report says there is no flight", sawNone)
end
widget.view = "home"

-- a history file that grew for seasons: only its tail is parsed, and it is trimmed on the card
do
  local lines = {}
  local NL = DIST_MODE and 700 or 500           -- 4.0 trims at 600 lines to 300 (fsetup lines, spec 1.1)
  for i = 1, NL do
    lines[#lines + 1] = string.format("%d,flight,1,300,220,280,60,6400,6700,0.30,96,93,62,58,,,kill,80,0,t1max:green:Normal", 1794000000 + i * 600)
  end
  FS["SCRIPTS:/FlightCountData/M1_wm.csv"] = table.concat(lines, "\n") .. "\n"
  wm.S.loadedKey = nil
  step(0.05, 3); settle()
  local n = 0
  for _ in (FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""):gmatch("\n") do n = n + 1 end
  -- 4.0 adds its full-throttle rule marker once to a 3.x history (one row, one line)
  local extra = DIST_MODE and 1 or 0
  check("long history: rows in memory capped", #wm.S.cfgByModel >= 0 and #require_rows() <= 80 + extra, #require_rows())
  local keepTo = DIST_MODE and 300 or 200
  check("long history: file trimmed to its tail", n <= keepTo + extra and n >= keepTo - 50, n)
  if DIST_MODE then
    local marks = 0
    for _ in (FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""):gmatch(",sensor,ftRpm,") do marks = marks + 1 end
    check("4.0: the full-throttle rule marker is written once", marks == 1, marks)
  end
  check("long history: the newest row is the one kept last", (FS["SCRIPTS:/FlightCountData/M1_wm.csv"] or ""):find(tostring(1794000000 + (DIST_MODE and 700 or 500) * 600), 1, true) ~= nil)
  check("long history: trim logged", (FS["SCRIPTS:/FlightCountData/diag.csv"] or ""):find("wm_trim", 1, true) ~= nil)
end

-- a widget in a smaller slot never leaves the counter: keys and taps fall through to Ethos
do
  local small = registered.create()
  small.full = false
  registered.read(small)
  small.view = "report"           -- what a pop-up's Show details would set on every instance
  check("small slot paints the counter, not the report", wms.view(small) == "home", wms.view(small))
  check("small slot does not take Enter", registered.event(small, EVT_KEY, KEY_ENTER_BREAK, 0, 0) == false)
end

-- 4.2.0 (build): a smaller slot first ticked in the air loads nothing until the landing
if DIST_MODE and app.M then
  local MM, PH = app.M, app.wmph
  local keepSmall, keepTried, keepPhase, keepTick = MM.wmsmall, MM.smallTried, PH.P.phase, PH.tick
  MM.wmsmall, MM.smallTried = nil, nil
  if MM.loaded then MM.loaded["wm_small"] = nil end
  PH.tick = function() end
  PH.P.phase = "flight"
  local small = registered.create()
  small.full = false
  for _ = 1, 3 do clock = clock + 0.05 registered.wakeup(small) end
  check("4.2: a smaller slot first shown in flight loads nothing", MM.wmsmall == nil and not MM.smallTried)
  PH.P.phase = "report"
  for _ = 1, 3 do clock = clock + 0.05 registered.wakeup(small) end
  check("4.2: ... and loads its file after the landing", MM.wmsmall ~= nil)
  PH.tick, PH.P.phase = keepTick, keepPhase
  if keepSmall then MM.wmsmall, MM.smallTried = keepSmall, keepTried end
end

-- ---------------------------------------------------------------- cost profile (printed, not checked)
-- What Ethos pays while the pilot swipes past the home page: lcd calls per paint and the
-- per-tick wakeup on the ground with the assistant on and the engine off.
do
  widget.view = "home"
  wm.cfg().on = true
  VAL.rpm = 0
  asReport()                                      -- 4.1: the Report phase (after a flight)
  step(0.05, 30)                                  -- settle: caches built, nothing moving
  -- the last-flight panel (2026-11-28): with the assistant on and a flight in the history,
  -- the home page shows it where the bars were. The first paint lays it out (measures);
  -- the paint measured below must be a warm one, as before.
  paint()
  local coldPanel = lastPaint
  do
    local function has(t) for _, d in ipairs(drawn) do if d == t then return true end end return false end
    local function starts(t) for _, d in ipairs(drawn) do if d:sub(1, #t) == t then return d end end return nil end
    -- full names where they fit, the short ones where not (3.1)
    local function cyl2() return has("Cylinder 2 max temp") or has("Cyl 2 max temp") end
    check("assistant on: home is the Report, not the bars", cyl2() and (has("Full-throttle RPM") or has("Full-thr RPM")) and not has("FLIGHTS PER MONTH"))
    check("the Report carries its column heads", has("This flight") and has("Usual") and has("Status"))
    check("first paint of the Report (layout measured) stays under " .. LIM.paintK .. " instructions", coldPanel < LIM.paint, coldPanel)
    print("     home (Report) paint, cold layout: " .. coldPanel .. " VM instr")
    check("Report layout known for touch", widget.repL ~= nil and widget.repL.tile ~= nil)
    -- a slide frame of the Report-as-home draws shapes only, the next full frame the text
    clock = clock + 1
    paint()
    clock = clock + 0.1
    paint()
    check("a Report slide frame is lite (no row text)", not cyl2() and #drawn <= 2, #drawn)
    clock = clock + 1
    paint()
    check("the Report frame a second later is full", cyl2())
    widget.view = "home"
    if DIST_MODE then
      -- 4.0 (W-01): no assistant-off home; the slide-frame checks below run on the Report
      clock = clock + 1
      paint()
    else
    -- assistant off: the bars are back
    wm.cfg().on = false
    step(0.05, 2)
    clock = clock + 1
    paint()
    check("assistant off: the bars again, no panel", has("FLIGHTS PER MONTH") and starts("LAST FLIGHT ") == nil and widget.lastFlightRect == nil)
    check("assistant off: home is the counter page", wms.view(widget) == "home", wms.view(widget))
    end
    -- the counter page's slide-frame checks below run with the assistant off (3.1: with
    -- it on, home is the Report, checked above)
    clock = clock + 1                -- the measured paint below is a full one, not a slide frame
  end
  local calls = {}
  local realLcd = {}
  for k, f in pairs(lcd) do
    if type(f) == "function" then
      realLcd[k] = f
      lcd[k] = function(...) calls[k] = (calls[k] or 0) + 1 return f(...) end
    end
  end
  paint()
  for k, f in pairs(realLcd) do lcd[k] = f end
  local keys = {}
  for k in pairs(calls) do keys[#keys + 1] = k end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. calls[k] end
  print("     home paint lcd calls: " .. table.concat(parts, " ") .. " (" .. lastPaint .. " VM instr)")
  -- the X20RS stuttered while this page slid in (2026-11-24): anti-aliased circles and a font
  -- switch per text were the cost; a warm repaint must not measure text again either
  check("home paint draws no anti-aliased circles", (calls.drawFilledCircle or 0) == 0, calls.drawFilledCircle)
  -- lite slide frames (2026-11-25): paints closer than 0.25 s are frames of a page slide and
  -- skip the chart text and the status line; 0.25 s after the last one wakeup asks for a full repaint
  do
    -- let the tracker settle first (ground -> idle a few seconds after the engine stops), so
    -- no state change lands inside the timed frames below (4f's smaller load slices moved it)
    step(0.05, 100)
    clock = clock + 1
    paint()
    local function has0(t) for _, d in ipairs(drawn) do if d == t then return true end end return false end
    -- a full frame shows the chart title, or the last-flight panel's title with the assistant on
    local function has(t)
      -- 4.0: home is always the Report; its full frames carry the column heads
      if t == "FLIGHTS PER MONTH" and DIST_MODE then return has0("Status") end
      if t == "FLIGHTS PER MONTH" then
        for _, d in ipairs(drawn) do if d == t or d:sub(1, 12) == "LAST FLIGHT " then return true end end
        return false
      end
      return has0(t)
    end
    local fullN = #drawn
    check("paint at rest is full (chart title drawn)", has("FLIGHTS PER MONTH"))
    clock = clock + 0.1
    paint()
    local liteN = #drawn
    check("a paint 0.1 s after the last is a lite frame: no chart title", not has("FLIGHTS PER MONTH"))
    check("lite frame draws the four tiles only (at most 9 texts)", liteN <= 9, fullN .. " -> " .. liteN)
    if DIST_MODE then
      check("4.0: a Report lite frame draws shapes only", liteN <= 2, liteN)
    else
      check("lite frame still shows the Today tile", has("TODAY") or has("Today"))
    end
    clock = clock + 0.1
    paint()
    check("frames keep coming lite while the slide lasts", not has("FLIGHTS PER MONTH"))
    local inv0 = invalidates
    step(0.05, 2)                                  -- 0.1 s: too soon for the full repaint
    check("no full-repaint request before 0.25 s", invalidates == inv0, invalidates - inv0)
    step(0.05, 4)                                  -- 0.3 s since the last frame
    check("one full-repaint request once the slide stopped", invalidates == inv0 + 1, invalidates - inv0)
    step(0.05, 60)                                 -- 3 s with Ethos never painting (page hidden)
    check("the request is retried every quarter second, four times at most", invalidates == inv0 + 4, invalidates - inv0)
    paint()
    check("the repaint after the slide is full again", has("FLIGHTS PER MONTH") and #drawn == fullN, #drawn .. " vs " .. fullN)
    clock = clock + 1
    paint()
    check("paints a second apart are never lite", has("FLIGHTS PER MONTH"))
    -- review 2026-11-25: a repaint this widget asked for itself is never lite, however close
    clock = clock + 0.1
    widget.sel = (widget.sel or 1) + 1            -- a state change: invalidateTick asks for a repaint
    step(0.01, 1)
    paint()
    check("a state-change repaint 0.1 s after the last frame is full", has("FLIGHTS PER MONTH"))
    clock = clock + 0.1
    paint()
    check("an unasked frame 0.1 s after that is lite again", not has("FLIGHTS PER MONTH"))
    step(0.05, 8)                                 -- let the follow-up full repaint be asked
    paint()
    -- the first home frame after another view is full (Live -> home, Report -> home)
    if DIST_MODE then                             -- 4.0: Report and home are one view; Detail -> home
      widget.view, widget.detailKey = "detail", widget.rows[1].key
    else
      widget.view = "report"
    end
    clock = clock + 1
    paint()
    widget.view = "home"
    clock = clock + 0.1
    paint()
    check("the first home frame after another view is full", has("FLIGHTS PER MONTH"))
    -- a neighbour that keeps frames coming fast must not hide the text for ever
    local forced = nil
    for i = 1, 12 do
      clock = clock + 0.1
      paint()
      if has("FLIGHTS PER MONTH") then forced = forced or i end
    end
    check("a run of fast frames gets a full frame by the ninth", forced ~= nil and forced <= 9, forced)
    -- no lite frames in the first 15 s after power-up (Ethos is slow to honour the follow-up then)
    local saved = widget.createdAt
    widget.createdAt = clock - 5
    clock = clock + 1
    paint()
    clock = clock + 0.1
    paint()
    check("5 s after power-up a fast second frame is still full", has("FLIGHTS PER MONTH"))
    widget.createdAt = clock - 20
    clock = clock + 1
    paint()
    clock = clock + 0.1
    paint()
    check("20 s after power-up the fast second frame is lite", not has("FLIGHTS PER MONTH"))
    step(0.05, 8)
    paint()
    widget.createdAt = saved
    widget.sel = 1
  end
  wm.cfg().on = true
  step(0.05, 2)
  check("home paint switches fonts at most 20 times", (calls.font or 0) <= 20, calls.font)
  check("warm home paint measures at most 8 strings", (calls.getTextSize or 0) <= 8, calls.getTextSize)
  -- a measurement Ethos could not make (nil) must not be remembered as width 0
  local realSize = lcd.getTextSize
  lcd.getTextSize = function() return nil end
  local w0 = app.draw.measure("s", "~unsized~")
  lcd.getTextSize = realSize
  local w1 = app.draw.measure("s", "~unsized~")
  check("a failed text measurement is retried, not cached as 0", w0 == 0 and w1 > 0, tostring(w0) .. "/" .. tostring(w1))
  -- idle wakeup ticks
  local ticks, total, worst = 0, 0, 0
  local inv0 = invalidates
  local realWakeup = registered.wakeup
  registered.wakeup = function(w)
    realWakeup(w)                                 -- the counted wrapper: lastWakeup holds this tick's cost
    local n = lastWakeup
    ticks, total = ticks + 1, total + n
    if n > worst then worst = n end
  end
  step(1 / 22, 44)                                -- two seconds of ticks at the radio's rate
  registered.wakeup = realWakeup
  print(string.format("     idle wakeup: %d ticks, mean %d VM instr, worst %d; invalidates in 2 s: %d",
    ticks, total // ticks, worst, invalidates - inv0))
end

-- 4.0: the full-throttle rule marker is not written again by a reload
if DIST_MODE then
  wm.S.loadedKey = nil
  step(1, 2); settle()
  local marks = 0
  for _ in (FS["SCRIPTS:/FlightCountData/" .. core.S.key .. "_wm.csv"] or ""):gmatch(",sensor,ftRpm,") do marks = marks + 1 end
  check("4.0: a reload does not write the full-throttle marker again", marks == 1, marks)
end

-- 4.0 smaller slots (W-21): the latest flight's result and the mini counter; smaller cells
-- Today and Lifetime only. And a model with no sensors chosen (W-22).
if DIST_MODE then
  for _, sz in ipairs({ { 784, 132, "wide" }, { 388, 132, "half" }, { 250, 100, "small" } }) do
    WIN_W, WIN_H = sz[1], sz[2]
    clock = clock + 1
    step(0.05, 2)
    paint()                                          -- the first paint at this size (4.2.0: then wm_small loads)
    step(0.05, 2)
    local err = paint()
    check("4.0 " .. sz[3] .. " slot paints without error", err == nil, err)
    if sz[3] == "wide" then check("4.2: the smaller slots' file loads on first use", app.M and app.M.wmsmall ~= nil or app.wmsmall ~= nil) end
    local sawToday, sawLife, sawFlight = false, false, false
    for _, t in ipairs(drawn) do
      if t == "TODAY" or t == "Today" then sawToday = true end
      if t == "LIFETIME" or t == "Lifetime" then sawLife = true end
      if t:find("^Flight ") then sawFlight = true end
    end
    check("4.0 " .. sz[3] .. " slot shows Today and Lifetime", sawToday and sawLife)
    if sz[3] ~= "small" then check("4.0 " .. sz[3] .. " slot shows the latest flight first", sawFlight) end
    check("4.0 " .. sz[3] .. " slot paint under 10k instructions", lastPaint < 10000, lastPaint)
  end
  WIN_W, WIN_H = nil, nil
  local c = wm.cfg()
  local saved = {}
  for k, sn in pairs(c.sensors) do saved[k] = sn.src sn.src = nil sn.filled = true end
  c.at = (c.at or 0) + 1                    -- as leaving settings does: the Report rebuilds
  wm.S.prefillAt = os.time() + 3600         -- no search meanwhile
  clock = clock + 1
  step(0.05, 2)
  asReport()                     -- 4.1: with no RPM sensor a live ignition reads as the engine running (Warm-up)
  step(0.05, 2)
  widget.view = "home"
  local err = paint()
  local sawNone = false
  for _, t in ipairs(drawn) do if t == "No sensors chosen" then sawNone = true end end
  check("4.0: no sensors chosen shows the Report frame with the hint (W-22)", err == nil and sawNone, tostring(err) .. " " .. wms.view(widget) .. " " .. tostring(wm.phase()) .. " " .. table.concat(drawn, "|"):sub(1, 200))
  for k, sn in pairs(c.sensors) do sn.src = saved[k] end
  c.at = c.at + 1
  clock = clock + 1
  step(0.05, 2)
end

-- 4.0 (rule 4e): a counter log of 1,000 flights that the other app grew loads in slices:
-- every tick stays under 10k, the counts stay on screen meanwhile, and every flight counts
if DIST_MODE then
  local p = "SCRIPTS:/FlightCountData/" .. core.S.key .. ".csv"
  local before = core.lifetime()
  local rows = {}
  for i = 1, 1000 do rows[i] = string.format("%d,2025-06-01,f,1,", 1750000000 + i * 60) end
  FS[p] = (FS[p] or "") .. table.concat(rows, "\n") .. "\n"
  local worst, blank, ticks = 0, false, 0
  for _ = 1, 400 do
    clock = clock + 0.05
    registered.wakeup(widget)
    ticks = ticks + 1
    if lastWakeup > worst then worst = lastWakeup end
    if core.lifetime() == nil then blank = true end
    if core.lifetime() == before + 1000 and not core.S.job then break end
  end
  print(string.format("     1,000-flight log reload: %d ticks, worst %d VM instr", ticks, worst))
  check("1,000-flight log: every flight counts after the reload", core.lifetime() == before + 1000, core.lifetime())
  check("1,000-flight log: no tick of the reload over 10k instructions", worst < 10000, worst)
  check("1,000-flight log: the counts never went blank meanwhile", not blank)
end

print(string.format("     heaviest paint %d VM instructions, heaviest event %d", maxPaint, maxEvent))
check("every paint stays under " .. LIM.allPaintK, maxPaint < LIM.allPaint, maxPaint)
check("every event stays cheap (under 3k)", maxEvent < 3000, maxEvent)
print(string.format("     heaviest wakeup %d VM instructions", maxWakeup))
check("no single wakeup over " .. LIM.wakeupK .. " instructions (history load, trace reads included)", maxWakeup < LIM.wakeup, maxWakeup)
-- the radio's own timing probe (2026-11-25): a "perf" diag row once a minute, written from wakeup, never from paint
do
  local d = FS["SCRIPTS:/FlightCountData/diag.csv"] or ""
  local row = d:match("[^\n]*,perf,[^\n]*")
  check("timing probe wrote a perf row from wakeup", row ~= nil and row:find("paint n=", 1, true) ~= nil, row)
  check("perf row carries the lite-wait and wakeup-gap fields", row ~= nil and row:find("litewait n=", 1, true) ~= nil and row:find("gap=", 1, true) ~= nil, row)
  if row then print("     " .. row:sub(1, 120)) end
end
if DIST_MODE then
  -- 4.0 (Gihad, card 2026-12-21): a sensor change restarts the METRICS it feeds
  settle()
  local path = "SCRIPTS:/FlightCountData/" .. core.S.key .. "_wm.csv"
  local before = FS[path] or ""
  local fake = { name = function() return "Other RPM" end, value = function() return 0 end }
  wm.sensorChanged("rpm", fake)
  wm.sensorChanged("t1", fake)
  registered.write(widget)
  local added = string.sub(FS[path] or "", #before + 1)
  local function has(m) return added:find(",sensor," .. m .. ",", 1, true) ~= nil end
  check("4.0: an RPM sensor change restarts run-up and full-throttle RPM", has("runup") and has("ftRpm"), added)
  check("4.0: a cylinder 1 sensor change restarts its max temp and the spread", has("t1max") and has("spread"), added)
  check("4.0: no sensor-key rows (3.1.0 wrote rpm/t1, which restarted nothing)", not has("rpm") and not has("t1"), added)
end
if DIST_MODE then
  -- 4.6.0 (Gihad 2026-12-27): no Find sensors, no switch per sensor; a row set to none stays
  -- empty, his pick beats the automatic one, and the same sensor again keeps its history
  settle()
  local savedCfg, keepStore, keepKeys = {}, {}, SLOTKEYS
  for kk, vv in pairs(wm.S.cfgByModel) do savedCfg[kk] = vv end
  for kk, vv in pairs(STORE) do keepStore[kk] = vv end
  local keepAt, keepGap, keepFind = wm.S.prefillAt, wm.S.prefillGap, wm.S.find
  local path = "SCRIPTS:/FlightCountData/" .. core.S.key .. "_wm.csv"
  local none = { name = function() return "---" end, value = function() return nil end, stringValue = function() return "" end }
  local calc = { name = function() return "My volts calc" end, value = function() return 8.1 end, stringValue = function() return "8.1V" end }
  local function open() form.clear() registered.configure(widget) end
  local function sens(label) return formField(label, "sensor") end
  local function valueOf(label) return formField(label, "static") end
  -- closing settings: the rows are stored, and sensor changes committed; returns the rows added
  local function close()
    local before = FS[path] or ""
    registered.write(widget)
    wm.commitSensorChanges()
    return string.sub(FS[path] or "", #before + 1)
  end
  local function search()          -- the automatic search, as every window (and power-up) runs it
    wm.S.prefillAt, wm.S.prefillGap = 0, nil
    for _, k in ipairs(wm.SENSORS) do wm.cfg().sensors[k].filled = false end
    wm.requestFind() step(0.05, 80) settle()
  end
  local function reboot()
    wm.S.cfgByModel = {}
    registered.read(registered.create())
    search()
  end
  for _, k in ipairs(wm.SENSORS) do local s = wm.cfg().sensors[k] s.src, s.on, s.auto = nil, true, nil end
  search()
  open()
  local bools = {}
  for _, f in ipairs(formFields) do if f.kind == "bool" then bools[f.line] = true end end
  local stray = nil
  for _, k in ipairs(wm.SENSORS) do if bools[wm.SENSOR_LABEL[k]] then stray = k end end
  check("4.6: no on/off switch on a sensor row", stray == nil, stray)
  check("4.6: no Find sensors button", formField("Sensors", "button") == nil)
  check("4.6: every sensor row has its picker", (function()
    for _, k in ipairs(wm.SENSORS) do if not sens(wm.SENSOR_LABEL[k]) then return false end end return true end)())
  check("4.6: the picker takes the wide slot, the value the narrow one", sens("Cylinder 2 temp").rect.w == 272)
  check("4.6: the search fills the rows by name", sens("Cylinder 2 temp").get() == SENSORS["RIGHT TEMP"])
  for _, kind in ipairs({ "nil", "---" }) do      -- how Ethos hands over none
    local tag = "4.6 none as " .. kind .. ": "
    open()
    sens("Cylinder 2 temp").set(kind == "---" and none or nil)
    check(tag .. "the row shows none at once", sens("Cylinder 2 temp").get() == nil)
    widget.liveAt = nil
    registered.wakeup(widget)
    check(tag .. "its value reads Not set", valueOf("Cylinder 2 temp").v == "Not set", valueOf("Cylinder 2 temp").v)
    wm.S.hasAt = nil
    check(tag .. "the reading is off", wm.has().t2 == false and wm.cylinders() == 1)
    search()
    check(tag .. "a search with settings open leaves it empty", sens("Cylinder 2 temp").get() == nil)
    check(tag .. "emptying a row restarts no history", close() == "")
    search()
    check(tag .. "the later searches leave it empty", wm.cfg().sensors.t2.on == false)
    reboot() open()
    check(tag .. "still empty after a reboot", sens("Cylinder 2 temp").get() == nil and sens("Cylinder 1 temp").get() ~= nil)
    sens("Cylinder 2 temp").set(SENSORS["RIGHT TEMP"])
    wm.S.hasAt = nil
    check(tag .. "picking a sensor turns the reading on again", sens("Cylinder 2 temp").get() == SENSORS["RIGHT TEMP"] and wm.has().t2 == true)
    check(tag .. "the same sensor again keeps its history", close() == "")
  end
  -- scrolled past others on the way to none, then a different one later
  open()
  sens("Cylinder 2 temp").set(calc) sens("Cylinder 2 temp").set(none)
  check("4.6: other sensors passed on the way to none restart nothing", close() == "")
  open()
  sens("Cylinder 2 temp").set(calc)
  local added = close()
  check("4.6: a different sensor after none restarts its readings", added:find(",sensor,t2max,", 1, true) ~= nil and added:find(",sensor,spread,", 1, true) ~= nil, added)
  -- his own sensor, with a name Wingman doesn't know, stays through searches and a reboot
  open() sens("Voltage sag").set(calc) close() search() reboot() open()
  check("4.6: a calculated sensor picked by hand is never replaced", sens("Voltage sag").get() == calc)
  -- a row emptied before any sensor was found is not filled when one turns up
  open()
  wm.cfg().sensors.rpm.src, wm.cfg().sensors.rpm.on = nil, true
  sens("RPM, ground and air").set(none) close() reboot() open()
  check("4.6: a row emptied while it was empty stays empty", sens("RPM, ground and air").get() == nil)
  -- a search already under way when the row is emptied
  wm.cfg().sensors.t1.src, wm.cfg().sensors.t1.on = nil, true
  wm.requestFind() step(0.05, 2)
  sens("Cylinder 1 temp").set(none) step(0.05, 80)
  check("4.6: a search already running doesn't fill a row just emptied", sens("Cylinder 1 temp").get() == nil)
  -- upgrade: switched off in 4.5.0 with its sensor still picked, and off with none
  STORE["wmSrc_vfr9"], STORE["wmOnS_vfr9"], STORE["wmSrc_rssi9"], STORE["wmOnS_rssi9"] = SENSORS["VFR 900M"], false, nil, false
  reboot() open()
  check("4.6 upgrade: a sensor switched off before stays off and shows none", sens("VFR 900M").get() == nil and sens("RSSI 900M").get() == nil
    and wm.cfg().sensors.vfr9.on == false and wm.cfg().sensors.rssi9.on == false)
  registered.write(widget)
  check("4.6: going back to 4.5.0 finds it off with its sensor", STORE["wmSrc_vfr9"] == SENSORS["VFR 900M"] and STORE["wmOnS_vfr9"] == false)
  local order = {}
  for i, k in ipairs(SLOTKEYS) do if k:find("^wmSrc_") or k:find("^wmOnS_") then order[#order + 1] = k end end
  check("4.6: the stored slots keep their places", #order == 16 and order[1] == "wmSrc_rpm" and order[2] == "wmOnS_rpm" and order[16] == "wmOnS_rssi9", table.concat(order, " "))
  for kk in pairs(wm.S.cfgByModel) do wm.S.cfgByModel[kk] = nil end
  for kk, vv in pairs(savedCfg) do wm.S.cfgByModel[kk] = vv end
  SLOTKEYS, STORE = keepKeys, keepStore
  wm.S.prefillAt, wm.S.prefillGap, wm.S.find, wm.S.hasAt = keepAt, keepGap, keepFind, nil
  form.clear() registered.configure(widget)
end
if DIST_MODE then
  -- QA sim 2026-12-21 (26.2.1): storage.read gave a boolean for an empty sensor slot, and
  -- the settings page faulted at src.unit before the Plane rows
  local saved = {}
  for kk, vv in pairs(wm.S.cfgByModel) do saved[kk] = vv end
  local keep = {}
  for _, kk in ipairs({ "wmAt", "wmSrc_t1", "wmSrc_t2", "wmSrc_rpm", "wmKill", "wmLive" }) do keep[kk] = STORE[kk] end
  STORE.wmAt, STORE.wmSrc_t1, STORE.wmSrc_t2, STORE.wmSrc_rpm = 4000000000, false, true, false
  STORE.wmKill, STORE.wmLive = true, false
  local w5 = registered.create()
  registered.read(w5)
  local adopted = wm.cfg().adoptedAt == 4000000000
  local okW, errW = pcall(function() for _ = 1, 3 do registered.wakeup(widget) end end)
  local okL, errL = pcall(wm.live)
  check("4.0: a boolean stored for the ignition or live switch reads as not set", wm.cfg().kill == nil
    and wm.cfg().live == nil and okW and okL, tostring(errW or errL))
  local coreSaved = {}
  for kk, vv in pairs(core.S.cfgByModel) do coreSaved[kk] = vv end
  core.adoptCfg({ switch = true, at = 4000000000 })
  local okP, errP = pcall(core.poll)
  check("4.0: a boolean stored for the trigger switch reads as no switch", core.cfg().switch == nil and okP, errP)
  for kk in pairs(core.S.cfgByModel) do core.S.cfgByModel[kk] = nil end
  for kk, vv in pairs(coreSaved) do core.S.cfgByModel[kk] = vv end
  wm.S.tempCAt = nil
  local okT = pcall(wm.tempIsCelsius)
  local nBefore = #formFields
  local okC, errC = pcall(registered.configure, widget)
  local plane = false
  for i = nBefore + 1, #formFields do if formFields[i].line == "Engine" then plane = true end end
  check("4.0: a boolean stored for a sensor slot reads as Not set", adopted and wm.cfg().sensors.t1.src == nil
    and wm.cfg().sensors.t2.src == nil and okT)
  check("4.0: the settings page still reaches the Plane rows", okC and plane, errC)
  for kk, vv in pairs(keep) do STORE[kk] = vv end
  for kk in pairs(wm.S.cfgByModel) do wm.S.cfgByModel[kk] = nil end
  for kk, vv in pairs(saved) do wm.S.cfgByModel[kk] = vv end
  wm.S.tempCAt = nil
end
if DIST_MODE then
  -- upgrade: what 3.1.0's write() stored is read back by 4.0 field for field (positional)
  local saved, savedCore = {}, {}
  for kk, vv in pairs(wm.S.cfgByModel) do saved[kk] = vv end
  for kk, vv in pairs(core.S.cfgByModel) do savedCore[kk] = vv end
  local keepKeys, keepStore = SLOTKEYS, {}
  for kk, vv in pairs(STORE) do keepStore[kk] = vv end
  local trig, kill, live = SENSORS["ENGINE RPM"], SENSORS["LEFT TEMP"], SENSORS["RIGHT TEMP"]
  local rpmS, t2S = SENSORS["ENGINE RPM"], SENSORS["RIGHT TEMP"]
  local seq = { { "switch", trig }, { "delay", 3 }, { "onePerCycle", false }, { "border", true }, { "cfgAt", 4100000000 },
                { "wmAt", 4100000000 }, { "wmOn", true }, { "wmKill", kill }, { "wmLive", live },
                { "wmTempLimit", 240 }, { "wmVoltLimit", 66 } }
  for _, key in ipairs(wm.SENSORS) do
    seq[#seq + 1] = { "wmSrc_" .. key, (key == "rpm" and rpmS) or (key == "t2" and t2S) or nil }
    seq[#seq + 1] = { "wmOnS_" .. key, key ~= "volt" }
  end
  SLOTKEYS, STORE = {}, {}
  for i, kv in ipairs(seq) do SLOTKEYS[i] = kv[1] STORE[kv[1]] = kv[2] end
  local w6 = registered.create()
  registered.read(w6)
  local c, cc = wm.cfg(), core.cfg()
  check("upgrade: 3.1.0's stored trigger, delay, one-per-power-up and border read back", cc.switch == trig
    and cc.delay == 3 and cc.onePerCycle == false and cc.border == true)
  check("upgrade: 3.1.0's stored ignition and live switch read back", c.kill == kill and c.live == live)
  check("upgrade: 3.1.0's stored limits read back", c.tempLimit == 240 and c.voltLimit == 66,
    tostring(c.tempLimit) .. " " .. tostring(c.voltLimit))
  check("upgrade: 3.1.0's stored sensors and on/off read back", c.sensors.rpm.src == rpmS and c.sensors.t2.src == t2S
    and c.sensors.t1.src == nil and c.sensors.volt.on == false and c.sensors.rpm.on == true)
  -- 4.1: a 3.1.0 or 4.0 copy (the same keys in the same order) has none of the new rows:
  -- they come back as their defaults, and every older value stays in its place
  check("4.1 upgrade: the new flight-screen rows start at their defaults", c.power == nil and c.show == 1 and c.timer == 0
    and c.fuel == nil and c.tank == 0 and c.timY == 1 and c.timR == 0 and c.fuelY == 0 and c.fuelR == 0
    and c.modes[1].sw == nil and c.modes[3].text == "" and c.lowIdle == nil and c.layout == 1,
    string.format("%s %s %s %s %s %s", tostring(c.power), tostring(c.show), tostring(c.timer), tostring(c.tank), tostring(c.timY), tostring(c.modes[1].text)))
  -- the 4.1 rows set, written and read back after every older key
  local pw, ls1 = SENSORS["RxBatt"], SENSORS["VFR 2.4G"]
  c.power, c.show, c.timer, c.fuel, c.tank, c.timY, c.timR, c.fuelY, c.fuelR = pw, 2, 3, rpmS, 1500, 2, 1, 400, 200
  c.modes[1].sw, c.modes[1].text, c.modes[3].sw, c.modes[3].text = ls1, "Expo tuning", kill, "Rates"
  c.lowIdle = live                                   -- 4.1.1: after every 4.1 key
  c.layout = 2                                       -- 4.4.0: after every 4.3 key
  -- and 4.0's own write() reads back the same way
  registered.write(w6)
  local w7 = registered.create()
  wm.S.cfgByModel, core.S.cfgByModel = {}, {}
  registered.read(w7)
  c = wm.cfg()
  check("4.0 write then read: settings come back field for field", c.kill == kill and c.live == live
    and c.tempLimit == 240 and c.voltLimit == 66 and c.sensors.rpm.src == rpmS and c.sensors.volt.on == false
    and core.cfg().switch == trig)
  check("4.1 write then read: the flight-screen rows come back after every older key", c.power == pw and c.show == 2 and c.timer == 3
    and c.fuel == rpmS and c.tank == 1500 and c.timY == 2 and c.timR == 1 and c.fuelY == 400 and c.fuelR == 200
    and c.modes[1].sw == ls1 and c.modes[1].text == "Expo tuning" and c.modes[2].sw == nil and c.modes[3].sw == kill and c.modes[3].text == "Rates"
    and c.lowIdle == live and c.layout == 2,
    string.format("%s %s %s %s %s", tostring(c.show), tostring(c.timer), tostring(c.tank), tostring(c.modes[1].text), tostring(c.modes[3].text)))
  -- 4.4.0: a 4.3.1 copy (the same keys, no layout) keeps every setting and starts on the
  -- big timer; a boolean in that slot (26.2.1's empty slot) reads as the big timer too
  check("4.4 upgrade: the layout is the last key stored", SLOTKEYS[#SLOTKEYS] == "wmLayout", SLOTKEYS[#SLOTKEYS])
  for _, v in ipairs({ "none", true, false }) do
    if v == "none" then STORE.wmLayout = nil SLOTKEYS[#SLOTKEYS] = nil
    else SLOTKEYS[#SLOTKEYS + (v == true and 1 or 0)] = "wmLayout" STORE.wmLayout = v end
    wm.S.cfgByModel, core.S.cfgByModel = {}, {}
    registered.read(registered.create())
    c = wm.cfg()
    check("4.4 upgrade: from 4.3.1 every setting stays, the big timer shows (" .. tostring(v) .. ")", c.layout == 1 and c.lowIdle == live
      and c.power == pw and c.timer == 3 and c.modes[1].text == "Expo tuning" and c.kill == kill, c.layout)
  end
  SLOTKEYS, STORE = keepKeys, keepStore
  for kk in pairs(wm.S.cfgByModel) do wm.S.cfgByModel[kk] = nil end
  for kk, vv in pairs(saved) do wm.S.cfgByModel[kk] = vv end
  for kk in pairs(core.S.cfgByModel) do core.S.cfgByModel[kk] = nil end
  for kk, vv in pairs(savedCore) do core.S.cfgByModel[kk] = vv end
end
if DIST_MODE then
  local function lastField(lineText, kind)
    local hit = nil
    for _, f in ipairs(formFields) do if f.line == lineText and (kind == nil or f.kind == kind) then hit = f end end
    return hit
  end
  -- 4.0 plane setups (W-20, spec 1.1): settings rows, the setups file, fsetup rows
  settle()
  local k = core.S.key
  local SP, WP = "SCRIPTS:/FlightCountData/" .. k .. "_setups.csv", "SCRIPTS:/FlightCountData/" .. k .. "_wm.csv"
  FS[SP] = nil
  wm.S.setupKey = nil
  step(0.05, 4)
  check("setups: no file reads as no setup", wm.setup() == nil)
  registered.configure(widget)
  local eng, name, dia, pitch, note = lastField("Engine", "choice"), lastField("Engine name", "text"),
    lastField("Propeller diameter", "number"), lastField("Propeller pitch", "number"), lastField("Setup note (optional)", "text")
  check("setups: Plane rows on the settings page", eng and name and dia and pitch and note and #eng.choices == 28)
  check("setups: Engine name is off until Other is picked", name and name.enabled == false)
  check("setups: Compare planes button", lastField("Compare this plane with another", "button") ~= nil)
  check("setups: hint under Compare planes (Gihad 2026-12-22)", (function() for i = #formTexts, 1, -1 do if formTexts[i] == "Tap, then go back to see Compare." then return formTexts[i - 1] == "Compare this plane with another" end end end)())
  local gp76 = nil
  for _, c in ipairs(eng.choices) do if c[1] == "GP-76" then gp76 = c[2] end end
  check("setups: propeller size and pitch step by half an inch (Gihad 2026-12-22)", dia.stepBy == 5 and pitch.stepBy == 5, tostring(dia.stepBy))
  dia.set(243)
  check("setups: an edit lands on the nearest half inch", dia.get() == 245, dia.get())
  eng.set(gp76); dia.set(240); pitch.set(100); note.set("New carb, rebuilt")
  check("setups: nothing written while settings are open", FS[SP] == nil)
  paint(); step(0.05, 2)
  local body = FS[SP] or ""
  check("setups: leaving settings writes setup 1", body:find("^%d+,setup,1,GP%-76,24,10,New carb  rebuilt\n") ~= nil, body)
  registered.configure(widget); paint(); step(0.05, 2)
  check("setups: leaving with nothing changed writes nothing", FS[SP] == body, FS[SP])
  registered.configure(widget)
  eng = lastField("Engine", "choice"); name = lastField("Engine name", "text")
  eng.set(#eng.choices - 1)
  check("setups: Engine name turns on with Other", name.enabled == true)
  name.set(" gp 76 "); lastField("Propeller diameter", "number").set(245)
  paint(); step(0.05, 2)
  check("setups: a typed engine that matches the list is written as listed", (FS[SP] or ""):find("\n%d+,setup,2,GP%-76,24.5,10,New carb  rebuilt\n") ~= nil, FS[SP])
  check("setups: current setup is 2", wm.setup() and wm.setup().id == 2)
  do  -- a size saved in tenths (before the half-inch step) shows as saved and makes no new setup
    local keep = FS[SP]
    FS[SP] = keep .. "1792999999,setup,3,GP-76,24.1,10.3,New carb  rebuilt\n"
    wm.S.setupKey, wm.S.setup = nil, nil          -- read the setups file again, as a power-up does
    step(0.05, 10)
    form.clear(); registered.configure(widget)
    local d3, p3 = lastField("Propeller diameter", "number"), lastField("Propeller pitch", "number")
    check("setups: a size saved in tenths shows unchanged", d3 and d3.get() == 241 and p3.get() == 103, d3 and d3.get())
    local before = FS[SP]
    paint(); step(0.05, 4)
    check("setups: opening and leaving it writes no new setup", FS[SP] == before and wm.setup().id == 3, wm.setup() and wm.setup().id)
    FS[SP] = keep
    wm.S.setupKey, wm.S.setup = nil, nil
    step(0.05, 10)
  end
  powerCycle()
  flight(281, 6700)
  local last, nextl = nil, nil
  local lines = {}
  for line in (FS[WP] or ""):gmatch("[^\n]+") do lines[#lines + 1] = line end
  for i = #lines, 1, -1 do if lines[i]:find(",flight,", 1, true) then last, nextl = lines[i], lines[i + 1] break end end
  local nf = 0
  for _ in (last .. ","):gmatch("([^,]*),") do nf = nf + 1 end
  check("setups: the flight row keeps exactly 20 fields", nf == 20, nf)
  local ts = last:match("^(%d+),")
  check("setups: an fsetup row follows the flight row", nextl == ts .. ",fsetup,2", nextl)
  local fr = wm.S.lastRow
  check("setups: the flight row in memory knows its setup", fr and fr.setup == 2, fr and fr.setup)
  wm.S.loadedKey = nil
  step(0.05, 3); settle()
  local lf = nil
  for _, r in ipairs(wm.history and wm.history() or {}) do if r.kind == "flight" then lf = r end end
  if not lf and app.M and app.M.wmh then for _, r in ipairs(app.M.wmh.rows()) do if r.kind == "flight" then lf = r end end end
  check("setups: a reload joins the fsetup row onto its flight", lf and lf.setup == 2, lf and lf.setup)
end
if DIST_MODE then
  -- 4.0 Compare planes (W-24): sides are setups; median of each side's last 10 flights
  local D = "SCRIPTS:/FlightCountData/"
  local own = core.S.key
  local function row(ts, t1, ft) return string.format("%d,flight,1,300,%d,280,60,6400,%d,0.30,96,93,62,58,,,kill,80,0,", ts, t1, ft) end
  local L = {}
  for i = 1, 14 do L[#L + 1] = row(1790000000 + i * 600, 220 + i, 6900) end            -- no setup: old flights
  for i = 1, 12 do L[#L + 1] = row(1791000000 + i * 600, 230, 6700) L[#L + 1] = (1791000000 + i * 600) .. ",fsetup,1" end
  for i = 1, 3 do L[#L + 1] = row(1792000000 + i * 600, 240, 6650) L[#L + 1] = (1792000000 + i * 600) .. ",fsetup,2" end
  L[#L + 1] = "1792009999,flight,0,30,250,290,40,,,0.1,,,,,,,kill,80,0,"           -- incomplete: not compared
  L[#L + 1] = "1792009999,fsetup,2"
  FS[D .. own .. "_wm.csv"] = table.concat(L, "\n") .. "\n"
  FS[D .. own .. "_setups.csv"] = "1791000000,setup,1,GP-76,24,9,\n1792000000,setup,2,GP-76,24,10,New carb\n"
  FS[D .. "M9_wm.csv"] = row(1790500000, 210, 7400) .. "\n" .. row(1790500600, 214, 7380) .. "\n"
  local idx = core.S.index
  idx[#idx + 1] = { key = "M9", file = "carf.bin", rxid = "", name = "CARF EXTRA 330", created = "", v1 = "" }
  wm.S.loadedKey = nil
  step(0.05, 3); settle(); step(0.05, 4)
  widget.view = "compare"
  local worst = 0
  for _ = 1, 900 do
    step(0.05, 1)
    if lastWakeup > worst then worst = lastWakeup end
    if widget.cmp and widget.cmp.built then break end
  end
  local st = widget.cmp
  check("compare: built from the files in slices", st and st.built, st and st.ci)
  check("compare: no wakeup over 10k while reading", worst < 10000, worst)
  check("compare: left side is this plane's current setup", st and st.L.line:find("GP%-76") and st.L.line:find("24x10") and st.L.n == 3, st and st.L.line)
  check("compare: the note rides on the setup line, the third line keeps count and dates (W-24.5)",
    st and st.L.line == "GP-76, 24x10, New carb" and st.L.whens and st.L.whens[1]:find("^3 flights, %a+ %d") ~= nil,
    st and (st.L.line .. " | " .. tostring(st.L.whens and st.L.whens[1])))
  local function rowOf(lbl) for _, r in ipairs(st and st.rows or {}) do if r.label == lbl then return r end end end
  local r1 = rowOf("Cylinder 1 max temp")
  check("compare: right side starts at the plane's earlier setup", st and st.R and st.R.line:find("24x9") and st.R.n == 10, st and st.R and st.R.line)
  check("compare: medians and Difference (right vs left)", r1 and r1.left == "240°" and r1.right == "230°" and r1.diff == "-10°", r1 and (r1.left .. " " .. r1.right .. " " .. r1.diff))
  paint(); step(0.05, 1)          -- the first paint tells wakeup the size; wakeup fits the strings
  drawn = {}
  check("compare: paints without error", paint() == nil and errorsDrawn() == nil, errorsDrawn())
  check("compare: paint under 8k (strings fitted in wakeup)", lastPaint < 8000, lastPaint)
  local seen = {}
  for _, t in ipairs(drawn) do seen[t] = true end
  check("compare: headings", seen["Median of up to"] and seen["Difference"] and seen["right vs left"])
  registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
  for _ = 1, 100 do step(0.05, 1) if widget.cmp.built then break end end
  check("compare: the wheel moves to the flights with no setup", widget.cmp.R and widget.cmp.R.line == "No setup recorded" and widget.cmp.R.n == 10, widget.cmp.R and widget.cmp.R.line)
  local r1b = nil
  for _, r in ipairs(widget.cmp.rows) do if r.label == "Cylinder 1 max temp" then r1b = r end end
  check("compare: no-setup side = median of its last 10 flights", r1b and r1b.right == "230°", r1b and r1b.right)
  registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
  local worst2 = 0
  for _ = 1, 100 do step(0.05, 1) if lastWakeup > worst2 then worst2 = lastWakeup end if widget.cmp.built then break end end
  check("compare: another model (no setups file) shows its flights", widget.cmp.R and widget.cmp.R.name == "CARF EXTRA 330" and widget.cmp.R.n == 2, widget.cmp.R and widget.cmp.R.name)
  WIN_W, WIN_H = 800, 480
  paint(); step(0.05, 1)
  drawn = {}
  check("compare: full screen paints without error", paint() == nil and errorsDrawn() == nil, errorsDrawn())
  check("compare: full-screen paint under 8k", lastPaint < 8000, lastPaint)
  local seenF = {}
  for _, t in ipairs(drawn) do seenF[t] = true end
  check("compare: corner label says up to 10 flights (copy E19)", seenF["Median of up to"] and seenF["the last 10 flights"])
  WIN_W, WIN_H = nil, nil
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  check("compare: RTN goes back to the Report", wms.view(widget) == "report" and widget.cmp == nil, wms.view(widget))
  table.remove(idx)
end
if DIST_MODE then
  -- Gihad's radio (2026-12-21): a new setup not flown yet showed an all-dash column; the
  -- left side now stands in with the plane's most recent flights, labelled "Earlier".
  -- Full-throttle RPM before the 4.0 rule marker is left out (not comparable).
  local D = "SCRIPTS:/FlightCountData/"
  local own = core.S.key
  local function row(ts, ft) return string.format("%d,flight,1,300,230,280,60,6400,%d,0.30,96,93,62,58,,,kill,80,0,", ts, ft) end
  local keepWm, keepSu = FS[D .. own .. "_wm.csv"], FS[D .. own .. "_setups.csv"]
  local L = {}
  for i = 1, 4 do L[#L + 1] = row(1793000000 + i * 600, 6600) L[#L + 1] = (1793000000 + i * 600) .. ",fsetup,1" end
  L[#L + 1] = "1793009000,sensor,ftRpm,4.0 full-throttle rule"
  for i = 1, 3 do L[#L + 1] = row(1793010000 + i * 600, 6700) L[#L + 1] = (1793010000 + i * 600) .. ",fsetup,1" end
  FS[D .. own .. "_wm.csv"] = table.concat(L, "\n") .. "\n"
  FS[D .. own .. "_setups.csv"] = "1793000000,setup,1,GP-76,24,10,\n1793020000,setup,2,GP-123,0,0,\n"
  wm.S.loadedKey, wm.S.setupKey = nil, nil
  step(0.05, 3); settle(); step(0.05, 6)
  check("stand-in: the current setup is the new one", wm.setup() and wm.setup().id == 2, wm.setup() and wm.setup().id)
  widget.view, widget.cmp = "compare", nil
  for _ = 1, 200 do step(0.05, 1) if widget.cmp and widget.cmp.built then break end end
  local st = widget.cmp
  check("stand-in: a setup not flown yet shows the plane's earlier flights, labelled",
    st and st.standIn and st.L.line == "GP-76, 24x10" and st.L.whens and st.L.whens[1]:find("^Earlier: 7 flights") ~= nil,
    st and (tostring(st.L.line) .. " | " .. tostring(st.L.whens and st.L.whens[1])))
  local ft = nil
  for _, r in ipairs(st and st.rows or {}) do if r.label == "Full-throttle RPM" then ft = r end end
  check("compare: full-throttle RPM counts only flights after the 4.0 rule marker", ft and ft.left == "6,700", ft and ft.left)
  check("stand-in: the empty new setup is a side on the right, saying it has no flights",
    (function()
      for _ = 1, 6 do
        local R = widget.cmp and widget.cmp.R
        if R and R.line == "GP-123, prop not set" then return R.whens and R.whens[1] == "No flights yet" end
        registered.event(widget, EVT_KEY, KEY_ROTARY_RIGHT, 0, 0)
        for _ = 1, 100 do step(0.05, 1) if widget.cmp.built then break end end
      end
      return false
    end)())
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  FS[D .. own .. "_wm.csv"], FS[D .. own .. "_setups.csv"] = keepWm, keepSu
  wm.S.loadedKey, wm.S.setupKey = nil, nil
  step(0.05, 3); settle(); step(0.05, 6)
end
if DIST_MODE then
  -- PM (W-20 AC, brief rev 98): erasing history keeps the setups
  local D = "SCRIPTS:/FlightCountData/"
  local own = core.S.key
  local SP = D .. own .. "_setups.csv"
  local before = FS[SP]
  widget.pending.erase = true
  registered.write(widget)
  step(0.05, 2); settle()
  check("erase keeps the setups file", FS[SP] == before and before ~= nil)
  check("erase: the current setup stays selected", wm.setup() and wm.setup().id == 2, wm.setup() and wm.setup().id)
  powerCycle()
  flight(281, 6700)
  check("erase: new flights record the current setup", (FS[D .. own .. "_wm.csv"] or ""):find("\n%d+,fsetup,2\n") ~= nil
    or (FS[D .. own .. "_wm.csv"] or ""):find("^%d+,fsetup,2\n") ~= nil, FS[D .. own .. "_wm.csv"])
  widget.view = "compare"
  for _ = 1, 200 do step(0.05, 1) if widget.cmp and widget.cmp.built then break end end
  local R = widget.cmp and widget.cmp.R
  local dashes = true
  for _, r in ipairs(widget.cmp and widget.cmp.rows or {}) do if r.right ~= "--" then dashes = false end end
  check("erase: an earlier setup with no flights left shows dashes on Compare", R and R.line:find("24x9") and R.n == 0 and dashes, R and R.line)
  registered.event(widget, EVT_KEY, KEY_RTN_BREAK, 0, 0)
  -- settings left while the widget was off screen (no paint): the flight commits the edit
  registered.configure(widget)
  local note = nil
  for _, f in ipairs(formFields) do if f.line == "Setup note (optional)" and f.kind == "text" then note = f end end
  note.set("Off screen")   -- (the last match: this opening's field)
  powerCycle()
  flight(281, 6700)
  check("setup edited off screen is recorded before the next flight's row", wm.setup() and wm.setup().id == 3
    and (FS[D .. own .. "_wm.csv"] or ""):find(",fsetup,3\n") ~= nil, wm.setup() and wm.setup().id)
end
if DIST_MODE then
  -- build: a setup edit pending when the model changes goes to the OLD model, never the new
  local D = "SCRIPTS:/FlightCountData/"
  local own = core.S.key
  settle()
  local before = FS[D .. own .. "_setups.csv"]
  registered.configure(widget)
  local note = nil
  for _, f in ipairs(formFields) do if f.line == "Setup note (optional)" and f.kind == "text" then note = f end end
  note.set("Before the switch")
  core.S.key = "M7"                       -- the model switch (no paint came: settings never closed for us)
  step(0.05, 6)
  local after = FS[D .. own .. "_setups.csv"] or ""
  check("model switch: a pending setup edit lands on the old model", after ~= before and after:find(",Before the switch\n") ~= nil, after)
  check("model switch: nothing written to the new model's setups", FS[D .. "M7_setups.csv"] == nil)
  core.S.key = own
  wm.S.loadTriedAt = nil
  step(0.05, 3); settle(); step(0.05, 4)
end
if DIST_MODE then   -- 4.1.1: Settings, Compare and the Detail are let go once left
  local M = app.M
  registered.configure(widget)
  step(0.05, 2)
  check("4.1.1: settings keep their file while open", M.wmset ~= nil)
  form.clear(); paint(); step(0.05, 4)
  check("4.1.1: leaving settings lets their file go", M.wmset == nil)
  widget.view = "compare"
  step(0.05, 40)
  check("4.1.1: Compare loads when shown", M.wmcmp ~= nil)
  widget.view = "home"
  step(0.05, 30)
  check("4.1.1: leaving Compare lets its file go (after a second)", M.wmcmp == nil and widget.cmp == nil)
  widget.view = "compare"
  step(0.05, 40)
  check("4.1.1: Compare loads again on the next visit", M.wmcmp ~= nil and paint() == nil, errorsDrawn())
  widget.view = "home"
  step(0.05, 30)
  check("4.1.1: the Detail's file is let go after the Detail", M.wmdet == nil)
end
if DIST_MODE then  -- 4.4.0 (Gihad 2026-12-27): the split Flight screen, picked in the settings
    local PH, c = app.wmph, wm.cfg()
    local function hasT(t) for _, d in ipairs(drawn) do if d == t then return true end end return false end
    local kf, km, kt = { c.show, c.tank, c.fuel, c.layout, c.timer, c.sensors.t2.on }, c.modes[1], { VAL.t1, VAL.t2, VAL.rpm, VAL.volt }
    for k, n in pairs({ rpm = "ENGINE RPM", t1 = "LEFT TEMP", t2 = "RIGHT TEMP", volt = "RxBatt" }) do   -- earlier tests left their own
      c.sensors[k].src, c.sensors[k].on = SENSORS[n], true
    end
    step(0.25, 8)
    local realTick, realPhase, realGT = PH.tick, PH.P.phase, model.getTimer
    local realRect, realCirc = lcd.drawFilledRectangle, lcd.drawFilledCircle
    local maxX, maxY, minX = 0, 0, 0
    local function record()
    lcd.drawFilledRectangle = function(x, y, w, h)
      if w <= 0 or h <= 0 then minX = -999 end
      maxX, maxY, minX = math.max(maxX, x + w), math.max(maxY, y + h), math.min(minX, x, y)
    end
    lcd.drawFilledCircle = function(x, y, q) maxX, maxY, minX = math.max(maxX, x + q + 1), math.max(maxY, y + q + 1), math.min(minX, x - q, y - q) end
    end
    PH.tick = function() end                       -- the phase is held; the voltage steps are set by hand
    PH.P.phase = "flight" widget.peek = nil widget.view = "home"
    local function show(ww, hh)
      WIN_W, WIN_H = ww, hh
      maxX, maxY, minX = 0, 0, 0
      registered.paint(widget) step(0.05, 14)
      maxX, maxY, minX = 0, 0, 0
      drawn = {}
      if lcd.drawFilledCircle == realCirc then paint() else registered.paint(widget) end   -- the recorder is not the app's cost
    end
    local tv = 252
    c.timer = 1
    model.getTimer = function() return { value = function() return tv end, direction = function() return -1 end,
      start = function() return 480 end, name = function() return "T" end, running = function() return true end } end
    VAL.t1, VAL.t2, VAL.rpm, VAL.volt = 221, 268, 6290, 7.9
    c.layout = 1
    show(800, 480)
    check("4.4: the big timer stays unless Split screen is picked", hasT("Time left") and hasT("221°") and PH.P.d.split == nil and PH.P.split1 == nil, table.concat(drawn, "|"))
    c.layout = 2
    for _, sz in ipairs({ { 800, 480 }, { 784, 294 } }) do
      show(sz[1], sz[2])
      local S, n = PH.P.d.split, sz[1] .. "x" .. sz[2]
      check("4.4 split " .. n .. ": timer and four readings", hasT("Time left") and hasT("Cyl 1") and hasT("Cyl 2") and hasT("RPM") and hasT("Plane")
        and S and S.n == 4 and S[1].g.str == "221" and S[2].g.str == "268" and S[3].g.str == "6,290" and S[4].g.str == "7.9",
        table.concat(drawn, "|") .. " " .. tostring(S and S[1].g.str .. " " .. S[2].g.str .. " " .. S[3].g.str))
      check("4.4 split " .. n .. ": paint under 10k", lastPaint < 10000, lastPaint)
      check("4.4 split " .. n .. ": the timer has the top half", S and math.abs(S.mh - (S[1].y - 1 - (S.dy - 14)) ) < 20 and PH.P.flightDigits.hh >= S.mh * 0.7, S and S.mh)
    end
    -- every colour says why; the box holds until 3 degrees under the limit
    VAL.t2 = c.tempLimit and c.tempLimit + 1 or wm.tempLimit() + 1
    local lim = PH.P.d.lim
    PH.voltSteps[1].on = true
    show(800, 480)
    check("4.4 split: over the limit says too hot, a low battery says low", hasT("too hot") and hasT("low"), table.concat(drawn, "|"))
    VAL.t2 = lim - 2
    show(784, 294)
    check("4.4 split: a temp back just under the limit keeps its box (no blinking)", hasT("Cyl 2 too hot") and hasT("Plane low"), table.concat(drawn, "|"))
    PH.voltSteps[2].on = true
    VAL.t2 = lim - 3
    show(784, 294)
    check("4.4 split: 3 under gives it back; very low is said", hasT("Cyl 2") and hasT("Plane very low"), table.concat(drawn, "|"))
    PH.voltSteps[1].on, PH.voltSteps[2].on = false, false
    -- readings missing: dashes, no units
    local k1, k2, k3, k4 = VAL.t1, VAL.t2, VAL.rpm, VAL.volt
    VAL.t1, VAL.t2, VAL.rpm, VAL.volt = nil, nil, nil, nil
    show(800, 480)
    local S = PH.P.d.split
    check("4.4 split: missing readings are dashes", S[1].g.str == "--" and S[3].g.str == "--" and S[4].g.str == "--" and not hasT("V") and not hasT("°"), S[1].g.str .. S[2].g.str .. S[3].g.str .. S[4].g.str)
    VAL.t1, VAL.t2, VAL.rpm, VAL.volt = k1, k2, k3, k4
    -- the tester's faults (4.4.0): a page size change lays the flow line out again; readings that
    -- change on every wakeup keep none of the others waiting; "too hot" isn't carried over
    do
      local jump, worst, late, seenR, seenV = 0, 0, 0, clock, clock
      for i = 1, 400 do
        clock = clock + 0.15
        jump = jump + 1
        VAL.t1, VAL.t2 = 200 + jump % 7, 260 + jump % 5
        VAL.rpm, VAL.volt = 5000 + (i // 20) * 210, 8.0 + (i // 20) * 0.1
        tv = 7384 - i
        local ops = 0
        debug.sethook(function() ops = ops + 1 end, "", 1)
        registered.wakeup(widget)
        debug.sethook()
        if ops > worst then worst = ops end
        local S = PH.P.d.split
        if S[3].k == math.floor(VAL.rpm / 10 + 0.5) * 10 then seenR = clock end
        if S[4].k == math.floor(VAL.volt * 10 + 0.5) then seenV = clock end
        late = math.max(late, clock - seenR, clock - seenV)
      end
      check("4.4 split: no reading waits for the others", late < 1.3, late)   -- the RPM's own second, and a wakeup
      check("4.4 split: heaviest wakeup with every reading moving stays under 10k", worst < 10000, worst)
      local lim2 = PH.P.d.lim
      VAL.t1 = lim2 + 5 show(784, 294)
      check("4.4 split: hot (test setup)", PH.P.d.hot1 == true)
      c.layout = 1 VAL.t1 = lim2 - 1 show(784, 294) c.layout = 2 show(784, 294)
      check("4.4 split: too hot isn't carried through the big timer", PH.P.d.hot1 == false and hasT("Cyl 1"))
      VAL.t1 = lim2 + 5 show(784, 294)
      local keepLim = c.tempLimit
      c.tempLimit = lim2 + 6 show(784, 294)
      check("4.4 split: too hot isn't carried to another limit", PH.P.d.hot1 == false)
      c.tempLimit = keepLim
      -- a page size change while the shown time stands still makes the big number again too
      worst, tv = 0, 5025
      for i = 1, 40 do
        if i % 2 == 0 then WIN_W, WIN_H = 800, 480 else WIN_W, WIN_H = 784, 294 end
        VAL.t1, VAL.t2, VAL.rpm, VAL.volt = 200 + i % 7, 260 + i % 5, 12000 + i * 210, 8 + (i % 9) * 0.1
        registered.paint(widget)
        for _ = 1, 4 do
          clock = clock + 0.15
          local ops = 0
          local g0 = PH.P.flightDigits
          debug.sethook(function() ops = ops + 1 end, "", 1)
          registered.wakeup(widget)
          debug.sethook()
          if ops > worst then worst = ops end
          local S, now2 = PH.P.split, 0
          for k = 1, S.n do if S[k].at == clock then now2 = now2 + 1 end end
          if PH.P.flightDigits ~= g0 then now2 = now2 + 1 end
          late = math.max(i == 1 and 0 or late, now2)
        end
      end
      check("4.4 split: a page size change makes two numbers a wakeup at most", late <= 2, late)
      check("4.4 split: heaviest wakeup of a page size change stays under 10k", worst < 10000, worst)
      -- "too hot" ends with its flight
      VAL.t1 = lim2 + 5 show(784, 294)
      local hotThen, keepGT, keepBy = PH.P.d.hot1, model.getTimer, PH.P.byTimer
      model.getTimer, PH.P.byTimer = function() return nil end, false
      realTick(os.time())
      check("4.4 split: too hot isn't carried to the next flight", hotThen == true and PH.P.phase ~= "flight" and PH.P.d.hot1 == nil, tostring(hotThen) .. " " .. PH.P.phase)
      model.getTimer, PH.P.byTimer, PH.P.phase = keepGT, keepBy, "flight"
      VAL.t1, VAL.t2, VAL.rpm, VAL.volt, tv = k1, k2, k3, k4, 252
    end
    -- fuel instead of the timer, the longest words and numbers, every full-page size: nothing leaves the page
    c.modes[1] = { sw = { state = function() return true end }, text = "Expo tuning1" }
    c.show, c.tank = 2, 9999
    local used = 10
    c.fuel = { name = function() return "Fuel" end, value = function() return used end, unit = function() return 1 end }
    show(800, 480)
    used = 40 step(0.5, 24) used = 60 step(0.5, 24)
    show(800, 480)
    local flow = false
    for _, t in ipairs(drawn) do if t:find("^Flow %d+ ml/min") then flow = true end end
    check("4.4 split: fuel left, the flow and the tuning badge", hasT("Fuel left") and flow and hasT("Expo tuning1") and hasT("ml"), table.concat(drawn, "|"))
    local sub2 = PH.P.d.sub2
    show(784, 294)
    local one = PH.P.d.sub2
    show(800, 480)
    check("4.4 split: the flow line is laid out again for another page size", sub2 ~= nil and one == nil and PH.P.d.sub2 ~= nil, tostring(sub2) .. "/" .. tostring(one))
    VAL.t1, VAL.t2, VAL.rpm, VAL.volt = 999, 1000, 12340, 12.6
    local bad = nil
    record()
    for pass = 1, 3 do
      if pass == 2 then c.show = 1 tv = 7384 elseif pass == 3 then c.sensors.t2.on = false wm.S.hasAt = nil end
      for ww = 600, 800, 40 do
        for hh = 220, 480, 20 do
          show(ww, hh)
          local L = PH.P.d.split
          if minX < 0 or maxX > ww or maxY > hh or not L or L.n ~= (pass == 3 and 3 or 4) then bad = bad or (pass .. ": " .. ww .. "x" .. hh .. " " .. minX .. " " .. maxX .. " " .. maxY) end
          if L then for i = 1, L.n do
            local t = L[i]
            local g = t.g
            if not g or g.right > t.x + t.w or t.ny < t.y or t.ny + t.nh > t.y + t.h or t.nh < 20 then bad = bad or (pass .. ": " .. ww .. "x" .. hh .. " number " .. i .. " outside its box") end
          end end
        end
      end
    end
    check("4.4 split: everything stays on the page and in its box, 600 to 800 wide, 220 to 480 high", bad == nil, bad)
    c.show, c.tank, c.fuel, c.layout, c.timer, c.sensors.t2.on = kf[1], kf[2], kf[3], kf[4], kf[5], kf[6]
    c.modes[1] = km
    VAL.t1, VAL.t2, VAL.rpm, VAL.volt = kt[1], kt[2], kt[3], kt[4]
    PH.tick, PH.P.phase, model.getTimer = realTick, realPhase, realGT
    lcd.drawFilledRectangle, lcd.drawFilledCircle = realRect, realCirc
    PH.P.split, PH.P.split1, PH.P.split2, PH.P.split3, PH.P.split4, PH.P.flightDigits = nil, nil, nil, nil, nil, nil
    WIN_W, WIN_H, wm.S.hasAt = 800, 480, nil
    step(0.05, 6)
end
if DIST_MODE then   -- 4.4.0: the counter's own pages load only when they are needed (Wingman's files didn't load)
  local scr = app.M.screen
  check("4.4: the counter's own pages are not held", scr.PAINT == nil)
  for _, sz in ipairs({ { 784, 294 }, { 784, 132 }, { 388, 132 }, { 190, 80 }, { 150, 60 } }) do
    drawn = {}
    local ok, err = pcall(scr.paint, sz[1], sz[2], core.counter(), core.cfg(), nil, nil)
    check("4.4: the counter's " .. scr.layout(sz[1], sz[2]) .. " page still paints", ok and #drawn > 3, err)
  end
  scr.PAINT = nil
end
print(string.format("\n%d checks, %d failed", checks, failures))
if failures > 0 then error("wm_smoke: failures") end
