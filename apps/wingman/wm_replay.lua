-- wm_replay.lua: the simulator-only flight replay (a replay.csv beside the app, from a
-- real flight log). Loaded by wm_host only when system.getVersion().simulation is true
-- (4.1.1: kept out of the radio's memory).

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local R = {}

function R.load(S, core, REPLAY_FILES)
  for _, p in ipairs(REPLAY_FILES) do
    local content = core.readFile(p)
    if content then
      local rows, head = {}, nil
      for line in string.gmatch(content, "[^\r\n]+") do
        local f = {}
        for v in string.gmatch(line .. ",", "([^,]*),") do f[#f + 1] = v end
        if not head then
          head = {}
          for i, n in ipairs(f) do head[n] = i end
        elseif #f > 10 then
          rows[#rows + 1] = f
        end
      end
      if head and #rows > 0 then
        S.replay = { rows = rows, head = head, startAt = nil }
        core.diag("wm_replay", p .. " " .. #rows .. " rows")
      end
      return
    end
  end
end

function R.values(S, now)
  local r = S.replay
  if not r then return nil end
  r.startAt = r.startAt or now
  local idx = math.floor((now - r.startAt) / 0.27) + 1
  if idx > #r.rows then return nil end
  local row = r.rows[idx]
  local function col(name) local i = r.head[name] return i and tonumber(row[i]) or nil end
  local function raw(name) local i = r.head[name] return i and row[i] or nil end
  local thr = col("Throttle")
  return { rpm = col("ENGINE RPM(r/m)"), t1 = col("LEFT TEMP(°F)"), t2 = col("RIGHT TEMP(°F)"), volt = col("RxBatt(V)"),
           vfr24 = col("VFR 2.4G(%)"), vfr9 = col("VFR 900M(%)"), rssi24 = col("RSSI 2.4G(dB)"), rssi9 = col("RSSI 900M(dB)"),
           thr = thr, kill = raw("SF") == "1", tel = col("RxBatt(V)") ~= nil, counted = (now - r.startAt) >= 1,
           airborne = (now - r.startAt) >= 1 }
end

M.wmrep = R
end
