-- QA bench probe (4.1.1 short run): what the firmware reports for the four QA logic
-- switches (L1 timer start, L2 timer reset, L3 low idle, L4 ignition kill) and timer 1.
local parts = {}
for m = 0, 3 do
  local ok, s = pcall(system.getSource, { category = CATEGORY_LOGIC_SWITCH, member = m })
  local st = ok and s and s:state()
  parts[#parts + 1] = string.format("L%d=%s", m + 1, tostring(st))
end
local okT, t = pcall(model.getTimer, 0)
if okT and t then
  local okR, run = pcall(function() return t:running() end)
  parts[#parts + 1] = string.format("T1=%s run=%s", tostring(t:value()), okR and tostring(run) or "n/a")
end
for i = 0, 3 do
  local ok, s = pcall(system.getSource, { category = CATEGORY_SWITCH, member = i })
  parts[#parts + 1] = string.format("S%d=%s/%s", i, ok and s and tostring(s:value()) or "?", ok and s and tostring(s:state()) or "?")
end
print("QA BENCH " .. table.concat(parts, " "))
