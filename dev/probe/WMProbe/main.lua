-- WMProbe: answers the Wingman probe questions on this radio.
-- Writes SCRIPTS:/WMProbe/log.txt and shows the last lines on screen.
-- Put the widget on a FULL PAGE, and enable "WM Probe task" under Model > Lua.
-- Every callback is pcall-wrapped, so a missing API is logged, never fatal.

local VERSION = "2"
local BASES = { "SCRIPTS:/WMProbe/", "/scripts/WMProbe/" }
local SENSOR_NAMES = { "RxBatt", "RSSI", "VFR", "RSSI 2.4G", "RSSI 900M", "VFR 2.4G", "VFR 900M", "Rx VFR",
                       "ENGINE RPM", "RPM", "LEFT TEMP", "RIGHT TEMP", "Temp1", "Temp2", "ADC2" }

local S = {
  base = nil, lines = {}, step = 1, bootDone = false,
  wWake = 0, wPaint = 0, tWake = 0, tickAt = nil, appendAt = nil,
  apN = 0, apSum = 0, apMax = 0,
  track = {}, sticks = {}, stickMove = 0,
  evN = 0, tevN = 0, vis = "?", focus = "?",
  dlgAt = nil, tdlgAt = nil, pageAt = nil, lineTest = false, lineMs = nil,
  sel = 1, names = nil, ignState = nil, liveOk = nil,
}

-- ---------------------------------------------------------------- logging

local function fmt(v)
  if type(v) == "table" then
    local parts = {}
    for k, x in pairs(v) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(x) end
    table.sort(parts)
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return tostring(v)
end

local function writeLine(text)
  local bases = S.base and { S.base } or BASES
  for i = 1, #bases do
    local ok, f = pcall(io.open, bases[i] .. "log.txt", "a")
    if ok and f then
      f:write(text .. "\n")
      f:close()
      S.base = bases[i]
      return true
    end
  end
  return false
end

