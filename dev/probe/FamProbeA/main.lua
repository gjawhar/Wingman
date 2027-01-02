-- FamProbeA: answers build's probes P1-P4 for the family rewrite (probe/FAMPROBE.md).
-- Install FamProbeA AND FamProbeB, reboot, put "FamProbe A" on a full page.
-- Writes results.txt in its own folder and shows each VERDICT on screen.
-- Every step is pcall'd, so a missing API is a result, never a crash.
local G = _G
G.FAMPROBE = G.FAMPROBE or { loaded = {} }
G.FAMPROBE.loaded.A = os.time()

local BASES = { "/scripts/FamProbeA/", "SCRIPTS:/FamProbeA/" }
local S = { base = nil, lines = {}, done = false, step = 0 }

local function save(text)
  local bases = S.base and { S.base } or BASES
  for i = 1, #bases do
    local ok, f = pcall(io.open, bases[i] .. "results.txt", "a")
    if ok and f then
      f:write(text .. "\n")
      f:close()
      S.base = bases[i]
      return
    end
  end
end

local function say(id, verdict, detail)
  local line = id .. " " .. verdict .. (detail and (" " .. tostring(detail)) or "")
  S.lines[#S.lines + 1] = line
  save(os.time() .. " " .. line)
end

local function try(id, fn)
  local ok, verdict, detail = pcall(fn)
  if ok then say(id, verdict or "?", detail) else say(id, "ERROR", verdict) end
end

-- P0: which radio and firmware
local function p0()
  local v = system.getVersion()
  return "INFO", string.format("board=%s ethos=%s.%s.%s sim=%s", tostring(v.board), tostring(v.major),
    tostring(v.minor), tostring(v.revision), tostring(v.simulation))
end

-- P1: do two apps' scripts share one Lua state?
local function p1()
  local seen = G.FAMPROBE and G.FAMPROBE.loaded or {}
  local pk = G.package
  local mark = pk and pk.loaded and pk.loaded.famprobe_mark
  if seen.B then
    return "SHARED", "B's global is visible here; package.loaded mark=" .. tostring(mark)
  end
  return "SEPARATE", "B's global not visible (is FamProbeB installed and the radio rebooted?)"
end

-- P3: can Lua learn a file's size or seek to its end?
local function p3()
  local path = (S.base or BASES[1]) .. "p3.txt"
  local f = assert(io.open(path, "w"))
  for _ = 1, 50 do f:write(string.rep("x", 99) .. "\n") end   -- 5,000 bytes
  f:close()
  local parts = {}
  local okStat, st = pcall(function() return os.stat and os.stat(path) end)
  parts[#parts + 1] = "os.stat=" .. ((okStat and type(st) == "table") and tostring(st.size) or ("no:" .. tostring(st)))
  f = assert(io.open(path, "r"))
  local okEnd, size = pcall(function() return f:seek("end") end)
  parts[#parts + 1] = "seek(end)=" .. tostring(okEnd and size or ("no:" .. tostring(size)))
  local okSet, tail = pcall(function() f:seek("set", 4990) return f:read(10) end)
  parts[#parts + 1] = "seek(set)+read=" .. tostring(okSet and (tail and #tail) or ("no:" .. tostring(tail)))
  f:close()
  local works = (okEnd and size == 5000) or (okStat and type(st) == "table" and st.size == 5000)
  return works and "SIZE_OK" or "NO_SIZE", table.concat(parts, " ")
end

-- P4: RAM and visibility APIs
local function p4()
  local parts = {}
  local okV, vis = pcall(function() return lcd.isVisible() end)
  parts[#parts + 1] = "lcd.isVisible=" .. (okV and tostring(vis) or ("no:" .. tostring(vis)))
  local okM, mem = pcall(function() return system.getMemoryUsage() end)
  if okM and type(mem) == "table" then
    local kv = {}
    for k, x in pairs(mem) do kv[#kv + 1] = tostring(k) .. "=" .. tostring(x) end
    table.sort(kv)
    parts[#parts + 1] = "getMemoryUsage={" .. table.concat(kv, ",") .. "}"
  else
    parts[#parts + 1] = "getMemoryUsage=" .. (okM and tostring(mem) or ("no:" .. tostring(mem)))
  end
  local okP, prev = pcall(collectgarbage, "setpause", 120)
  parts[#parts + 1] = "setpause=" .. (okP and ("ok prev=" .. tostring(prev)) or ("no:" .. tostring(prev)))
  if okP and type(prev) == "number" then pcall(collectgarbage, "setpause", prev) end
  local okC, kb = pcall(collectgarbage, "count")
  parts[#parts + 1] = "count=" .. (okC and string.format("%.0fKB", kb) or "no")
  return "INFO", table.concat(parts, " ")
end

local STEPS = { { "P0", p0 }, { "P1", p1 }, { "P3", p3 }, { "P4", p4 } }

local function create() return {} end

local function wakeup(widget)
  if S.done then return end
  S.step = S.step + 1
  if S.step == 1 then save("---- FamProbe run " .. os.time()) end
  local s = STEPS[S.step]
  if s then try(s[1], s[2]) else
    say("P2", "LOOK", "widget list: is there 'FC key flcnt40' and 'FC key fltcnt4'?")
    say("END", "DONE", "results.txt in " .. tostring(S.base))
    S.done = true
  end
  lcd.invalidate()
end

local function paint(widget)
  lcd.color(lcd.RGB(255, 255, 255))
  pcall(lcd.font, FONT_S)
  local y = 2
  lcd.drawText(4, y, "FamProbe A (build probes P1-P4)")
  for i = 1, #S.lines do
    y = y + 20
    lcd.drawText(4, y, string.sub(S.lines[i], 1, 90))
  end
end

local function init()
  system.registerWidget({ key = "fmprba", name = "FamProbe A", create = create, wakeup = wakeup, paint = paint })
end

return { init = init }
