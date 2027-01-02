-- Feeds receiver sensor frames so the model discovers its sensors (sensor_none_check.sh, 4.6.0).
local function frame(id, v)
  for band = 0, 1 do
    simulator.injectSPortFrame({ module = 0, band = band, rx = 0, physId = 0x18, primId = 0x10, appId = id, value = v })
  end
end
simulator.resetBacklightTimer()
for _ = 1, 100 do
  frame(0xF101, 80) frame(0xF010, 100) frame(0xF104, 810)
  simulator.sleep(0.1)
end
local names = {}
for m = 0, 30 do
  local ok, s = pcall(system.getSource, { category = CATEGORY_TELEMETRY_SENSOR, member = m })
  if ok and s then names[#names + 1] = m .. "=" .. tostring(s:name()) end
end
print("QA SENSORS " .. table.concat(names, " "))
