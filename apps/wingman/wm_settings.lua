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

-- The Wingman section (design part 2, section 13).
function set.section(widget)
  local c = wm.cfg()
  widget.liveFields = {}
  line("Wingman")
  -- 4.0 (W-01): no "Wingman assistant" switch; plane health is always on
  -- No sensor search here: enumerating every telemetry sensor is the heaviest thing
  -- Wingman does, and Ethos caps a configure callback's instructions (an X20 Pro on
  -- Ethos 26, 2026-12-09, lost every row after the first sensor). Rows still Not set
  -- are filled by the next wakeup; the pickers and live slots follow on their own.
  wm.requestFind()
  -- 4.1 (W-26): the plane's power switch, shown on Start; the live screen switch is gone
  -- (W-23: the phases move on by themselves)
  local ln = line("Plane power switch")
  form.addSwitchField(ln, nil, function() return c.power end, function(val) c.power = wm.asSrc(val) end)
  ln = line("Ignition switch (ends the flight)")
  form.addSwitchField(ln, nil, function() return c.kill end, function(val) c.kill = wm.asSrc(val) end)
  -- 4.2.0 (Gihad 2026-12-24): no "Low idle switch" row; with no Warm-up it did nothing
  local okF, errF = pcall(set.flightRows, widget, c)
  if not okF then config.showError("Flight screen: error", errF) end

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
  -- a fault in the Plane rows is shown on the page and written to diag.csv (cfgerr),
  -- never swallowed: the sensor rows above stay usable
  local ok, err = pcall(set.plane, widget)
  if not ok then config.showError("Plane: error", err) end
end

-- The Flight phase's big block and the tuning modes (W-28, W-29; copy-signed labels).
-- Rows that don't apply to the choice are greyed, not removed, so the page never rebuilds.
function set.flightRows(widget, c)
  local timerF, fuelF, tankF, yF, rF
  local function fuel() return c.show == 2 end
  local function apply()
    -- the Timer row stays open with Fuel shown: its start moves Start to Flight (W-25)
    pcall(function() fuelF:enable(fuel()) end)
    pcall(function() tankF:enable(fuel()) end)
    pcall(function() yF:suffix(fuel() and " ml left" or " min left") end)
    pcall(function() rF:suffix(fuel() and " ml left" or " min left") end)
  end
  form.addChoiceField(line("Flight screen shows"), nil, { { "Timer", 1 }, { "Fuel", 2 } },
    function() return c.show == 2 and 2 or 1 end, function(v) c.show = (v == 2) and 2 or 1 apply() end)
  -- 4.4.0 (Gihad 2026-12-27): the big timer, or split with the readings large under it
  form.addChoiceField(line("Flight screen layout"), nil, { { "Big timer", 1 }, { "Split screen", 2 } },
    function() return c.layout == 2 and 2 or 1 end, function(v) c.layout = (v == 2) and 2 or 1 end)
  -- the model's Ethos timers, by their names where Ethos gives them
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
  timerF = form.addChoiceField(line("Timer"), nil, choices, function() return c.timer or 0 end,
    function(v) c.timer = tonumber(v) or 0 end)
  local picker = form.addSensorField or form.addSourceField
  fuelF = picker(line("Fuel sensor"), nil, function() return c.fuel end, function(v) c.fuel = wm.asSrc(v) end)
  tankF = form.addNumberField(line("Tank size"), nil, 0, 10000, function() return c.tank or 0 end,
    function(v) c.tank = tonumber(v) or 0 end)
  pcall(function() tankF:suffix(" ml") end)
  -- Yellow and Red: minutes left with a timer, millilitres left with fuel (the fuel
  -- points default to 30% and 15% of the tank until set; W-28, Gihad 2026-12-23)
  local function tank() return tonumber(c.tank) or 0 end
  yF = form.addNumberField(line("Yellow at"), nil, 0, 10000, function()
      if fuel() then return (c.fuelY or 0) > 0 and c.fuelY or math.floor(tank() * 0.30 + 0.5) end
      return c.timY or 1
    end, function(v)
      if fuel() then c.fuelY = tonumber(v) or 0 else c.timY = tonumber(v) or 0 end
    end)
  rF = form.addNumberField(line("Red at"), nil, 0, 10000, function()
      if fuel() then return (c.fuelR or 0) > 0 and c.fuelR or math.floor(tank() * 0.15 + 0.5) end
      return c.timR or 0
    end, function(v)
      if fuel() then c.fuelR = tonumber(v) or 0 else c.timR = tonumber(v) or 0 end
    end)
  apply()
  -- tuning modes: a switch (a logical switch) and its text, up to 12 characters (copy)
  local maxLen = (M.wmph and M.wmph.MODE_MAX) or 12
  for i = 1, 3 do
    local m = c.modes[i]
    local ln = line("Tuning mode " .. i)
    local slots = nil
    pcall(function() slots = form.getFieldSlots(ln, { 0, 0 }) end)
    local r1, r2 = nil, nil
    if type(slots) == "table" and slots[2] then r1, r2 = slots[1], slots[2] end
    form.addSwitchField(ln, r1, function() return m.sw end, function(val) m.sw = wm.asSrc(val) end)
    local tl = r2 and ln or line("    Text")
    local tf = form.addTextField(tl, r2, function() return m.text or "" end,
      function(v) m.text = string.sub(tostring(v or ""), 1, maxLen) end)
    pcall(function() tf:maxLength(maxLen) end)
  end
