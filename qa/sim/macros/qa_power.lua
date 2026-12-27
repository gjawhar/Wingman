-- Telemetry on, short drops, telemetry gone (power_check.sh, 4.5.0): feeds sensor frames by
-- hand and saves a picture of the Start page at each step. What Ethos itself says about the
-- link is printed beside each one.
local src = system.getSource({ category = CATEGORY_SYSTEM_EVENT, member = TELEMETRY_ACTIVE })
local out = { "QA POWER source=" .. tostring(src ~= nil) }
local function tel() local ok, s = pcall(function() return src:state() end) return ok and tostring(s) or "err" end
local function frame(id, v)
  for band = 0, 1 do
    simulator.injectSPortFrame({ module = 0, band = band, rx = 0, physId = 0x18, primId = 0x10, appId = id, value = v })
  end
end
local function feed(sec)
  for _ = 1, math.floor(sec / 0.1) do
    frame(0xF101, 80) frame(0xF010, 100) frame(0xF104, 810)
    simulator.sleep(0.1)
  end
end
local function shot(name)
  simulator.screenshot("/documents/power-" .. name .. ".png")
  out[#out + 1] = name .. "=" .. tel()
end
simulator.resetBacklightTimer()
shot("0-none")
feed(4) shot("1-on")
-- how long Ethos itself waits before it calls the telemetry lost
local function untilLost(most)
  local t = 0
  while tel() == "true" and t < most do simulator.sleep(0.1) t = t + 0.1 end
  return t
end
out[#out + 1] = string.format("ethos-waits=%.1f", untilLost(20))
feed(2)
local low = 0
for i = 1, 4 do                    -- four drops that Ethos sees for about 1.2 s
  untilLost(20)
  for _ = 1, 6 do simulator.sleep(0.2) if tel() == "false" then low = low + 1 end end
  shot("2-drop" .. i)
  feed(1)
end
out[#out + 1] = "reads-without-link=" .. low
shot("3-back")
untilLost(20)
simulator.sleep(5)
simulator.resetBacklightTimer()
shot("4-gone")
feed(2) shot("5-again")
print(table.concat(out, " "))
