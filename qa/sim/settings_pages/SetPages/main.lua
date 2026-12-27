-- Trial only, not Wingman: does a widget's settings page work as a short page with the
-- rest behind "More" (a second page), and do Ethos's own fold-out panels work there?
local page, want, W = "front", nil, nil
local vals = { temp = 375, volt = 72, delay = 180 }
local function line(t) return form.addLine(t) end
local function num(t, k, lo, hi, suf, dec)
  local f = form.addNumberField(line(t), nil, lo, hi, function() return vals[k] end, function(v) vals[k] = v end)
  if dec then f:decimals(dec) end
  f:suffix(suf)
end
local function sw(t, k) form.addSwitchField(line(t), nil, function() return vals[k] end, function(v) vals[k] = v end) end
local function choice(t, k, list)
  form.addChoiceField(line(t), nil, list, function() return vals[k] or 1 end, function(v) vals[k] = v end)
end
local function button(t, label, fn) form.addTextButton(line(t), nil, label, function() fn() return true end) end

local function front()
  sw("Count a flight when", "count")
  num("After it stays on for", "delay", 0, 1000, "s")
  sw("Ignition switch (ends the flight)", "ign")
  choice("Flight screen timer", "timer", { { "Flight", 1 }, { "Timer 2", 2 } })
  num("Temperature alarm", "temp", 150, 600, " °F")
  num("Voltage alarm", "volt", 40, 120, " V", 1)
  button("Everything else", "More", function() want = "more" end)
end
local function more()
  button("More settings", "Back", function() want = "front" end)
  if form.addExpansionPanel then
    for _, g in ipairs({ { "Flight screen", { "Flight screen shows", "Yellow at", "Red at" } },
                         { "Sensors", { "RPM", "Cylinder 1 temp", "Cylinder 2 temp", "Voltage sag" } },
                         { "Plane", { "Engine", "Propeller diameter", "Propeller pitch" } } }) do
      local ok, err = pcall(function()
        local p = form.addExpansionPanel(g[1])
        p:open(false)
        for i, n in ipairs(g[2]) do
          form.addNumberField(p:addLine(n), nil, 0, 100, function() return i end, function() end)
        end
      end)
      print("QA PANEL " .. g[1] .. " " .. tostring(ok) .. " " .. tostring(err))
    end
  else print("QA PANEL not on this firmware") end
end
local function build(p) page = p if p == "more" then more() else front() end end
-- Ethos calls configure again after form.invalidate(): the page asked for is built then.
local asked = nil
local function configure()
  local p = asked or "front"
  asked = nil
  build(p)
  print("QA PAGE " .. p .. " built by configure")
end
local function wakeup()
  if not want then return end
  asked, want = want, nil
  local ok, err = pcall(function() form.invalidate() end)
  print("QA PAGE asked " .. tostring(ok) .. " " .. tostring(err))
end
local function paint()
  local w, h = lcd.getWindowSize()
  lcd.font(FONT_L)
  lcd.drawText(20, h / 2 - 20, "SETTINGS TRIAL")
end
return { init = function()
  system.registerWidget({ key = "setpgs", name = "Settings trial", create = function() return {} end,
    wakeup = wakeup, paint = paint, configure = configure, title = false })
end }