local function log(text)
  text = string.format("%7.1f ", os.clock()) .. text
  S.lines[#S.lines + 1] = text
  if #S.lines > 9 then table.remove(S.lines, 1) end
  writeLine(text)
end

local function try(label, fn)
  local ok, a, b = pcall(fn)
  log(label .. " ok=" .. tostring(ok) .. " -> " .. fmt(a) .. (b ~= nil and (" | " .. fmt(b)) or ""))
  return ok, a
end

local function keysOf(t, onlyType)
  local names = {}
  if type(t) ~= "table" then return "not a table: " .. type(t) end
  for k, v in pairs(t) do
    if type(k) == "string" and (not onlyType or type(v) == onlyType) then names[#names + 1] = k end
  end
  table.sort(names)
  return table.concat(names, " ")
end

local function globalsWith(prefix, withValues)
  local out = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and k:sub(1, #prefix) == prefix then
      out[#out + 1] = withValues and (k .. "=" .. tostring(v)) or k
    end
  end
  table.sort(out)
  return table.concat(out, " ")
end

-- reverse map for readable event logs
local function buildNames()
  local m = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and type(v) == "number"
        and (k:sub(1, 4) == "EVT_" or k:sub(1, 4) == "KEY_" or k:sub(1, 6) == "TOUCH_") then
      m[k:sub(1, 4) == "EVT_" and ("c" .. v) or ("v" .. v)] = k
    end
  end
  S.names = m
end

-- ---------------------------------------------------------------- sensors

local function describe(src)
  local parts = {}
  local function add(label, method)
    local f = src[method]
    if f then
      local ok, v = pcall(f, src)
      parts[#parts + 1] = label .. "=" .. (ok and tostring(v) or "err")
    else
      parts[#parts + 1] = label .. "=n/a"
    end
  end
  add("name", "name"); add("str", "stringValue"); add("val", "value"); add("unit", "unit")
  add("dec", "decimals"); add("age", "age"); add("appId", "appId"); add("state", "state")
  return table.concat(parts, " ")
end

local function trackSource(src)
  if not src or #S.track >= 14 then return end
  local ok, name = pcall(src.name, src)
  name = ok and tostring(name) or "?"
  for i = 1, #S.track do if S.track[i].name == name then return end end
  S.track[#S.track + 1] = { name = name, src = src, last = nil, changes = 0, maxAge = 0 }
end

local function listSensors()
  local n = 0
  if system.getSources and CATEGORY_TELEMETRY_SENSOR then
    local ok, list = pcall(system.getSources, CATEGORY_TELEMETRY_SENSOR)
    if ok and type(list) == "table" then
      for _, src in ipairs(list) do
        n = n + 1
        if n <= 40 then log("sensor " .. describe(src)) end
        trackSource(src)
      end
      log("sensors listed by getSources: " .. n)
      return
    end
    log("getSources failed: " .. tostring(list))
  else
    log("system.getSources not available; trying names")
  end
  for i = 1, #SENSOR_NAMES do
    local ok, src = pcall(system.getSource, SENSOR_NAMES[i])
    if ok and src then
      n = n + 1
      log("sensor " .. describe(src))
      trackSource(src)
    end
  end
  log("sensors found by name: " .. n .. " of " .. #SENSOR_NAMES)
end

local function listAnalogs()
  if not CATEGORY_ANALOG then log("CATEGORY_ANALOG missing") return end
  S.sticks = {}
  local out = {}
  for m = 0, 11 do
    local ok, src = pcall(system.getSource, { category = CATEGORY_ANALOG, member = m })
    if ok and src then
      local okn, name = pcall(src.name, src)
      local okv, val = pcall(src.value, src)
      out[#out + 1] = m .. ":" .. (okn and tostring(name) or "?") .. "=" .. (okv and tostring(val) or "?")
      if m <= 3 then S.sticks[#S.sticks + 1] = { src = src, last = nil } end
    end
  end
  log("analogs " .. table.concat(out, " "))
end

-- ---------------------------------------------------------------- boot dump (one step per wakeup)

local function tailOfTrace()
  local f = io.open(S.base .. "trace.csv", "r")
  if not f then return "no previous trace.csv" end
  local last, total = "", 0
  while true do
    local chunk = f:read(1024)
    if not chunk then break end
    total = total + #chunk
    last = (last .. chunk):sub(-120)
  end
  f:close()
  local tail = last:match("([^\n]*)\n?$") or ""
  return "previous trace.csv bytes=" .. total .. " last line='" .. tail .. "'"
end

local STEPS = {
  function()
    writeLine("")
    log("==== WMProbe v" .. VERSION .. " boot " .. os.date("%Y-%m-%d %H:%M:%S") .. " base=" .. tostring(S.base))
    try("getVersion", function() return system.getVersion() end)
    try("getMemoryUsage", function() return system.getMemoryUsage() end)
    try("model", function() return model.name(), model.path() end)
  end,
  function() log("system: " .. keysOf(system)) end,
  function() log("form: " .. keysOf(form)) end,
  function() log("model: " .. keysOf(model)) end,
  function() log("lcd: " .. keysOf(lcd, "function")) end,
  function() log("EVT: " .. globalsWith("EVT_", true)) end,
  function() log("KEY: " .. globalsWith("KEY_", true)) end,
  function() log("TOUCH: " .. globalsWith("TOUCH_", true)) end,
  function() log("CATEGORY: " .. globalsWith("CATEGORY_", false)) end,
  function()
    log("units: VOLT=" .. tostring(UNIT_VOLT) .. " FAHRENHEIT=" .. tostring(UNIT_FAHRENHEIT)
      .. " CELSIUS=" .. tostring(UNIT_CELSIUS) .. " RPM=" .. tostring(UNIT_RPM)
      .. " TELEMETRY_ACTIVE=" .. tostring(TELEMETRY_ACTIVE) .. " TEXT_LEFT=" .. tostring(TEXT_LEFT))
  end,
  function()
    -- clock resolution: smallest step os.clock() shows, and os.time for comparison
    local c0, minStep, distinct, prev = os.clock(), nil, 0, nil
    for _ = 1, 300 do
      local c = os.clock()
      if c ~= prev then
        distinct = distinct + 1
        if prev and (not minStep or c - prev < minStep) then minStep = c - prev end
        prev = c
      end
    end
    log("clock os.clock=" .. tostring(c0) .. " os.time=" .. tostring(os.time())
      .. " distinct=" .. distinct .. " minStep=" .. tostring(minStep))
  end,
  function() listAnalogs() end,
  function() listSensors() end,
  function() try("trace check", tailOfTrace) end,
  function()
    buildNames()
    log("task registered=" .. tostring(S.taskRegistered) .. " (enable it under Model > Lua)")
    log("boot dump done")
  end,
}

local function bootStep()
  if S.bootDone then return end
  if not S.base then writeLine("") end
  local fn = STEPS[S.step]
  if not fn then S.bootDone = true return end
  S.step = S.step + 1
  pcall(fn)
end

-- ---------------------------------------------------------------- tests

local function speak()
  try("playNumber 7.2 V", function() return system.playNumber(7.2, UNIT_VOLT, 1) end)
  try("playNumber 385 F", function() return system.playNumber(385, UNIT_FAHRENHEIT, 0) end)
  try("playNumber 7.1 V (queue test)", function() return system.playNumber(7.1, UNIT_VOLT, 1) end)
end

local function buzz()
  try("playTone", function() return system.playTone(1200, 200, 50) end)
  try("playHaptic pattern", function() return system.playHaptic("- . -") end)
end

local function openDlg(tag)
  local function btn(label)
    return { label = label, action = function() log("dialog[" .. tag .. "] pressed: " .. label) return true end }
  end
  local buttons = { btn("Dismiss"), btn("Dismiss permanently"), btn("Details") }
  local msg = "Cylinder 2 max temp 318, usual 285, up 33\nVoltage sag 0.5 V, usual 0.3 V"
  local ok, err = pcall(form.openDialog, {
    title = "Flight 47: 2 changes (" .. tag .. ")", message = msg, buttons = buttons, width = nil,
    options = TEXT_LEFT, wakeup = function() end, paint = function() end, closeWhenClickOutside = false,
  })
  log("openDialog[" .. tag .. "] table form ok=" .. tostring(ok) .. " " .. tostring(err))
  if not ok then
    local ok2, err2 = pcall(form.openDialog, "Flight 47 (" .. tag .. ")", msg, buttons)
    log("openDialog[" .. tag .. "] positional ok=" .. tostring(ok2) .. " " .. tostring(err2))
  end
  if system.toast then
    try("toast[" .. tag .. "]", function() return system.toast("WMProbe toast " .. tag) end)
  else
    log("system.toast not available")
  end
end

local function openHome()
  if not system.openPage then log("system.openPage not available") return end
  try("openPage home=0", function() return system.openPage({ home = 0 }) end)
end

local BUTTONS = {
  { "Speak", speak },
  { "Tone + buzz", buzz },
  { "Dialog now", function() openDlg("event") end },
  { "Dialog 15 s", function() S.dlgAt = os.clock() + 15 log("widget dialog armed: go to another screen") end },
  { "Task dlg 15 s", function() S.tdlgAt = os.clock() + 15 log("task dialog armed: go to another screen") end },
  { "Page 15 s", function() S.pageAt = os.clock() + 15 log("openPage armed: go to another screen") end },
  { "Line test", function() S.lineTest = true S.lineMs = nil end },
  { "Sensors", function() S.track = {} listAnalogs() listSensors() end },
}

local function runButton(i, how)
  local b = BUTTONS[i]
  if not b then return end
  log("button '" .. b[1] .. "' via " .. how)
  pcall(b[2])
end

-- ---------------------------------------------------------------- shared service (task or widget)

local function sample()
  for i = 1, #S.track do
    local t = S.track[i]
    local ok, v = pcall(t.src.value, t.src)
    if ok and v ~= t.last then
      if t.last ~= nil then t.changes = t.changes + 1 end
      t.last = v
    end
    if t.src.age then
      local oka, a = pcall(t.src.age, t.src)
      if oka and type(a) == "number" and a > t.maxAge then t.maxAge = a end
    end
  end
  for i = 1, #S.sticks do
    local st = S.sticks[i]
    local ok, v = pcall(st.src.value, st.src)
    if ok and type(v) == "number" then
      if st.last then S.stickMove = S.stickMove + math.abs(v - st.last) end
      st.last = v
    end
  end
end

local function appendTrace(now)
  if not S.base then return end
  local c0 = os.clock()
  local ok, f = pcall(io.open, S.base .. "trace.csv", "a")
  if ok and f then
    f:write(string.format("%.2f,%d,%d,%d\n", now, S.wWake, S.tWake, S.wPaint))
    f:close()
    local ms = (os.clock() - c0) * 1000
    S.apN = S.apN + 1
    S.apSum = S.apSum + ms
    if ms > S.apMax then S.apMax = ms end
  else
    S.apFail = (S.apFail or 0) + 1
  end
end

local function tick(now)
  local mem = "?"
  if system.getMemoryUsage then
    local ok, m = pcall(system.getMemoryUsage)
    if ok and type(m) == "table" and m.luaRamAvailable then mem = math.floor(m.luaRamAvailable / 1024) .. "k" end
  end
  local tel = "?"
  if CATEGORY_SYSTEM_EVENT and TELEMETRY_ACTIVE then
    local ok, src = pcall(system.getSource, { category = CATEGORY_SYSTEM_EVENT, member = TELEMETRY_ACTIVE })
    if ok and src then
      local oks, st = pcall(src.state, src)
      tel = oks and tostring(st) or "err"
    end
  end
  log(string.format("tick wWake=%d wPaint=%d tWake=%d vis=%s focus=%s luaFree=%s tel=%s stick=%d append n=%d avg=%.1fms max=%.1fms fail=%d",
    S.wWake, S.wPaint, S.tWake, tostring(S.vis), tostring(S.focus), mem, tel, math.floor(S.stickMove),
    S.apN, S.apN > 0 and S.apSum / S.apN or 0, S.apMax, S.apFail or 0))
  if #S.track > 0 then
    local parts = {}
    for i = 1, #S.track do
      local t = S.track[i]
      parts[#parts + 1] = t.name .. ":" .. t.changes .. (t.maxAge > 0 and ("/" .. math.floor(t.maxAge) .. "ms") or "")
      t.changes, t.maxAge = 0, 0
    end
    log("rate per 10s (changes/maxAge) " .. table.concat(parts, " "))
  end
  S.wWake, S.wPaint, S.tWake, S.stickMove = 0, 0, 0, 0
  S.apN, S.apSum, S.apMax = 0, 0, 0
end

local function service(who)
  bootStep()
  local now = os.clock()
  sample()
  if not S.appendAt or now >= S.appendAt then
    S.appendAt = now + 2
    appendTrace(now)
  end
  if not S.tickAt then S.tickAt = now + 10 end
  if S.bootDone and now >= S.tickAt then
    S.tickAt = now + 10
    tick(now)
  end
  if who == "task" then
    if S.tdlgAt and now >= S.tdlgAt then S.tdlgAt = nil openDlg("task") end
    if S.pageAt and now >= S.pageAt then S.pageAt = nil openHome() end
  end
end

-- ---------------------------------------------------------------- widget

local function create()
  return { ign = nil, src = nil, sensor = nil, flag = false, num = 375, choice = 1 }
end

local function wakeup(widget)
  S.wWake = S.wWake + 1
  pcall(function()
    if lcd.isVisible then S.vis = lcd.isVisible() end
    if lcd.hasFocus then S.focus = lcd.hasFocus() end
  end)
  pcall(service, "widget")
  local now = os.clock()
  if S.dlgAt and now >= S.dlgAt then S.dlgAt = nil pcall(openDlg, "widget wakeup") end
  -- fall back to the widget for the task-only tests when the task is not running
  if S.tdlgAt and now >= S.tdlgAt + 3 then S.tdlgAt = nil log("task did not run the dialog (task not enabled?)") end
  if S.pageAt and now >= S.pageAt + 3 then S.pageAt = nil log("task did not run openPage; trying from widget") pcall(openHome) end
  pcall(function()
    if widget.ign then
      local st = widget.ign:state()
      if st ~= S.ignState then
        S.ignState = st
        log("ignition switch '" .. tostring(widget.ign:name()) .. "' state=" .. tostring(st))
      end
    end
    if widget.liveField and widget.src and (not widget.liveAt or now >= widget.liveAt) then
      widget.liveAt = now + 0.5
      local shown = tostring(widget.src:stringValue())
      local ok, err = pcall(widget.liveField.value, widget.liveField, shown)
      if S.liveOk ~= ok then
        S.liveOk = ok
        log("live value in settings form ok=" .. tostring(ok) .. " shown='" .. shown .. "' " .. tostring(err))
      end
    end
  end)
  if not widget.paintAt or now >= widget.paintAt then
    widget.paintAt = now + 0.5
    lcd.invalidate()
  end
end

local function layout(w)
  local bw, bh, gap = math.floor((w - 5 * 6) / 4), 34, 6
  local rects = {}
  for i = 1, #BUTTONS do
    local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
    rects[i] = { x = gap + col * (bw + gap), y = 22 + row * (bh + gap), w = bw, h = bh }
  end
  return rects
end

local function paint(widget)
  S.wPaint = S.wPaint + 1
  pcall(function()
    local w, h = lcd.getWindowSize()
    local dark = lcd.darkMode and lcd.darkMode()
    local ink = dark and lcd.RGB(242, 244, 248) or lcd.RGB(20, 24, 32)
    local sub = dark and lcd.RGB(143, 152, 168) or lcd.RGB(107, 115, 131)
    local tile = dark and lcd.RGB(43, 50, 62) or lcd.RGB(236, 239, 244)
    local acc = lcd.RGB(31, 157, 79)
    lcd.font(FONT_XS)
    lcd.color(sub)
    lcd.drawText(6, 2, "WMProbe v" .. VERSION .. "  " .. w .. "x" .. h .. "  log: " .. tostring(S.base) .. "log.txt")
    local rects = layout(w)
    for i = 1, #rects do
      local r = rects[i]
      lcd.color(i == S.sel and acc or tile)
      lcd.drawFilledRectangle(r.x, r.y, r.w, r.h)
      lcd.color(i == S.sel and lcd.RGB(255, 255, 255) or ink)
      lcd.font(FONT_S)
      lcd.drawText(r.x + 8, r.y + 8, BUTTONS[i][1])
    end
    local y = 22 + 2 * 40 + 4
    if S.lineTest then
      local c0 = os.clock()
      lcd.color(acc)
      local px, py = 6, y + 20
      for i = 1, 360 do
        local nx = 6 + (w - 12) * i / 360
        local ny = y + 20 + 14 * math.sin(i / 12)
        lcd.drawLine(px, py, nx, ny)
        px, py = nx, ny
      end
      local ms = (os.clock() - c0) * 1000
      if not S.lineMs then
        S.lineMs = ms
        log(string.format("line test: 360 segments in %.2f ms", ms))
      end
      y = y + 40
    end
    lcd.font(FONT_XS)
    lcd.color(ink)
    for i = 1, #S.lines do
      if y + 15 > h then break end
      lcd.drawText(6, y, string.sub(S.lines[i], 1, 110))
      y = y + 16
    end
  end)
end

local function event(widget, category, value, x, y)
  local handled = false
  pcall(function()
    S.evN = S.evN + 1
    if S.evN <= 120 then
      local n = S.names or {}
      log("wevt cat=" .. tostring(category) .. "(" .. tostring(n["c" .. tostring(category)]) .. ") val="
        .. tostring(value) .. "(" .. tostring(n["v" .. tostring(value)]) .. ") x=" .. tostring(x) .. " y=" .. tostring(y))
    end
    if category == EVT_TOUCH and value == TOUCH_END and x and y then
      local w = lcd.getWindowSize()
      local rects = layout(w)
      for i = 1, #rects do
        local r = rects[i]
        if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
          S.sel = i
          runButton(i, "touch")
          handled = true
        end
      end
    elseif category == EVT_KEY then
      if value == KEY_ROTARY_RIGHT then
        S.sel = S.sel % #BUTTONS + 1
        handled = true
      elseif value == KEY_ROTARY_LEFT then
        S.sel = (S.sel - 2) % #BUTTONS + 1
        handled = true
      elseif value == KEY_ENTER_BREAK then
        runButton(S.sel, "enter key")
        handled = true
      end
    end
    if handled then lcd.invalidate() end
  end)
  return handled
end

local function configure(widget)
  pcall(function()
    local line = form.addLine("Ignition switch")
    form.addSwitchField(line, nil, function() return widget.ign end, function(v) widget.ign = v end)
    line = form.addLine("Any source (pick a sensor)")
    form.addSourceField(line, nil, function() return widget.src end, function(v) widget.src = v end)
    line = form.addLine("Live value of that source")
    widget.liveField = form.addStaticText(line, nil, "---")
    if form.addSensorField then
      line = form.addLine("Sensor field")
      form.addSensorField(line, nil, function() return widget.sensor end, function(v) widget.sensor = v end)
    else
      form.addLine("addSensorField not available")
    end
    line = form.addLine("On / off")
    form.addBooleanField(line, nil, function() return widget.flag end, function(v) widget.flag = v end)
    line = form.addLine("Number")
    form.addNumberField(line, nil, 0, 1000, function() return widget.num end, function(v) widget.num = v end)
    line = form.addLine("Choice")
    form.addChoiceField(line, nil, { { "Low", 1 }, { "Normal", 2 }, { "High", 3 } },
      function() return widget.choice end, function(v) widget.choice = v end)
    line = form.addLine("Find sensors")
    form.addTextButton(line, nil, "Find sensors", function() log("settings button pressed") listSensors() end)
    log("configure form built")
  end)
end

local function read(widget)
  pcall(function()
    widget.ign = storage.read("ign")
    widget.src = storage.read("src")
    widget.sensor = storage.read("sensor")
    log("read: ign=" .. tostring(widget.ign and widget.ign:name()) .. " src=" .. tostring(widget.src and widget.src:name())
      .. " sensor=" .. tostring(widget.sensor and widget.sensor:name()))
    if widget.src then trackSource(widget.src) end
    if widget.sensor then trackSource(widget.sensor) end
  end)
end

local function write(widget)
  pcall(function()
    storage.write("ign", widget.ign)
    storage.write("src", widget.src)
    storage.write("sensor", widget.sensor)
    -- keep liveField: Ethos calls write() on every field change, not only when the form closes.
    -- Updating a field after the form has closed is itself a probe question (watch for ok=false).
    log("write: ign=" .. tostring(widget.ign and widget.ign:name()) .. " src=" .. tostring(widget.src and widget.src:name())
      .. " sensor=" .. tostring(widget.sensor and widget.sensor:name()))
    if widget.src then trackSource(widget.src) end
    if widget.sensor then trackSource(widget.sensor) end
  end)
end

-- ---------------------------------------------------------------- task

local function taskWakeup()
  S.tWake = S.tWake + 1
  pcall(service, "task")
end

local function taskEvent(...)
  local args = { ... }
  pcall(function()
    S.tevN = S.tevN + 1
    if S.tevN <= 40 then
      local parts = {}
      for i = 1, #args do parts[#parts + 1] = tostring(args[i]) end
      log("tevt " .. table.concat(parts, " "))
    end
  end)
  return false
end

local function init()
  system.registerWidget({ key = "wmprobe", name = "WM Probe", create = create, wakeup = wakeup, paint = paint,
                          event = event, configure = configure, read = read, write = write, title = false })
  if system.registerTask then
    local ok = pcall(system.registerTask, { key = "wmprobt", name = "WM Probe task", wakeup = taskWakeup, event = taskEvent })
    S.taskRegistered = ok
  else
    S.taskRegistered = false
  end
end

return { init = init }