end

-- Plane setup (W-20, spec 1.1) and the Compare button (W-24). The rows edit a copy;
-- leaving settings records a new setup when anything changed (wm.setupCommit).
local OTHER = #wm.ENGINES + 1
function set.plane(widget)
  local e = wm.setupEdit()
  line("Plane")                                             -- copy E10
  local choices = { { "Not set", 0 } }
  for i, n in ipairs(wm.ENGINES) do choices[#choices + 1] = { n, i } end
  choices[#choices + 1] = { "Other", OTHER }
  local nameField = nil
  local function engIndex()
    if e.engine == "Other" then return OTHER end
    for i, n in ipairs(wm.ENGINES) do if n == e.engine then return i end end
    return 0
  end
  form.addChoiceField(line("Engine"), nil, choices, engIndex, function(v)   -- copy E11
    if v == OTHER then e.engine = "Other" elseif v == 0 then e.engine = "" else e.engine = wm.ENGINES[v] end
    if nameField then pcall(function() nameField:enable(e.engine == "Other") end) end
  end)
  nameField = form.addTextField(line("Engine name"), nil, function() return e.other end,
    function(v) e.other = v end)
  pcall(function() nameField:enable(e.engine == "Other") end)
  -- props are sold in half inches (Gihad, 2026-12-22): the wheel steps 0.5 in (values are
  -- tenths). A size saved in tenths shows as saved and stays until it is edited; the first
  -- edit lands on the nearest half inch.
  local function half(v) return math.floor((tonumber(v) or 0) / 5 + 0.5) * 5 end
  local f = form.addNumberField(line("Propeller diameter"), nil, 0, 500, function() return e.dia end,
    function(v) e.dia = half(v) end)
  pcall(function() f:decimals(1) end)
  pcall(function() f:step(5) end)
  pcall(function() f:suffix(" in") end)
  f = form.addNumberField(line("Propeller pitch"), nil, 0, 400, function() return e.pitch end,
    function(v) e.pitch = half(v) end)
  pcall(function() f:decimals(1) end)
  pcall(function() f:step(5) end)
  pcall(function() f:suffix(" in") end)
  form.addTextField(line("Setup note (optional)"), nil, function() return e.note end, function(v) e.note = v end)
  line("Compare")                                           -- copy E10
  -- the button only marks the screen: it opens as a full widget screen when settings
  -- close (probe P5a, X20RS 1.6.6); system.exit does not close settings (P5c)
  form.addTextButton(line("Compare this plane with another"), nil, "Compare planes", function()   -- copy E12
    widget.view = "compare"
    widget.cmp = nil
    return true
  end)
  line("Tap, then go back to see Compare.")                 -- Gihad 2026-12-22: Compare shows when settings close
end

-- Called from wakeup while the form is open: the live value next to each sensor.
function set.refreshLive(widget, now)
  if not widget.liveFields then return end
  if widget.liveAt and now < widget.liveAt then return end
  widget.liveAt = now + 0.5
  local c = wm.cfg()
  for key, field in pairs(widget.liveFields) do
    local src = wm.asSrc(c.sensors[key].src)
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
