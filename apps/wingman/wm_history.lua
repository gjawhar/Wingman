-- Wingman history: the per-model flight log, the usual range of each metric,
-- and the judgement of a new flight against it.
--
-- Pure logic over rows. The host reads and appends the file (M<n>_wm.csv);
-- this module parses lines, builds rows, and never touches io itself.
--
-- Row kinds (design part 1, section 4):
--   flight  ts,kind,complete,dur,<metric values...>,flags,limits,reason
--   shown   ts,shown
--   adopt   ts,adopt,metric;metric;...
--   sensor  ts,sensor,metric,name
--
-- Metrics, in the Report's fixed order. Each has a yellow and a red step.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Wingman 4.0.0.
return function(M)

local H = {}

H.METRICS = {
  { key = "t1max",  label = "Cylinder 1 max temp", yellow = 15,   red = 25,   unit = "temp" },
  { key = "t2max",  label = "Cylinder 2 max temp", yellow = 15,   red = 25,   unit = "temp" },
  { key = "spread", label = "Cylinder spread",     yellow = 10,   red = 20,   unit = "temp" },
  { key = "runup",  label = "Ground run-up RPM",   yellow = 125,  red = 250,  unit = "rpm" },
  { key = "ftRpm",  label = "Full-throttle RPM",   yellow = 125,  red = 250,  unit = "rpm" },
  { key = "sag",    label = "Voltage sag",         yellow = 0.05, red = 0.10, unit = "V" },
  { key = "vfr24",  label = "VFR 2.4G low",        yellow = 10,   red = 20,   unit = "%" },
  { key = "vfr9",   label = "VFR 900M low",        yellow = 10,   red = 20,   unit = "%" },
  { key = "rssi24", label = "RSSI 2.4G low",       yellow = 6,    red = 10,   unit = "dB" },
  { key = "rssi9",  label = "RSSI 900M low",       yellow = 6,    red = 10,   unit = "dB" },
}
H.HISTORY = 10      -- flights in the usual range
H.LEARNING = 5      -- flights before anything is flagged
H.AUTO_ADOPT = 3    -- flagged this many flights in a row = joins the range

-- which sensor each metric needs, for "No data" and for sensor-change resets
H.SENSOR_OF = { t1max = "t1", t2max = "t2", spread = "t2", runup = "rpm", ftRpm = "rpm", sag = "volt",
                vfr24 = "vfr24", vfr9 = "vfr9", rssi24 = "rssi24", rssi9 = "rssi9" }

local KEYS = {}
for i, m in ipairs(H.METRICS) do KEYS[i] = m.key end

local S -- { rows = {...} } rows in file order

function H.reset() S = { rows = {} } end
H.reset()

-- ---------------------------------------------------------------- rows <-> lines

local function fmt(v)
  if v == nil then return "" end
  if type(v) == "number" then
    if v == math.floor(v) then return tostring(math.floor(v)) end
    return string.format("%.2f", v)
  end
  return tostring(v)
end

