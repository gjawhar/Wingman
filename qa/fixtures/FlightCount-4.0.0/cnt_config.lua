-- Flight Counter 2 settings (screen setup > tap the widget > its settings).
-- Counting settings belong to this widget and are saved by Ethos through
-- read()/write(). The model's own data (flights before, undo, erase) is
-- chosen here but applied only when the page closes (main.lua write()), so
-- scrolling a number never writes a line per step and Undo/Erase take two
-- deliberate actions: pick the option, then leave Settings.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Flight Count 4.0.0.
return function(M)

local core, screen = M.core, M.screen
local config = {}

local function line(text) return form.addLine(text) end

local function choice(ln, options, get, set)
  return form.addChoiceField(ln, nil, options, get, set)
end

function config.build(widget)
  local cfg, pend = core.cfg(), widget.pending
  local v = core.view()

  line("Same on every widget of this model")
  line("Counting")
  local ln = line("Trigger switch")
  form.addSwitchField(ln, nil, function() return cfg.switch end, function(val) cfg.switch = val end)

  ln = line("Trigger delay")
  local f = form.addNumberField(ln, nil, 0, 1000, function() return cfg.delay end, function(val) cfg.delay = val end)
  pcall(function() f:suffix("s") end)

  ln = line("One count per power cycle")
  form.addBooleanField(ln, nil, function() return cfg.onePerCycle end, function(val) cfg.onePerCycle = val end)

  if v.ready then
    ln = line("Flights before Flight Counter")
    form.addNumberField(ln, nil, 0, 99999,
      function() return pend.before or v.before end,
      function(val) pend.before = val end)
  end

  line("Display")
  ln = line("Border")
  form.addBooleanField(ln, nil, function() return cfg.border end, function(val) cfg.border = val end)

  ln = line(v.name or "This model")
  form.addStaticText(ln, nil, v.ready and (v.lifetime .. " flights") or "")
  if not v.ready then
    ln = line("Flight log")
    form.addStaticText(ln, nil, "not readable yet (" .. tostring(v.error or "loading") .. ")")
  else
    local last = core.lastFlight()
    ln = line("Undo last flight")
    if last then
      local label = "Undo flight " .. v.lifetime .. " (" .. screen.shortDate(last.date) .. " "
        .. screen.clockText(last.ts) .. ")"
      choice(ln, { { "No", 0 }, { label, 1 } },
        function() return pend.undo and 1 or 0 end,
        function(val) pend.undo = (val == 1) end)
    else
      form.addStaticText(ln, nil, "no logged flights")
    end
    ln = line("Erase this model's flights")
    choice(ln, { { "No", 0 }, { "Erase all " .. v.lifetime .. " flights", 1 } },
      function() return pend.erase and 1 or 0 end,
      function(val) pend.erase = (val == 1) end)
    ln = line("Undo and Erase happen when you leave Settings")
  end

  if config.wm then
    local okw, ew = pcall(config.wingman, widget)       -- the counter's rows and Version must survive a fault here
    if not okw then config.showError("Wingman settings error", ew) end
  end

  -- A text button, not static text: static text cannot take focus and an
  -- Ethos form only scrolls to follow focus, so on a short screen (Twin X
  -- Lite) this last row could not be reached (pilot, 2026-11-11).
  ln = line("Version")
  form.addTextButton(ln, nil, ((M.app and M.app.name) or "Flight Count") .. " " .. core.VERSION, function() return true end)
end

-- A fault while building the page: the whole message on rows of its own (a value
-- slot cut it to "RADIO:/scripts/Wingman/config.lua:1" on an X20 Pro, 2026-12-09,
-- which hid the line number and the reason) and a row in diag.csv.
function config.showError(title, err)
  local msg = tostring(err)
  pcall(core.diag, "cfgerr", (string.gsub(msg, "[,\r\n]", " ")))
  msg = string.gsub(msg, "^.-/scripts/", "")            -- the folder is always the same
  line(title)
  for i = 1, math.min(#msg, 4 * 28), 28 do line("  " .. string.sub(msg, i, i + 27)) end
end

-- One metric row: On/Off, the sensor picker and the live value on one line. Each
-- row is built on its own, so a fault in one leaves the others on the page.
local function sensorRow(widget, wm, c, key)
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
function config.wingman(widget)
  local wm = config.wm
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
    local ok, err = pcall(sensorRow, widget, wm, c, key)
    if not ok then                                   -- once: a budget abort would repeat on every row
      config.showError((wm.SENSOR_LABEL[key] or key) .. ": error", err)
      break
    end
  end
  line("Changing a sensor restarts that metric's history")
end

-- Called from wakeup while the form is open: the live value next to each sensor.
function config.refreshLive(widget, now)
  if not widget.liveFields or not config.wm then return end
  if widget.liveAt and now < widget.liveAt then return end
  widget.liveAt = now + 0.5
  local c = config.wm.cfg()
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

-- Called from write(): applies what was picked on the page, then clears it.
function config.apply(widget)
  local pend = widget.pending
  if pend.erase then
    core.erase()
    if config.onErase then pcall(config.onErase) end
  else
    if pend.undo then core.undo() end
    if pend.before ~= nil then core.setBefore(pend.before) end
  end
  widget.pending = {}
end

M.config = config
end
