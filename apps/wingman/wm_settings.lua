-- Wingman's section of the settings page (design part 2, section 13), moved out of the
-- counter's settings module (N3, 4.0): the counter calls it through M.hooks.settings.
-- Loaded on the first settings open (rule 4c).

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local config, wm = M.config, M.wm
local line = config.line
local set = {}

-- One metric row: On/Off, the sensor picker and the live value on one line. Each
-- row is built on its own, so a fault in one leaves the others on the page.
local function sensorRow(widget, c, key)
  local s = c.sensors[key]
  local ln = line(wm.SENSOR_LABEL[key] or key)
  local slots = nil
  pcall(function() slots = form.getFieldSlots(ln, { 70, 0, 110 }) end)
  local r1, r2, r3 = nil, nil, nil
  if type(slots) == "table" and slots[3] then r1, r2, r3 = slots[1], slots[2], slots[3] end
  form.addBooleanField(ln, r1, function() return s.on end, function(val) s.on = val end)
  local picker = form.addSensorField or form.addSourceField
  picker(ln, r2, function() return s.src end, function(val) wm.sensorChanged(key, val) end)
  local text = s.src and "" or "Not set"
  if not r3 then
    if not s.src then line("    not set") end
    return
  end
  local ok, f = pcall(form.addStaticText, ln, r3, text)
  if ok then widget.liveFields[key] = f return end
  -- the third slot was refused: the live value goes on a row of its own
  widget.liveFields[key] = form.addStaticText(line("    now"), nil, text)
end

-- The Wingman section (design part 2, section 13). Off by default: a pilot
-- who touches nothing has Flight Counter exactly as before.
function set.section(widget)
  local c = wm.cfg()
  widget.liveFields = {}
  line("Wingman")
  local ln = line("Wingman assistant")
  form.addBooleanField(ln, nil, function() return c.on end, function(val)
    c.on = val
    -- the rows below exist only while the switch is on: rebuild the page at once, as
    -- ThrowTrainer and Nice Flight do (pilot, 2026-11-23: the rows only appeared after
    -- leaving Settings and coming back)
    pcall(function() form.clear(); config.build(widget) end)
  end)
  if not c.on then
    line("Switch it on for limits, the live screen and change tracking")
    return
  end
  -- No sensor search here: enumerating every telemetry sensor is the heaviest thing
  -- Wingman does, and Ethos caps a configure callback's instructions (an X20 Pro on
  -- Ethos 26, 2026-12-09, lost every row after the first sensor). Rows still Not set
  -- are filled by the next wakeup; the pickers and live slots follow on their own.
  wm.requestFind()
  ln = line("Ignition switch (ends the flight)")
  form.addSwitchField(ln, nil, function() return c.kill end, function(val) c.kill = val end)
  ln = line("Live screen switch")
  form.addSwitchField(ln, nil, function() return c.live end, function(val) c.live = val end)

  local celsius = wm.tempIsCelsius()
  ln = line("Temperature limit")
  local f = form.addNumberField(ln, nil, celsius and 60 or 150, celsius and 320 or 600,
    function() return c.tempLimit or wm.tempLimit() end, function(val) c.tempLimit = val end)
  pcall(function() f:suffix(celsius and " °C" or " °F") end)
  ln = line("Voltage limit")
  f = form.addNumberField(ln, nil, 40, 120, function() return c.voltLimit end, function(val) c.voltLimit = val end)
  pcall(function() f:decimals(1) end)
  pcall(function() f:suffix(" V") end)

  ln = line("Sensors")
  form.addTextButton(ln, nil, "Find sensors", function() wm.requestFind() return true end)

  for _, key in ipairs(wm.SENSORS) do
    local ok, err = pcall(sensorRow, widget, c, key)
    if not ok then                                   -- once: a budget abort would repeat on every row
      config.showError((wm.SENSOR_LABEL[key] or key) .. ": error", err)
      break
    end
  end
  line("Changing a sensor restarts that metric's history")
end

-- Called from wakeup while the form is open: the live value next to each sensor.
function set.refreshLive(widget, now)
  if not widget.liveFields then return end
  if widget.liveAt and now < widget.liveAt then return end
  widget.liveAt = now + 0.5
  local c = wm.cfg()
  for key, field in pairs(widget.liveFields) do
    local src = c.sensors[key].src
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