local function split(line)
  local out, pos = {}, 1
  while true do
    local i = string.find(line, ",", pos, true)
    if not i then out[#out + 1] = string.sub(line, pos) break end
    out[#out + 1] = string.sub(line, pos, i - 1)
    pos = i + 1
  end
  return out
end

local function flagsToText(flags)
  local parts = {}
  for _, k in ipairs(KEYS) do
    local f = flags and flags[k]
    if f then parts[#parts + 1] = k .. ":" .. f.level .. f.dir end   -- e.g. t2max:yellow+
  end
  return table.concat(parts, ";")
end

local function flagsFromText(text)
  local flags = {}
  if not text or text == "" then return flags end
  for item in string.gmatch(text, "[^;]+") do
    local k, level, dir = string.match(item, "^(%w+):(%a+)([%+%-])$")
    if k then flags[k] = { level = level, dir = dir } end
  end
  return flags
end

-- A flight row as one CSV line.
function H.flightLine(sum, result)
  local f = { fmt(sum.ts), "flight", sum.complete and "1" or "0", fmt(sum.dur) }
  for _, k in ipairs(KEYS) do f[#f + 1] = fmt(sum[k]) end
  f[#f + 1] = flagsToText(result and result.flags)
  f[#f + 1] = (sum.limitTemp and "T" or "") .. (sum.limitVolt and "V" or "")
  f[#f + 1] = tostring(sum.endReason or "")
  f[#f + 1] = fmt(sum.ftSec)
  f[#f + 1] = fmt(sum.dropouts)
  -- status words, so the Report can be rebuilt after a reboot without re-judging
  local words = {}
  for _, k in ipairs(KEYS) do
    local st = result and result.status and result.status[k]
    if st then words[#words + 1] = k .. ":" .. st.colour .. ":" .. (st.word:gsub("[,;:]", " ")) end
  end
  f[#f + 1] = table.concat(words, ";")
  return table.concat(f, ",")
end

function H.shownLine(ts) return fmt(ts) .. ",shown" end
function H.adoptLine(ts, metrics) return fmt(ts) .. ",adopt," .. table.concat(metrics, ";") end
function H.fsetupLine(ts, id) return fmt(ts) .. ",fsetup," .. tostring(id) end   -- spec 1.1
function H.sensorLine(ts, metric, name) return fmt(ts) .. ",sensor," .. metric .. "," .. tostring(name or "") end

local function parseLine(line)
  if line == "" or string.sub(line, 1, 1) == "#" then return nil end
  local f = split(line)
  if #f < 2 then return nil end
  local kind = f[2]
  local ts = tonumber(f[1]) or 0
  if ts <= 0 or ts > 4e9 then return nil end     -- not a timestamp: a corrupt line
  if kind == "flight" then
    if #f < 4 + #KEYS + 3 then return nil end   -- half-written line: skip
    if #f > 4 + #KEYS + 6 then return nil end   -- a half line with the next one glued on: skip
    local r = { kind = "flight", ts = ts, complete = f[3] == "1", dur = tonumber(f[4]) or 0, v = {} }
    for i, k in ipairs(KEYS) do r.v[k] = tonumber(f[4 + i]) end
    local base = 4 + #KEYS
    r.flags = flagsFromText(f[base + 1])
    r.limitTemp = string.find(f[base + 2] or "", "T", 1, true) ~= nil
    r.limitVolt = string.find(f[base + 2] or "", "V", 1, true) ~= nil
    r.reason = f[base + 3]
    r.ftSec = tonumber(f[base + 4] or "")
    r.dropouts = tonumber(f[base + 5] or "")
    r.status = {}
    for item in string.gmatch(f[base + 6] or "", "[^;]+") do
      local k, colour, word = string.match(item, "^(%w+):(%a+):(.+)$")
      if k then r.status[k] = { word = word, colour = colour } end
    end
    return r
  elseif kind == "shown" then
    return { kind = "shown", ts = ts }
  elseif kind == "adopt" then
    local metrics = {}
    for m in string.gmatch(f[3] or "", "[^;]+") do metrics[#metrics + 1] = m end
    return { kind = "adopt", ts = ts, metrics = metrics }
  elseif kind == "sensor" then
    return { kind = "sensor", ts = ts, metric = f[3], name = f[4] }
  elseif kind == "fsetup" then                 -- spec 1.1: joined onto its flight row by ts
    return { kind = "fsetup", ts = ts, id = tonumber(f[3] or "") }
  end
  return nil
end

-- An fsetup row sets .setup on the flight row with the same ts (the last one wins);
-- it is not kept as a row of its own. Returns true when it was one.
local function joinSetup(rows, r)
  if r.kind ~= "fsetup" then return false end
  for i = #rows, math.max(1, #rows - 6), -1 do
    local fr = rows[i]
    if fr.kind == "flight" and fr.ts == r.ts then fr.setup = r.id break end
  end
  return true
end

-- Load the whole file content (chunked reading is the host's business).
H.KEEP = 80            -- rows kept in memory after a load

-- Returns rows kept, lines skipped, lines in the file. Only the tail is parsed (a
-- parsed flight row is three tables): the file is append-only for years.
function H.load(content)
  local list = {}
  for line in string.gmatch(content or "", "[^\r\n]+") do list[#list + 1] = line end
  return H.loadLines(list)
end

-- The host streams the file and hands over its last lines (no whole-file string).
-- In slices (rule 4e): loadBegin, then loadStep until it returns true, then loadEnd.
function H.loadBegin(list)
  H.reset()
  H.version = (H.version or 0) + 1
  local total = #list
  -- 2 x KEEP: since spec 1.1 every flight row is followed by its fsetup line
  return { list = list, i = math.max(1, total - (2 * H.KEEP + 20) + 1), total = total, skipped = 0 }
end

function H.loadStep(job, maxLines)
  local list, rows = job.list, S.rows
  local stop = job.total
  if maxLines and job.i + maxLines - 1 < stop then stop = job.i + maxLines - 1 end
  for i = job.i, stop do
    local r = parseLine(list[i])
    if r then
      if not joinSetup(rows, r) then rows[#rows + 1] = r end
    else job.skipped = job.skipped + 1 end
    job.i = i + 1                    -- per line: a slice cut short resumes at the next line
  end
  return job.i > job.total
end

function H.loadEnd(job)
  -- Only the recent rows are ever consulted (ranges: the last 10 counted flights;
  -- trend: 12). Older rows would sit in memory all day at ~2 KB a flight.
  if #S.rows > H.KEEP then
    local kept = {}
    for i = #S.rows - H.KEEP + 1, #S.rows do kept[#kept + 1] = S.rows[i] end
    S.rows = kept
  end
  return #S.rows, job.skipped, job.total
end

function H.loadLines(list)
  local job = H.loadBegin(list)
  H.loadStep(job)
  return H.loadEnd(job)
end

-- Index of a row (nil when it is not among the kept rows).
function H.indexOf(row)
  for i, r in ipairs(S.rows) do if r == row then return i end end
  return nil
end

-- Byte position where the last `keep` lines of content (with `total` newlines) begin.
function H.tailStart(content, total, keep)
  local skip, pos = total - keep, 1
  while skip > 0 do
    local e = string.find(content, "\n", pos, true)
    if not e then break end
    pos, skip = e + 1, skip - 1
  end
  return pos
end

function H.addRow(line)
  local r = parseLine(line)
  if r and joinSetup(S.rows, r) then return nil end
  if r then S.rows[#S.rows + 1] = r; H.version = (H.version or 0) + 1 end
  return r
end

function H.rows() return S.rows end

-- ---------------------------------------------------------------- the usual range

-- One pass over the rows for EVERY metric at once: which complete flights count
-- toward each range (after the metric's last sensor row, with a value, and not
-- a flagged value that is still "out": not adopted, not the 3rd in a row).
-- One pass, because ten passes blew the radio's paint budget on day one.
-- The fold is kept between calls (rule 4e): rows are only ever appended, so the state
-- after row i stays valid, and a later call continues from it instead of starting over.
-- A load advances it a few rows per wakeup (H.advance); ranges at an index are
-- memoised when the fold stands exactly there (later adopt rows flip `excluded`).
-- Memory (Gihad, 2026-12-22): a range reads only the last H.HISTORY counted values, so each
-- metric keeps just the tail of entries that can still be read: an entry is dropped from
-- the front once H.HISTORY counted entries follow it. Counted entries never become
-- excluded again (adopt only flips excluded -> counted), so a dropped entry is never
-- needed; `total` keeps the count every entry used to give. 3.1.0 kept them all (~100 KB
-- at 150 flights).
local TRIM_AT = 12          -- kept entries before a trim, plus the metric's place (a trim keeps ~H.HISTORY)
local function newFold()
  local st = {}
  -- each metric trims at its own length: together, every ten flights or so, they put ~2k
  -- on the landing tick (4f: 10,344 at 30 flights, 2026-12-25)
  for i, k in ipairs(KEYS) do st[k] = { out = {}, first = 1, last = 0, consecutive = 0, pending = {}, total = 0, ok = 0, trimAt = TRIM_AT + i } end
  return { st = st, at = 0 }
end

-- Drops counted-out entries from the front: out[first..last] are the kept ones. The front
-- moves by index (no shifting per flight); the array is packed again only now and then.
local function trimFront(m)
  local out, hist, f = m.out, H.HISTORY, m.first
  while f <= m.last and (m.ok - (out[f].excluded and 0 or 1)) >= hist do
    if not out[f].excluded then m.ok = m.ok - 1 end
    out[f] = nil
    f = f + 1
  end
  if f > 64 then                                   -- pack: a few hundred moves once in a while
    local n = m.last - f + 1
    table.move(out, f, m.last, 1)
    for i = n + 1, m.last do out[i] = nil end
    m.last, f = n, 1
  end
  m.first = f
end

local function feed(st, r)
  if r.kind == "sensor" then
    local m = st[r.metric]
    if m then m.out, m.first, m.last, m.consecutive, m.pending, m.total, m.ok = {}, 1, 0, 0, {}, 0, 0 end
  elseif r.kind == "adopt" then
    for _, key in ipairs(r.metrics) do
      local m = st[key]
      if m then
        for _, pnd in ipairs(m.pending) do
          if pnd.excluded then m.ok = m.ok + 1 end
          pnd.excluded = false
        end
        m.pending, m.consecutive = {}, 0
      end
    end
  elseif r.kind == "flight" and r.complete then
    for _, k in ipairs(KEYS) do
      local v = r.v[k]
      if v ~= nil then
        local m = st[k]
        local entry = { value = v, excluded = false }
        if r.flags[k] then
          -- three in a row, SAME direction (design, section 11): a swing up then down
          -- is two different stories, not one trend
          if m.lastDir ~= r.flags[k].dir then m.consecutive, m.pending = 0, {} end
          m.lastDir = r.flags[k].dir
          m.consecutive = m.consecutive + 1
          if m.consecutive >= H.AUTO_ADOPT then
            m.pending, m.consecutive = {}, 0     -- adopted: the next run starts from zero
          else
            entry.excluded = true
            m.pending[#m.pending + 1] = entry
          end
        else
          m.consecutive, m.pending, m.lastDir = 0, {}, nil
        end
        m.last = m.last + 1
        m.out[m.last] = entry
        m.total = m.total + 1
        if not entry.excluded then m.ok = m.ok + 1 end
        if m.last - m.first >= m.trimAt then trimFront(m) end   -- in batches: cheaper per flight (4f)
      end
    end
  end
end

-- Ranges of the last H.HISTORY counted flights for every metric, plus how many
-- complete flights with a value exist at all per metric (for learning).
local function rangesOf(st)
  local ranges, totals = {}, {}
  for _, k in ipairs(KEYS) do
    local m = st[k]
    local entries = m.out
    local counted = {}
    for i = m.last, m.first, -1 do
      local e = entries[i]
      if not e.excluded then
        counted[#counted + 1] = e.value
        if #counted >= H.HISTORY then break end
      end
    end
    totals[k] = st[k].total
    if #counted > 0 then
      local lo, hi = counted[1], counted[1]
      for _, v in ipairs(counted) do
        if v < lo then lo = v end
        if v > hi then hi = v end
      end
      ranges[k] = { lo = lo, hi = hi, n = #counted }
    end
  end
  return ranges, totals
end

local MEMO_KEEP = 4

local function memoise(idx, fold)
  local memo = S.memo
  if not memo then memo = { order = {} } S.memo = memo end
  local hit = memo[idx]
  if hit then return hit end
  local ranges, totals = rangesOf(fold.st)
  hit = { ranges, totals }
  memo[idx] = hit
  local order = memo.order
  order[#order + 1] = idx
  if #order > MEMO_KEEP then memo[table.remove(order, 1)] = nil end
  return hit
end

-- Moves the kept fold towards row `upTo` (default: all rows), at most `maxRows` rows
-- (default: all). True once it stands at `upTo` (the ranges there are then memoised).
function H.advance(upTo, maxRows)
  upTo = upTo or #S.rows
  local fold = S.fold
  if not fold or fold.at > upTo then fold = newFold() S.fold = fold end
  local stop = upTo
  if maxRows and fold.at + maxRows < stop then stop = fold.at + maxRows end
  local rows = S.rows
  local fed = stop > fold.at
  for i = fold.at + 1, stop do feed(fold.st, rows[i]) end
  fold.at = stop
  if stop < upTo then return false end
  -- a sliced call that fed rows leaves the ranges to the next one (4f: the last rows plus
  -- the ranges were 9.6k on one tick); an unsliced call (no maxRows) does it all now
  if maxRows and fed and not (S.memo and S.memo[upTo]) then return false end
  memoise(upTo, fold)
  return true
end

function H.resetFold() S.fold = nil end

function H.rangesAll(upToIndex)
  local upTo = upToIndex or #S.rows
  local hit = S.memo and S.memo[upTo]
  if hit then return hit[1], hit[2] end
  if not S.fold or S.fold.at <= upTo then
    H.advance(upTo)
    hit = S.memo[upTo]
    return hit[1], hit[2]
  end
  -- an index behind the kept fold (not asked for today): fold a fresh copy
  local fold = newFold()
  for i = 1, upTo do feed(fold.st, S.rows[i]) end
  return rangesOf(fold.st)
end

function H.range(metricKey, upToIndex)
  local ranges, totals = H.rangesAll(upToIndex)
  return ranges[metricKey], totals[metricKey]
end


-- ---------------------------------------------------------------- judgement

local function step(level, m, delta)
  if delta >= m.red then return "red" end
  if delta >= m.yellow then return "yellow" end
  return nil
end

-- Judge a summary against the history as it stands (the flight is not yet a row).
-- opts.has = sensors configured; opts.cylinders = 1 or 2.
-- Returns result = { flags = {key={level,dir,delta}}, status = {key={word,colour}},
--                    nChanges, popup, learning = {key=n} }
function H.evaluate(sum, opts)
  opts = opts or {}
  local has = opts.has or {}
  local result = { flags = {}, status = {}, nChanges = 0, popup = false, learning = {}, ranges = {} }
  local allRanges, allTotals = H.rangesAll()
  for _, m in ipairs(H.METRICS) do
    local k = m.key
    local sensor = H.SENSOR_OF[k]
    local tracked = has[sensor] ~= false and not (opts.cylinders == 1 and (k == "t2max" or k == "spread"))
    if tracked then
      local range, total = allRanges[k], allTotals[k] or 0
      result.ranges[k] = range
      local v = sum[k]
      if not sum.complete then
        result.status[k] = { word = "Not compared", colour = "grey" }
      elseif v == nil then
        if k == "runup" then
          -- no full-throttle hold of 4 s on the ground, 10 s or more before takeoff
          result.status[k] = { word = sum.runupShort and "Short run-up" or "No run-up", colour = "grey" }
        elseif k == "ftRpm" and sum.seen and sum.seen.rpm then
          result.status[k] = { word = "Not enough data", colour = "grey" }   -- under 10 s full throttle (Gihad, 2026-12-14)
        elseif sum.seen and sum.seen[sensor] then
          result.status[k] = { word = "Not compared", colour = "grey" }
        else
          result.status[k] = { word = "No data", colour = "yellow" }
          result.popup = true
          result.nChanges = result.nChanges + 1
        end
      elseif total < H.LEARNING or not range then
        -- this flight counts as one of the learning flights, so the first reads "1 of 5"
        result.learning[k] = total + 1
        result.status[k] = { word = "Learning " .. (total + 1) .. " of " .. H.LEARNING, colour = "grey" }
      else
        local level, dir, delta
        if v > range.hi then dir, delta = "+", v - range.hi
        elseif v < range.lo then dir, delta = "-", range.lo - v end
        if dir then level = step(nil, m, delta) end
        if level then
          result.flags[k] = { level = level, dir = dir, delta = delta }
          result.status[k] = { word = (dir == "+" and "Up " or "Down ") .. fmt(math.floor(delta * 100 + 0.5) / 100), colour = level }
          result.nChanges = result.nChanges + 1
          result.popup = true
        else
          result.status[k] = { word = "Normal", colour = "green" }
        end
      end
      -- a limit that fired overrides the word for that metric
      if (k == "t1max" or k == "t2max") and sum.limitTemp then
        result.status[k] = { word = "Limit reached", colour = "red" }
        result.popup = true
      elseif k == "sag" and sum.limitVolt then
        result.status[k] = { word = "Limit reached", colour = "red" }
        result.popup = true
      end
    end
  end
  if not sum.complete then result.popup = false result.nChanges = 0 end
  return result
end

-- Values of a metric over the last n complete flights, oldest first, for the trend strip.
function H.trend(metricKey, n)
  local out = {}
  for i = #S.rows, 1, -1 do
    local r = S.rows[i]
    if r.kind == "sensor" and r.metric == metricKey then out.stop = r.name break end   -- why it starts here
    if r.kind == "flight" and r.complete and r.v[metricKey] ~= nil then
      table.insert(out, 1, { value = r.v[metricKey], flagged = r.flags[metricKey] ~= nil, ts = r.ts })
      if #out >= n then break end
    end
  end
  return out
end

-- Metrics adopted (New normal) for a given flight row.
function H.adoptedFor(flightRow)
  local out, after = {}, false
  for _, r in ipairs(S.rows) do
    if r == flightRow then after = true
    elseif after and r.kind == "adopt" and r.ts == flightRow.ts then
      for _, m in ipairs(r.metrics) do out[m] = true end
    end
  end
  return out
end

-- The most recent flight row, and whether a pop-up was shown for it.
-- The newest flight by timestamp, not by file position: a recovered incomplete row or a
-- clock set back can append an older flight after a newer one (wakeup work; <= KEEP rows).
function H.lastFlight()
  -- kept until the rows change: the load's last step and the Report's first build both
  -- ask, a tick apart (4f: ~3.6k a walk over 600 rows)
  local c = S.lastFlightMemo
  if c and c.ver == H.version and c.n == #S.rows then return c.last, c.shown end
  local last, shown = nil, false
  for i = 1, #S.rows do
    local r = S.rows[i]
    if r.kind == "flight" and (not last or r.ts >= last.ts) then last = r end
  end
  if last then
    for i = 1, #S.rows do
      local r = S.rows[i]
      if r.kind == "shown" and r.ts == last.ts then shown = true break end
    end
  end
  S.lastFlightMemo = { ver = H.version, n = #S.rows, last = last, shown = shown }
  return last, shown
end

M.wmh = H
end
