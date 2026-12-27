local OLD, NEW = ...
local function mk(path) local M = {} assert(loadfile(path))()(M) return M.wmh end
local KEYS = { "t1max","t2max","spread","runup","ftRpm","sag","vfr24","vfr9","rssi24","rssi9" }
local function same(a, b)
  for _, k in ipairs(KEYS) do
    local x, y = a[k], b[k]
    if (x == nil) ~= (y == nil) then return false, k end
    if x and (x.lo ~= y.lo or x.hi ~= y.hi or x.n ~= y.n) then return false, k end
  end
  return true
end
local function sameT(a, b) for _, k in ipairs(KEYS) do if a[k] ~= b[k] then return false, k end end return true end
local fails, compares = 0, 0
local function check(rowsFn, label, seed)
  local Ho, Hn = mk(OLD), mk(NEW)
  Ho.reset(); Hn.reset()
  local ro, rn = rowsFn(), rowsFn()
  for _, r in ipairs(ro) do Ho.rows()[#Ho.rows() + 1] = r end
  for _, r in ipairs(rn) do Hn.rows()[#Hn.rows() + 1] = r end
  local n = #ro
  -- in order (the kept fold), then a few behind (fresh fold)
  local order = {}
  for i = 1, n do order[#order + 1] = i end
  math.randomseed(seed or 1)
  for _ = 1, 20 do order[#order + 1] = math.random(1, n) end
  for _, i in ipairs(order) do
    local a, ta = Ho.rangesAll(i)
    local b, tb = Hn.rangesAll(i)
    compares = compares + 1
    local ok, k = same(a, b)
    local ok2, k2 = sameT(ta, tb)
    if not (ok and ok2) then fails = fails + 1 if fails < 10 then print("DIFF", label, i, k or k2) end end
  end
end
-- synthetic: random flights, flags in both directions, adopts, sensor resets, incomplete flights
local function synth(seed, n)
  return function()
    math.randomseed(seed)
    local rows = {}
    for i = 1, n do
      local p = math.random()
      if p < 0.04 then rows[#rows + 1] = { kind = "sensor", metric = KEYS[math.random(#KEYS)], ts = i }
      elseif p < 0.10 then
        local ms = {} for _ = 1, math.random(1, 3) do ms[#ms + 1] = KEYS[math.random(#KEYS)] end
        rows[#rows + 1] = { kind = "adopt", metrics = ms, ts = i }
      else
        local r = { kind = "flight", ts = i, complete = math.random() > 0.1, v = {}, flags = {} }
        for _, k in ipairs(KEYS) do
          if math.random() > 0.15 then r.v[k] = math.random(1, 1000) end
          if math.random() < 0.3 then r.flags[k] = { dir = (math.random() < 0.5) and "up" or "down" } end
        end
        rows[#rows + 1] = r
      end
    end
    return rows
  end
end
for s = 1, 60 do check(synth(s, 40 + s * 5), "synth" .. s, s) end
-- build review: long out-of-range runs (longer than HISTORY + TRIM_AT), alternating and
-- same-direction, each followed by an adopt of every metric, then normal flights again
local function runs(dirFn, len)
  return function()
    local rows, ts = {}, 0
    local function flight(flagged, i)
      ts = ts + 1
      local r = { kind = "flight", ts = ts, complete = true, v = {}, flags = {} }
      for _, k in ipairs(KEYS) do
        r.v[k] = 100 + (ts % 17)
        if flagged then r.flags[k] = { dir = dirFn(i) } end
      end
      rows[#rows + 1] = r
    end
    for i = 1, 15 do flight(false, i) end
    for round = 1, 3 do
      for i = 1, len do flight(true, i) end
      ts = ts + 1
      rows[#rows + 1] = { kind = "adopt", metrics = KEYS, ts = ts }
      for i = 1, 5 do flight(false, i) end
    end
    return rows
  end
end
check(runs(function(i) return (i % 2 == 0) and "up" or "down" end, 45), "alternating run", 3)
check(runs(function() return "up" end, 45), "same-direction run", 4)
check(runs(function(i) return (i % 3 == 0) and "up" or "down" end, 70), "mixed run", 5)
-- real-shaped datasets through the parser
for _, c in ipairs({ select(3, ...) }) do              -- dataset contents (the .py reads the files)
  local f = "dataset"
  local function rowsFn()
    local H = mk(OLD) H.load(c)
    local out = {} for i, r in ipairs(H.rows()) do out[i] = r end
    return out
  end
  check(rowsFn, f, 7)
end
print(string.format("equivalence: %d comparisons, %d differ", compares, fails))
if fails > 0 or compares < 1000 then error("ranges differ from the keep-everything fold") end
