-- Wingman's settings page (4.6.0, Gihad 2026-12-27: 36 rows became 19): the rows used most
-- first, then two groups that fold open in place. Loaded when settings open (rule 4c) and
-- let go afterwards. The first two rows and Version are wm_config's.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local config, wm, core = M.config, M.wm, M.core
local set = {}

-- A folded group (Ethos's expansion panel); `rows` gets the function that adds a line to it.
-- Where the firmware has none, or refuses it, the group's name is a plain line and its rows
-- follow on the page.
local function group(title, rows)
  local panel
  if form.addExpansionPanel then
    local ok, p = pcall(form.addExpansionPanel, title)
    if ok and p then
      panel = p
      pcall(function() p:open(false) end)
    end
  end
  if not panel then form.addLine(title) end
  local function add(text)
    if panel then
      local ok, ln = pcall(function() return panel:addLine(text) end)
      if ok and ln then return ln end
    end
    return form.addLine((panel and "" or "  ") .. text)
  end
  local ok, err = pcall(rows, add)
  if not ok then config.showError(title .. ": error", err) end
end

local function sourcePicker(ln, slot, get, put)
  return (form.addSensorField or form.addSourceField)(ln, slot, get, put)
end

-- One metric row: the sensor picker and the live value on one line (4.6.0: no On/Off, a row
-- set to none is off, wm.sensorChanged). Each row is built on its own, so a fault in one
-- leaves the others on the page.
local function sensorRow(widget, c, key, add)
  local s = c.sensors[key]
  local ln = add(wm.SENSOR_LABEL[key] or key)
  local slots = nil
  pcall(function() slots = form.getFieldSlots(ln, { 0, 110 }) end)
  local r1, r2 = nil, nil
  if type(slots) == "table" and slots[2] then r1, r2 = slots[1], slots[2] end
  local function src() return s.on and s.src or nil end
  sourcePicker(ln, r1, src, function(val) wm.sensorChanged(key, val) end)
  local text = src() and "" or "Not set"
  if not r2 then
    if not src() then add("    not set") end
    return
  end
  local ok, f = pcall(form.addStaticText, ln, r2, text)
  if ok then widget.liveFields[key] = f return end
  -- the value's slot was refused: the live value goes on a row of its own
  widget.liveFields[key] = form.addStaticText(add("    now"), nil, text)
end

local function sensorRows(widget, c, add)
  for _, key in ipairs(wm.SENSORS) do
    local ok, err = pcall(sensorRow, widget, c, key, add)
    if not ok then                                   -- once: a budget abort would repeat on every row
      config.showError((wm.SENSOR_LABEL[key] or key) .. ": error", err)
      break
    end
  end
  -- the Flight screen shows the fuel beside the timer once both are set
  sourcePicker(add("Fuel sensor"), nil, function() return c.fuel end, function(v) c.fuel = wm.asSrc(v) end)
  local f = form.addNumberField(add("Tank size"), nil, 0, 10000, function() return c.tank or 0 end,
    function(v) c.tank = tonumber(v) or 0 end)
  pcall(function() f:suffix(" ml") end)
end

-- The model's Ethos timers, by their names where Ethos gives them.
local function timerRow(c)
  local choices = { { "Not set", 0 } }
  if model.getTimer then
    for i = 0, 7 do
      local ok, t = pcall(model.getTimer, i)
      if not ok or not t then break end
      -- an empty slot still returns a timer (probe P7): list only timers in use (a name,
      -- a start value or running), and the one already picked
      local okN, n = pcall(function() return t:name() end)
      local okS, st = pcall(function() return t:start() end)
      local okR, run = pcall(function() return t:running() end)
      local named = okN and type(n) == "string" and n ~= ""
      if named or (okS and type(st) == "number" and st > 0) or (okR and run == true) or c.timer == i + 1 then
        choices[#choices + 1] = { named and n or ("Timer " .. (i + 1)), i + 1 }
      end
    end
  end
  form.addChoiceField(form.addLine("Flight screen timer"), nil, choices, function() return c.timer or 0 end,
    function(v) c.timer = tonumber(v) or 0 end)
end

local function alarmRows(c)
  local celsius = wm.tempIsCelsius()
  local f = form.addNumberField(form.addLine("Temperature alarm"), nil, celsius and 60 or 150, celsius and 320 or 600,
    function() return c.tempLimit or wm.tempLimit() end, function(val) c.tempLimit = val end)
  pcall(function() f:suffix(celsius and " °C" or " °F") end)
  f = form.addNumberField(form.addLine("Voltage alarm"), nil, 40, 120, function() return c.voltLimit end,
    function(val) c.voltLimit = val end)
  pcall(function() f:decimals(1) end)
  pcall(function() f:suffix(" V") end)
end

-- Applied when the page closes (config.apply).
local function historyRows(widget, add)
  local v, pend = core.view(), widget.pending
  if not v.ready then
    form.addStaticText(add("Flight log"), nil, "not readable yet (" .. tostring(v.error or "loading") .. ")")
    return
  end
  form.addNumberField(add("Flights before Wingman"), nil, 0, 99999,
    function() return pend.before or v.before end, function(val) pend.before = val end)
  form.addChoiceField(add("Delete all flights"), nil, { { "No", 0 }, { "Delete all " .. v.lifetime .. " flights", 1 } },
    function() return pend.erase and 1 or 0 end, function(val) pend.erase = (val == 1) end)
end

function set.build(widget)
  local c = wm.cfg()
  widget.liveFields = {}
  -- No sensor search here: enumerating every telemetry sensor is the heaviest thing
  -- Wingman does, and Ethos caps a configure callback's instructions (an X20 Pro on
  -- Ethos 26, 2026-12-09, lost every row after the first sensor). Rows still Not set
  -- are filled by the next wakeup; the pickers and live slots follow on their own.
  wm.requestFind()
  form.addSwitchField(form.addLine("Ignition switch"), nil, function() return c.kill end,
    function(val) c.kill = wm.asSrc(val) end)
  local ok, err = pcall(timerRow, c)
  if not ok then config.showError("Flight screen timer: error", err) end
  ok, err = pcall(alarmRows, c)
  if not ok then config.showError("Alarms: error", err) end
  group("Sensors", function(add) sensorRows(widget, c, add) end)
  group("Flight history", function(add) historyRows(widget, add) end)
end

-- Called from wakeup while the form is open: the live value next to each sensor.
function set.refreshLive(widget, now)
  if not widget.liveFields then return end
  if widget.liveAt and now < widget.liveAt then return end
  widget.liveAt = now + 0.5
  local c = wm.cfg()
  for key, field in pairs(widget.liveFields) do
    local s = c.sensors[key]
    local src = s.on and wm.asSrc(s.src)
    local text = "Not set"
    if src then
      local ok, v = pcall(function() return src:stringValue() end)
      text = (ok and v ~= nil) and tostring(v) or "—"
    end
    pcall(function() field:value(text) end)
  end
end

M.wmset = set
end
