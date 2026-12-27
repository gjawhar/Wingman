-- Flight Counter 2 -- storage, model identity, totals and the counting rules.
-- Everything that touches a file lives here; draw/screen only read core.view().
--
-- Data lives in a SIBLING folder of the script (SCRIPTS:/FlightCountData/),
-- so installing or updating the script can never replace it:
--   models.csv   one line per model: key,file,rxid,name,created,v1
--   M<k>.csv     that model's append-only log: ts,date,kind,n,extra
-- Log kinds: f = flight (n=1), u = undo (n=-1, extra = date of the undone
-- flight), b = flights before Flight Counter (latest wins), e = erase (all
-- earlier rows ignored), id = provenance (name/file at the time).
-- A log is never rewritten, so a glitch can at worst lose the line being
-- written, never the history. A log that exists but cannot be read is an
-- ERROR state (shown as dashes), never "empty": v1 lost counts exactly by
-- treating a failed read as zero.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Flight Count 4.0.0.
return function(M)

local core = {}

core.VERSION = (M.app and M.app.version) or "0.0.0"   -- from app.json, through app.lua
core.APPTAG = ((M.app and M.app.name) or "?") .. " " .. core.VERSION   -- diag.csv's app column

local DEDUPE_SEC   = 5     -- two widgets firing for the same activation
local RETRY_SEC    = 1
local JUST_SEC     = 5     -- "Flight N logged" pill
local DIAG_CAP     = 300
local NEW_WAIT_SEC = 3     -- a new model with Wingman 3.x installed: let Wingman file it first
local V1_DIRS      = { "SCRIPTS:/FlightCount/Files/", "/scripts/FlightCount/Files/" }
local DATA_DIRS    = { "SCRIPTS:/FlightCountData/", "/scripts/FlightCountData/" }
local MODEL_DIRS   = { "/models/", "RADIO:/models/", "SD:/models/", "/", "RADIO:/", "SD:/" }
local SETTLE_SEC   = 3     -- a changed model file name gets this long to settle

local S = {
  dir = nil,            -- resolved data folder
  modelsDir = false,    -- false = not resolved yet, nil = unknown (never adopt)
  index = nil,          -- array of records, nil until models.csv was read
  indexError = nil,
  key = nil,            -- bound model key
  rec = nil,            -- bound record
  path = nil, name = nil,
  loaded = false,       -- log read successfully for the bound model
  loadError = nil,
  log = nil,            -- parsed log (see parseLog)
  pending = {},         -- rows not yet written: { key=, fields= }
  lastLoggedAt = nil,   -- os.time() of the last flight logged this power-up
  countedThisPower = {},-- key -> true once a flight was logged this power-up
  just = nil,           -- { n=, at= } for the "logged" pill
  note = nil,           -- { text=, at=, sec= } one-time notices (v1 pre-fill)
  retryAt = 0,
  diagLost = 0, diagCount = nil,
  bootAt = nil, bootRowDone = false,
  pathSeenAt = nil,     -- first wakeup that saw a different model file name
  version = 0,          -- bumps whenever totals change (view cache)
  viewCache = nil, viewDay = nil, viewVersion = nil,
  needNl = {},          -- path -> true while its last line lacks a newline
  size = {},            -- path -> the log's size as this app last read or wrote it (syncLog)
}
core.S = S

-- One counting state per model, shared by every widget (see core.poll).
local function newCounter()
  return { seenOff = false, startAt = nil, latched = false, state = "idle" }
end

-- ---------------------------------------------------------------- time

-- os.date builds a string; it is asked for many times a second, so one per second.
local dayAt, dayStr = nil, nil
local function today(t)
  t = t or os.time()
  if t ~= dayAt then dayAt, dayStr = t, os.date("%Y-%m-%d", t) end
  return dayStr
end
core.today = today

local function ymOf(date) return string.sub(date or "", 1, 7) end

-- ---------------------------------------------------------------- files

local function exists(p)
  if os.stat then
    local ok, st = pcall(os.stat, p)
    if ok then return st ~= nil, st end
  end
  local f = io.open(p, "r")
  if f then f:close() return true, nil end
  return false, nil
end
core.exists = exists

local function readAll(f)
  local chunks = {}
  while true do
    local chunk = f:read(2048)
    if not chunk or chunk == "" then break end
    chunks[#chunks + 1] = chunk
    if #chunk < 2048 then break end
  end
  return table.concat(chunks)
end

-- Returns content, nil on success; nil, "missing" when the file does not
-- exist; nil, <reason> when it exists but could not be read in full.
local function readFile(p)
  local present, st = exists(p)
  if not present then return nil, "missing" end
  local f = io.open(p, "r")
  if not f then return nil, "open failed" end
  local ok, content = pcall(readAll, f)
  pcall(function() f:close() end)
  if not ok then return nil, "read failed" end
  content = content or ""
  if st and type(st.size) == "number" and st.size > 0 and #content < st.size then
    return nil, "short read " .. #content .. "/" .. st.size
  end
  return content, nil
end
core.readFile = readFile

local function splitLine(line)
  local out = {}
  for field in string.gmatch(line .. ",", "([^,]*),") do out[#out + 1] = field end
  return out
end

local function lines(content)
  local rows = {}
  for line in (content or ""):gmatch("[^\r\n]+") do
    if line ~= "" and string.sub(line, 1, 1) ~= "#" then rows[#rows + 1] = splitLine(line) end
  end
  return rows
end

local function clean(s) return (tostring(s or ""):gsub("[,\r\n]", " ")) end

-- Append one line. Success means the file grew by it: on a full card the open and
-- the write both "succeed" and the row would be lost without a trace.
local function appendLine(p, fields)
  local _, st = exists(p)
  local before = (st and type(st.size) == "number") and st.size or nil
  local f = io.open(p, "a")
  if not f then return false end
  local text = table.concat(fields, ",") .. "\n"
  -- the file's last line lost its newline (power off or a full card mid-write):
  -- start on a fresh line, or this row would glue to it and both would be lost
  if S.needNl[p] then text = "\n" .. text end
  local ok = pcall(function() f:write(text) end)
  pcall(function() f:close() end)
  if not ok then return false end
  if before then
    local _, after = exists(p)
    if after and type(after.size) == "number" then
      if after.size >= before + #text then
        S.needNl[p] = nil
        -- only when nobody else wrote since this app last looked: a row the other app
        -- appended in between must still show as a size change to syncLog
        if S.size[p] == nil or S.size[p] == before then S.size[p] = after.size end
        return true
      end
      if after.size > before then S.needNl[p] = true end     -- part of the row landed
      return false
    end
  end
  S.needNl[p] = nil
  return true
end

-- models.csv is the only file ever rewritten: written to a temp file first,
-- then renamed over the old one, so a failed write leaves the old index.
local function writeIndex()
  if not S.dir or not S.index then return false end
  local tmp, real = S.dir .. "models.tmp", S.dir .. "models.csv"
  local f = io.open(tmp, "w")
  if not f then return false end
  local ok = pcall(function()
    f:write("# Flight Counter 2 models: key,file,rxid,name,created,v1\n")
    for i = 1, #S.index do
      local r = S.index[i]
      f:write(table.concat({ r.key, clean(r.file), clean(r.rxid), clean(r.name), r.created or "", r.v1 or "" }, ",") .. "\n")
    end
  end)
  pcall(function() f:close() end)
  if not ok then return false end
  if os.rename then
    if exists(real) and os.remove then pcall(os.remove, real) end
    local rok, rres = pcall(os.rename, tmp, real)
    if rok and rres ~= nil and rres ~= false then return true end
  end
  -- No working rename: fall back to a direct write of the real file.
  f = io.open(real, "w")
  if not f then return false end
  ok = pcall(function()
    f:write("# Flight Counter 2 models: key,file,rxid,name,created,v1\n")
    for i = 1, #S.index do
      local r = S.index[i]
      f:write(table.concat({ r.key, clean(r.file), clean(r.rxid), clean(r.name), r.created or "", r.v1 or "" }, ",") .. "\n")
    end
  end)
  pcall(function() f:close() end)
  return ok
end

-- ---------------------------------------------------------------- diag

local function diag(code, detail)
  if not S.dir then return false end
  if S.diagCount == nil then
    -- first write this power-up: a diag.csv that grew over many boots is trimmed now
    local _, st = exists(S.dir .. "diag.csv")
    S.diagCount = (st and type(st.size) == "number" and st.size > 40000) and (DIAG_CAP + 50) or 0
  end
  detail = clean(detail)
  if S.diagLost > 0 then detail = detail .. " lost=" .. S.diagLost end
  -- the last column names the app: Flight Count and Wingman share this file (S-27)
  local ok = appendLine(S.dir .. "diag.csv", { tostring(os.time()), clean(S.name or "?"), code, detail, clean(core.APPTAG) })
  if ok then
    S.diagLost = 0
    S.diagCount = (S.diagCount or 0) + 1
    if S.diagCount > DIAG_CAP + 50 then
      local content = readFile(S.dir .. "diag.csv")
      if content then
        local rows = lines(content)
        local f = io.open(S.dir .. "diag.csv", "w")
        if f then
          for i = math.max(1, #rows - DIAG_CAP + 1), #rows do f:write(table.concat(rows[i], ",") .. "\n") end
          f:close()
          S.diagCount = math.min(#rows, DIAG_CAP)
        end
      end
    end
  else
    S.diagLost = S.diagLost + 1
  end
  return ok
end
core.diag = diag

-- ---------------------------------------------------------------- folders

local function resolveDataDir()
  -- A folder that already holds models.csv wins, so two boots can never
  -- split the data between two spellings of the same place.
  for i = 1, #DATA_DIRS do
    if exists(DATA_DIRS[i] .. "models.csv") then return DATA_DIRS[i] end
  end
  for i = 1, #DATA_DIRS do
    local d = DATA_DIRS[i]
    if os.mkdir then pcall(os.mkdir, string.sub(d, 1, -2)) end
    local p = d .. "probe.tmp"
    local f = io.open(p, "w")
    if f then
      f:write("x"); f:close()
      if os.remove then pcall(os.remove, p) end
      return d
    end
  end
  return nil
end

local function resolveModelsDir(path)
  if not path or path == "" then return nil end
  for i = 1, #MODEL_DIRS do
    if exists(MODEL_DIRS[i] .. path) then return MODEL_DIRS[i] end
  end
  return nil
end

-- ---------------------------------------------------------------- model

local function modelPath()
  local ok, p = pcall(model.path)
  if ok and type(p) == "string" and p ~= "" then return p end
  return nil
end

local function modelName()
  local ok, n = pcall(model.name)
  if ok and type(n) == "string" and n ~= "" then return n end
  return "Model"
end

local function modelRxid()
  local ok, ids = pcall(model.id)
  if not ok or type(ids) ~= "table" then return "" end
  local parts = {}
  for i = 1, #ids do parts[#parts + 1] = tostring(ids[i]) end
  return table.concat(parts, "|")
end

-- ---------------------------------------------------------------- index

local function loadIndex()
  local content, err = readFile(S.dir .. "models.csv")
  if err == "missing" then
    -- Power lost between removing the old index and renaming the new one in:
    -- the finished temp file is the index. Without this the next boot started
    -- a fresh index and handed another plane the key M1 of an existing log.
    local tmpContent = readFile(S.dir .. "models.tmp")
    if tmpContent and string.find(tmpContent, "# Flight Counter 2 models", 1, true) then
      content, err = tmpContent, nil
      if os.rename then pcall(os.rename, S.dir .. "models.tmp", S.dir .. "models.csv") end
    else
      S.index, S.indexError = {}, nil
      return true
    end
  end
  if not content then
    S.indexError = err
    return false
  end
  local idx = {}
  for _, r in ipairs(lines(content)) do
    if r[1] and r[1] ~= "" then
      idx[#idx + 1] = { key = r[1], file = r[2] or "", rxid = r[3] or "", name = r[4] or "",
                        created = r[5] or "", v1 = r[6] or "" }
    end
  end
  S.index, S.indexError = idx, nil
  return true
end

local function findBy(field, value)
  for i = 1, #S.index do
    if S.index[i][field] == value then return S.index[i] end
  end
  return nil
end

local function nextKey()
  local maxN = 0
  for i = 1, #S.index do
    local n = tonumber(string.match(S.index[i].key, "^M(%d+)$") or "")
    if n and n > maxN then maxN = n end
  end
  -- never a key whose log already exists on the card (a lost index must not cross-wire planes)
  local n = maxN + 1
  while n < maxN + 100 and exists(S.dir .. "M" .. n .. ".csv") do n = n + 1 end
  return "M" .. n
end

local function logPath(key) return S.dir .. key .. ".csv" end

-- Another family app (Wingman) may have added a model to models.csv since this app
-- read it. Before a record is added or the index rewritten, the card's copy is read
-- again and any record this app does not hold yet is kept, so neither app's rewrite
-- drops the other's model (S-25). Records this app already holds win, so a rename
-- that only Wingman saw is written back under the old name until this app's own bind
-- or rename check catches up; no count is lost either way.
local function mergeIndex()
  if not (S.dir and S.index) then return end
  local content = readFile(S.dir .. "models.csv")
  if not content then return end
  for _, r in ipairs(lines(content)) do
    if r[1] and r[1] ~= "" and not findBy("key", r[1]) then
      S.index[#S.index + 1] = { key = r[1], file = r[2] or "", rxid = r[3] or "", name = r[4] or "",
                                created = r[5] or "", v1 = r[6] or "" }
    end
  end
end

-- ---------------------------------------------------------------- v1 pre-fill

local function readV1Number(dir, name, suffix)
  local content = readFile(dir .. name .. "-" .. suffix .. ".txt")
  if not content then return nil end
  local v = tonumber((content:match("^%s*(.-)%s*$") or ""):match("^[%d%.%-]+") or "")
  return v
end

-- v1 kept only totals, keyed by model name. Read-only: v1's files are never
-- written. Returns the undated total (lifetime + starting count) or nil.
function core.v1Total(name)
  for i = 1, #V1_DIRS do
    local life = readV1Number(V1_DIRS[i], name, "Lifetime")
    local preset = readV1Number(V1_DIRS[i], name, "Preset")
    if life or preset then
      local total = math.floor((life or 0) + (preset or 0) + 0.5)
      if total > 0 then return total end
      return nil
    end
  end
  return nil
end

local function v1Claimed(name)
  for i = 1, #S.index do
    if S.index[i].v1 == name then return true end
  end
  return false
end

-- ---------------------------------------------------------------- log

local function emptyLog()
  return { before = 0, beforeV1 = false, ts = {}, date = {}, startDate = nil, lastTs = nil,
           byDate = {}, byMonth = {} }
end

-- Rows after the latest erase count. Flights are kept as a list of
-- { ts=, date= }; an undo removes the latest remaining flight.
-- Flights are two parallel arrays (ts[], date[]), not a table per flight: a
-- multi-year log of 2000 flights is then ~60 KB in memory instead of ~200 KB.
-- Lines are parsed one at a time, never materialised as a table of rows.
-- Counts per date and per month are kept as flights come and go, so the view never
-- walks the whole list (rule 4e: 1,000 flights were ~25k instructions per rebuild).
local function tally(L, date, d)
  local mk = string.sub(date, 1, 7)
  L.byDate[date] = (L.byDate[date] or 0) + d
  L.byMonth[mk] = (L.byMonth[mk] or 0) + d
  if L.byDate[date] == 0 then L.byDate[date] = nil end
  if L.byMonth[mk] == 0 then L.byMonth[mk] = nil end
end
local function addFlight(L, ts, date)
  local n = #L.ts + 1
  L.ts[n], L.date[n] = math.floor(tonumber(ts) or 0), date or ""   -- os.date refuses a float
  tally(L, L.date[n], 1)
end
local function removeFlight(L)
  local n = #L.ts
  if n > 0 then
    tally(L, L.date[n], -1)
    L.ts[n], L.date[n] = nil, nil
  end
end
core.addFlight, core.removeFlight = addFlight, removeFlight

-- One log row folded into L; returns L (an erase row starts a new one).
local function parseRow(L, line)
  if line ~= "" and string.sub(line, 1, 1) ~= "#" then
    local r = splitLine(line)
    local ts, date, kind, n, extra = tonumber(r[1]), r[2], r[3], tonumber(r[4]) or 0, r[5] or ""
    if kind == "e" then
      L = emptyLog()
      L.startDate = date
    elseif kind == "id" then
      L.startDate = L.startDate or date
    elseif kind == "b" then
      L.before = math.max(0, math.floor(n))
      L.beforeV1 = (extra == "v1")
    elseif kind == "f" then
      addFlight(L, ts, date)
      L.startDate = L.startDate or date
    elseif kind == "u" then
      removeFlight(L)
    end
  end
  return L
end

local function newestTs(L, from, to)
  for i = from, to do
    local t = L.ts[i]
    if t > 0 and (not L.lastTs or t > L.lastTs) then L.lastTs = t end
  end
end

local function parseLog(content)
  local L = emptyLog()
  for line in (content or ""):gmatch("[^\r\n]+") do L = parseRow(L, line) end
  L.lastTs = nil
  newestTs(L, 1, #L.ts)
  return L
end
local function queue(key, fields)
  S.pending[#S.pending + 1] = { key = key, fields = fields }
end

-- Writes the queued rows in order, once a second from service(). The first failure
-- ends the pass: a full card fails every row, at ~12 ms a try, so one try a second
-- is all it costs until there is space again.
local function flushPending()
  local kept, failed = {}, false
  for i = 1, #S.pending do
    local p = S.pending[i]
    if not failed and S.dir and appendLine(logPath(p.key), p.fields) then
      diag("saved_late", p.key .. " " .. p.fields[3])
    else
      failed = true
      kept[#kept + 1] = p
    end
  end
  S.pending = kept
end

local function writeRow(key, kind, n, extra, t)
  t = t or os.time()
  local fields = { tostring(t), today(t), kind, tostring(n), clean(extra or "") }
  if not (S.dir and appendLine(logPath(key), fields)) then
    queue(key, fields)
    diag("append_fail", key .. " " .. kind)
    return false
  end
  return true
end

-- The log loads in slices across wakeups (rule 4e; a 1,000-flight log was one wakeup
-- of ~117k instructions): 2 KB chunks, LOG_LINES rows a tick, then the newest flight
-- found LOG_SCAN entries a tick. A reload (the other app wrote) keeps the counts on
-- screen until the new ones are complete; a first load shows dashes until then.
-- S.job = { key, path, f, buf, pos, eof, bytes, last, st, L, scan }
local LOG_LINES, LOG_SCAN = 24, 400   -- 24 rows ~8k under the harness (4f: 40 were 13k counted every instruction)

local function closeJob()
  local job = S.job
  S.job = nil
  if job and job.f then pcall(function() job.f:close() end) end
end

local function jobFailed(err)
  closeJob()
  S.loaded, S.loadError = false, err
  return false
end

local function finishJob(job)
  S.job = nil
  local p, L = job.path, job.L
  S.needNl[p] = (job.bytes > 0 and job.last ~= "\n") or nil
  S.size[p] = job.bytes
  S.log = L
  -- Rows still waiting to be written belong to this model too.
  for i = 1, #S.pending do
    local pr = S.pending[i]
    if pr.key == S.key then
      local f = pr.fields
      if f[3] == "f" then
        addFlight(S.log, tonumber(f[1]), f[2])
        local t = tonumber(f[1]) or 0
        if t > (S.log.lastTs or 0) then S.log.lastTs = t end
      elseif f[3] == "u" then removeFlight(S.log) end
    end
  end
  S.log.startDate = S.log.startDate or (S.rec and S.rec.created) or today()
  S.loaded, S.loadError = true, nil
  S.version = S.version + 1
  if job.diag then diag(job.diag, job.detail) end
  return true
end

-- Next line of the file, or nil at its end. Only one chunk is held at a time.
local function nextLine(job)
  while true do
    local e = string.find(job.buf, "\n", job.pos, true)
    if e then
      local line = string.sub(job.buf, job.pos, e - 1)
      job.pos = e + 1
      return line
    end
    local rest = string.sub(job.buf, job.pos)
    if job.eof then
      job.buf, job.pos = "", 1
      if rest ~= "" then return rest end
      return nil
    end
    local chunk = job.f:read(2048)
    if not chunk or chunk == "" then
      job.eof = true
      chunk = ""
    else
      job.bytes = job.bytes + #chunk
      job.last = string.sub(chunk, -1)
      if #chunk < 2048 then job.eof = true end
    end
    job.buf, job.pos = rest .. chunk, 1
  end
end

-- One slice: true when the log is in, false when it failed, nil for more to do.
local function jobStep(job, lines)
  local L = job.L
  if not job.scan then
    for _ = 1, lines do
      local line = nextLine(job)
      if line == nil then
        if job.f then pcall(function() job.f:close() end) job.f = nil end
        local st = job.st
        if st and type(st.size) == "number" and st.size > 0 and job.bytes < st.size then
          return jobFailed("short read " .. job.bytes .. "/" .. st.size)
        end
        job.scan = 1
        L.lastTs = nil
        break
      end
      if string.find(line, "\r", 1, true) then
        for part in string.gmatch(line, "[^\r]+") do L = parseRow(L, part) end
      else
        L = parseRow(L, line)
      end
    end
    job.L = L
    if not job.scan then return nil end
  end
  local stop = math.min(#L.ts, job.scan + LOG_SCAN - 1)
  newestTs(L, job.scan, stop)
  job.scan = stop + 1
  if job.scan <= #L.ts then return nil end
  return finishJob(job)
end

local function stepJob(sync)
  local job = S.job
  if job and job.key ~= S.key then closeJob() return nil end   -- the model changed under it
  while job do
    local ok, res = pcall(jobStep, job, sync and 100000 or LOG_LINES)
    if not ok then return jobFailed("read failed") end
    if res ~= nil then return res end
    if not sync then return nil end
  end
  return nil
end

-- Starts reading this model's log; sync = all of it now (a flight about to be logged
-- must see the other app's rows first). Returns true/false when done, nil when not yet.
local function loadLog(sync)
  if not S.key then return false end
  closeJob()
  local p = logPath(S.key)
  local present, st = exists(p)
  local job = { key = S.key, path = p, buf = "", pos = 1, bytes = 0, L = emptyLog(), st = st }
  if present then
    local f = io.open(p, "r")
    if not f then return jobFailed("open failed") end
    job.f = f
  else
    job.eof = true                                  -- no log yet: an empty one
  end
  S.job = job
  return stepJob(sync)
end

-- Wingman on the same model writes to the same log. Once a second, and just before a
-- flight is logged, the log's size on the card is compared with what this app last
-- read or wrote; a difference means rows from the other app, so the log is read again
-- and both apps show the same counts (S-25, S-26). Without os.stat nothing is compared.
local function syncLog(sync)
  if not (os.stat and S.key and S.loaded and S.dir) then return false end
  local p = logPath(S.key)
  local known = S.size[p]
  if not known then return false end
  local _, st = exists(p)
  if not (st and type(st.size) == "number") or st.size == known then return false end
  if S.job and not sync then return false end       -- a reload is already under way
  local res
  if S.job then res = stepJob(true) else
    res = loadLog(sync)
    if S.job then S.job.diag, S.job.detail = "log_sync", S.key .. " " .. known .. "->" .. st.size end
  end
  if res == nil then return false end             -- reloading in slices; the counts stay meanwhile
  if res then
    diag("log_sync", S.key .. " " .. known .. "->" .. st.size)
    return true
  end
  return false
end
core.syncLog = syncLog

-- ---------------------------------------------------------------- binding

local function newRecord(path, name, rxid)
  mergeIndex()
  local rec = { key = nextKey(), file = path, rxid = rxid, name = name, created = today(), v1 = "" }
  local prefill = nil
  if not v1Claimed(name) then
    prefill = core.v1Total(name)
    if prefill then rec.v1 = name end
  end
  S.index[#S.index + 1] = rec
  if not writeIndex() then
    table.remove(S.index)
    return nil, "index write failed"
  end
  writeRow(rec.key, "id", 0, name .. " | " .. path)
  if prefill then
    writeRow(rec.key, "b", prefill, "v1")
    S.note = { text = "Pre-filled " .. prefill .. " from v1 - check in Settings", at = os.time(), sec = 15 }
  end
  S.name = name
  diag("new_model", rec.key .. " " .. name .. " " .. path .. (prefill and (" v1=" .. prefill) or ""))
  return rec
end

local function updateRecord(rec, path, name, rxid, why)
  local changed = rec.file ~= path or rec.name ~= name or rec.rxid ~= rxid
  if not changed then return true end
  local old = { rec.file, rec.name, rec.rxid }
  rec.file, rec.name, rec.rxid = path, name, rxid
  mergeIndex()
  if not writeIndex() then
    rec.file, rec.name, rec.rxid = old[1], old[2], old[3]
    return false
  end
  writeRow(rec.key, "id", 0, name .. " | " .. path)
  diag(why, rec.key .. " " .. old[2] .. " -> " .. name .. " " .. old[1] .. " -> " .. path)
  return true
end

-- Wingman 3.1.0 rewrites models.csv from its own copy and can drop a record this app
-- added (PM, 2026-12-21). A log on the card that no record names, whose id rows name
-- this model's file, is this model's: it gets its record back instead of a new key,
-- so no count is lost. Runs only when the model has no record.
local function recoverRecord(path, name, rxid)
  local maxN = 0
  for i = 1, #S.index do
    local n = tonumber(string.match(S.index[i].key, "^M(%d+)$") or "")
    if n and n > maxN then maxN = n end
  end
  local want = clean(path)
  for n = 1, maxN + 100 do
    local key = "M" .. n
    if not findBy("key", key) then
      if not exists(logPath(key)) then
        if n > maxN then return nil end
      else
        local content = readFile(logPath(key))
        local file, created, v1 = nil, nil, ""
        for line in (content or ""):gmatch("[^\r\n]+") do
          local r = splitLine(line)
          if r[3] == "id" then
            created = created or r[2]
            file = string.match(r[5] or "", "^.* | (.*)$") or file
          elseif r[3] == "b" and r[5] == "v1" then
            v1 = name
          end
        end
        if file == want then
          local rec = { key = key, file = path, rxid = rxid, name = name, created = created or today(), v1 = v1 }
          S.index[#S.index + 1] = rec
          if not writeIndex() then table.remove(S.index) return nil end
          diag("recovered", key .. " " .. name .. " " .. path)
          return rec
        end
      end
    end
  end
  return nil
end

local function isOrphan(rec)
  if not S.modelsDir then return false end
  return not exists(S.modelsDir .. rec.file)
end

-- Picks the record for the loaded model. Known file -> that record. A new
-- file whose old record's file vanished and whose NAME matches -> the same
-- model under a new file name (restore, re-save). Otherwise a new model:
-- that covers clones, whose original file still exists. A rename done on
-- the radio is caught live by core.checkModel instead, because the widget
-- is running while the name is edited.
local function bind()
  local path, name, rxid = modelPath(), modelName(), modelRxid()
  if not path then return false, "no model path" end
  if not S.index and not loadIndex() then return false, "index: " .. tostring(S.indexError) end
  if S.modelsDir == false then S.modelsDir = resolveModelsDir(path) end

  local rec = findBy("file", path)
  if not rec then
    -- the other app may have filed this model a moment ago (both start on a new model)
    mergeIndex()
    rec = findBy("file", path)
  end
  if rec then
    updateRecord(rec, path, name, rxid, "updated")
  else
    local adopt = nil
    for i = 1, #S.index do
      local r = S.index[i]
      if r.name == name and isOrphan(r) then
        if adopt then adopt = nil break end   -- ambiguous: never guess
        adopt = r
      end
    end
    if adopt then
      rec = adopt
      updateRecord(rec, path, name, rxid, "refiled")
    else
      rec = recoverRecord(path, name, rxid)
    end
    if not rec and core.yieldNewModel and core.yieldNewModel() then
      -- a new model while Wingman 3.x is installed: Wingman files it at once from its own
      -- copy of models.csv, so this app waits a few seconds and then takes that record
      -- instead of adding one Wingman would not see (one model, two logs)
      local now = os.time()
      S.newWaitAt = S.newWaitAt or now
      if now < S.newWaitAt then S.newWaitAt = now end
      if now - S.newWaitAt < NEW_WAIT_SEC then return false, nil end
    end
    if not rec then
      local err
      rec, err = newRecord(path, name, rxid)
      if not rec then return false, err end
    end
  end
  S.key, S.rec, S.path, S.name = rec.key, rec, path, name
  S.loaded, S.log, S.newWaitAt = false, nil, nil
  loadLog()
  return true
end

-- Called every wakeup: cheap string compares, file checks only on change.
function core.checkModel()
  if not S.key then return end
  local t = os.time()
  if S.modelCheckedAt == t then return end     -- two model.* calls a second are plenty
  S.modelCheckedAt = t
  local path = modelPath()
  if not path then return end
  local name = modelName()
  if path == S.path then
    S.pathSeenAt = nil
    if name ~= S.name then
      updateRecord(S.rec, path, name, modelRxid(), "renamed")
      S.name = name
    end
    return
  end
  -- The loaded model's file name changed. Same session, same widget: if the
  -- file we were bound to is gone, the model was renamed (Ethos renames the
  -- file with the model). If it still exists, another model was loaded.
  local oldFile = S.path
  local now = os.time()
  if S.modelsDir == nil or S.modelsDir == false then S.modelsDir = resolveModelsDir(path) end
  if S.modelsDir and not exists(S.modelsDir .. oldFile) and not findBy("file", path) then
    updateRecord(S.rec, path, name, modelRxid(), "renamed")
    S.cfgByModel[path] = S.cfgByModel[path] or S.cfgByModel[oldFile]
    if core.onPathChanged then pcall(core.onPathChanged, oldFile, path) end
    S.path, S.name, S.pathSeenAt = path, name, nil
    return
  end
  -- The old file may still be on its way out: give it a moment before
  -- deciding that a different model was loaded.
  if S.modelsDir and not findBy("file", path) then
    S.pathSeenAt = S.pathSeenAt or now
    if now < S.pathSeenAt then S.pathSeenAt = now end      -- clock set back mid-settle
    if now - S.pathSeenAt < SETTLE_SEC then return end
  end
  S.pathSeenAt = nil
  closeJob()
  S.key, S.rec, S.path, S.name, S.loaded, S.log = nil, nil, nil, nil, false, nil
  S.retryAt, S.lastLoggedAt, S.just = 0, nil, nil
  S.counter = newCounter()
  S.version = S.version + 1
  local ok, err = bind()
  if not ok then S.loadError = err end
  diag("model", (S.name or "?") .. " " .. path)
end

-- ---------------------------------------------------------------- lifecycle

function core.init()
  if S.bootAt then return end
  S.bootAt = os.time()
  S.dir = resolveDataDir()
  if not S.dir then S.loadError = "no data folder" return end
  local ok, err = bind()
  if not ok then S.loadError = err end
end

-- Retries whatever failed (folder, index, log, unsaved rows) once a second.
function core.service()
  if S.job then stepJob(false) end                  -- a log load in progress: one slice per wakeup
  local now = os.time()
  if now < S.retryAt and now > S.retryAt - RETRY_SEC - 5 then return end   -- a clock set back runs now
  S.retryAt = now + RETRY_SEC
  if not S.dir then
    S.dir = resolveDataDir()
    if not S.dir then return end
  end
  if #S.pending > 0 then flushPending() end
  if not S.key then
    local ok, err = bind()
    if not ok then S.loadError = err end
  elseif not S.loaded then
    if not S.job then
      local res = loadLog()
      if res then diag("load_retry_ok", S.key)
      elseif S.job then S.job.diag, S.job.detail = "load_retry_ok", S.key end
    end
  else
    syncLog()
  end
  if S.bootAt and now < S.bootAt then S.bootAt = now end
  -- 4.0: after the sliced log load ends (QA, 1,000 flights: the row said err=nil mid-load)
  if not S.bootRowDone and now - S.bootAt >= 1 and not S.job then
    S.bootRowDone = diag("boot", "v" .. core.VERSION .. " " .. tostring(S.key) .. " "
      .. (S.loaded and ("life=" .. core.lifetime()) or ("err=" .. tostring(S.loadError)))
      .. " mdir=" .. tostring(S.modelsDir))
  end
end

-- ---------------------------------------------------------------- totals

function core.ready() return S.loaded and S.log ~= nil end
function core.error() return (not S.loaded) and S.loadError or nil end

function core.lifetime()
  if not core.ready() then return nil end
  return S.log.before + #S.log.ts
end

-- Everything the screens need, computed once per call.
local function refreshView(v, now)
  v.just = (S.just and math.abs(now - S.just.at) < JUST_SEC) and S.just.n or nil
  v.note = (S.note and math.abs(now - S.note.at) < S.note.sec) and S.note.text or nil
  v.pending = #S.pending
  v.error = core.error()
  return v
end

function core.view(now)
  now = now or os.time()
  local d = today(now)
  local v = S.viewCache
  if not (v and S.viewDay == d and S.viewVersion == S.version and S.viewReady == core.ready()) then
    v = core.computeView(now)
    S.viewCache, S.viewDay, S.viewVersion, S.viewReady = v, d, S.version, core.ready()
  end
  return refreshView(v, now)
end

-- For paint: never computes. Wakeup keeps the cache fresh; until the first wakeup
-- a paint gets a not-ready view and shows "Loading...".
function core.cachedView(now)
  if S.viewCache then return refreshView(S.viewCache, now or os.time()) end
  return { ready = false, error = core.error(), name = S.name or modelName(), pending = #S.pending }
end

function core.computeView(now)
  local v = { ready = core.ready(), error = core.error(), name = S.name or modelName(),
              pending = #S.pending }
  if not v.ready then return v end
  local d = today(now)
  local ym, yr = ymOf(d), string.sub(d, 1, 4)
  local L = S.log
  v.before = L.before
  v.beforeV1 = L.beforeV1
  v.logged = #L.ts
  v.lifetime = L.before + #L.ts
  -- One pass over the flight list for every count (the view is built in wakeup,
  -- see main.lua; before 2026-11-23 it ran 15 passes inside the first paint of
  -- each second and would have hit the 1.6 paint budget at ~50 logged flights).
  -- 4.0: from the counts addFlight/removeFlight keep, a pass over the months only.
  local byMonth, nToday, nYear = L.byMonth, L.byDate[d] or 0, 0
  for mk, n in pairs(byMonth) do
    if string.sub(mk, 1, 4) == yr then nYear = nYear + n end
  end
  v.today, v.month, v.year = nToday, byMonth[ym] or 0, nYear
  v.lastTs = L.lastTs
  v.startDate = L.startDate
  -- Year tile: "Since 9/26" while the current year began before logging did.
  local sd = L.startDate or d
  if #sd >= 10 and string.sub(sd, 1, 4) == yr and string.sub(sd, 6) ~= "01-01" then
    v.yearLabel = "Since " .. tonumber(string.sub(sd, 6, 7)) .. "/" .. tonumber(string.sub(sd, 9, 10))
  else
    v.yearLabel = yr
  end
  v.monthLabel = os.date("%b", now)
  -- Last 12 months, oldest first; months before logging began are nil.
  local y, m = tonumber(string.sub(d, 1, 4)), tonumber(string.sub(d, 6, 7))
  local startYm = ymOf(sd)
  local months = {}
  for back = 11, 0, -1 do
    local yy, mm = y, m - back
    while mm < 1 do mm = mm + 12; yy = yy - 1 end
    local key = string.format("%04d-%02d", yy, mm)
    months[#months + 1] = { ym = key, month = mm, year = yy,
                            n = (key >= startYm) and (byMonth[key] or 0) or nil }
  end
  v.months = months
  local total, shown = 0, 0
  for _, mo in ipairs(months) do if mo.n then total = total + mo.n; shown = shown + 1 end end
  v.avg = shown > 0 and total / shown or 0
  v.just = (S.just and math.abs(now - S.just.at) < JUST_SEC) and S.just.n or nil
  v.note = (S.note and math.abs(now - S.note.at) < S.note.sec) and S.note.text or nil
  return v
end

-- ---------------------------------------------------------------- settings

-- The counting settings belong to the MODEL: every Flight Counter 2 widget on
-- it shows and edits the same trigger, delay, one-per-cycle and border.
-- Ethos saves settings per widget (read/write), and a switch choice only
-- survives a reboot that way, so: every widget edits one shared table, the
-- widget whose settings page closes saves it with a timestamp, and at power-
-- up the newest saved copy wins. A widget that was never configured (no
-- switch, no timestamp) is ignored. Kept in memory per model file name.
S.cfgByModel = {}

local function defaultCfg()
  return { switch = nil, delay = 0, onePerCycle = true, border = false, at = nil, adoptedAt = nil }
end

function core.cfg()
  local k = S.path or modelPath() or "?"
  local c = S.cfgByModel[k]
  if not c and k ~= "?" and S.cfgByModel["?"] then     -- a copy read before the model path was known is ours
    c = S.cfgByModel["?"]; S.cfgByModel["?"] = nil; S.cfgByModel[k] = c
  end
  if not c then c = defaultCfg(); S.cfgByModel[k] = c end
  return c
end

-- stored = one widget's saved values (read() callback: that widget belongs to
-- the model being loaded, so the live model file name is the key).
-- A stored or picked value is a switch only if it is one (userdata, or a table in the
-- harness): Ethos 26.2.1 gives back a boolean from storage.read for an empty slot.
local function asSrc(v)
  local t = type(v)
  return (t == "userdata" or t == "table") and v or nil
end
core.asSrc = asSrc

function core.adoptCfg(stored)
  if stored.switch == nil and stored.at == nil then return false end
  local k = modelPath() or "?"
  local cur = S.cfgByModel[k]
  local at = tonumber(stored.at) or 0
  if cur and cur.adoptedAt ~= nil and at <= cur.adoptedAt then return false end
  S.cfgByModel[k] = {
    switch = asSrc(stored.switch),
    delay = tonumber(stored.delay) or 0,
    onePerCycle = stored.onePerCycle ~= false,
    border = stored.border == true,
    at = stored.at, adoptedAt = at,
  }
  return true
end

-- Called when a settings page closes: this copy is now the newest.
function core.stampCfg(now)
  local c = core.cfg()
  c.at = now or os.time()
  c.adoptedAt = c.at
  return c
end

-- ---------------------------------------------------------------- counting

-- Each widget's wakeup calls core.poll(); repeating it is harmless.
S.counter = newCounter()
function core.counter() return S.counter end

local function logFlight(now)
  if not S.key then return false end
  if S.lastLoggedAt and math.abs(now - S.lastLoggedAt) < DEDUPE_SEC then return true end
  -- the same activation counted by the other app (Wingman on this model): adopt its row.
  -- A load still under way is finished first, so the row is judged against the whole log.
  if S.job then stepJob(true) end
  syncLog(true)
  local lt = S.log and S.log.lastTs
  if lt and math.abs(now - lt) < DEDUPE_SEC then
    S.lastLoggedAt = now
    S.countedThisPower[S.key] = true
    S.just = { n = S.log.before + #S.log.ts, at = now }
    S.version = S.version + 1
    diag("dedupe_app", S.key .. " " .. tostring(lt))
    return true
  end
  writeRow(S.key, "f", 1, "", now)
  S.lastLoggedAt = now
  S.countedThisPower[S.key] = true
  if S.log then
    addFlight(S.log, now, today(now))
    S.log.lastTs = now
  end
  S.just = { n = S.log and (S.log.before + #S.log.ts) or nil, at = now }
  S.version = S.version + 1
  return true
end

-- States for the screen: "noswitch", "idle", "counting" (with progress 0..1
-- and seconds left), "counted" (this power-up, with one-per-cycle on).
-- The switch must be seen OFF once after power-up before it can count, so a
-- switch left on at power-up never logs a flight.
function core.poll(now)
  now = now or os.time()
  local cfg, c = core.cfg(), S.counter
  local sw = asSrc(cfg.switch)
  if not sw then c.state = "noswitch" return c end
  local ok, active = pcall(sw.state, sw)
  active = ok and active == true
  -- core.oneAlways: an app without the "one count per power cycle" setting (Wingman 4.6.0)
  -- always waits after a count, until core.cycleOver() or the next power-up
  local one = core.oneAlways or cfg.onePerCycle
  local done = one and S.key and S.countedThisPower[S.key]
  if not active then
    c.seenOff, c.startAt, c.latched = true, nil, false
  elseif c.seenOff and not c.latched then
    if done then
      c.startAt = nil
      -- on while no count is allowed: it has to go off again once one is (else landing with the
      -- switch still on counted the flight twice when the ignition went off: tester, 4.6.0)
      if core.oneAlways then c.latched = true end
    else
      c.startAt = c.startAt or now
      if now < c.startAt then c.startAt = now end          -- clock set back mid-delay: restart it
      if now - c.startAt >= (cfg.delay or 0) then
        if logFlight(now) then c.latched, c.startAt = true, nil end
      end
    end
  end
  if one and S.key and S.countedThisPower[S.key] then
    c.state = "counted"
  elseif c.startAt and (cfg.delay or 0) > 0 then
    c.state = "counting"
    c.left = math.max(0, (cfg.delay or 0) - (now - c.startAt))
    c.progress = math.min(1, (now - c.startAt) / cfg.delay)
  else
    c.state = "idle"
  end
  return c
end

-- ---------------------------------------------------------------- settings actions

-- The counted flight is over (Wingman: the ignition is off): the next one may count, once
-- the switch has been off again (S.counter.latched holds it until then).
function core.cycleOver()
  if S.key then S.countedThisPower[S.key] = nil end
end

function core.setBefore(n)
  n = math.max(0, math.floor(tonumber(n) or 0))
  if not core.ready() or n == S.log.before then return false end
  closeJob()                                       -- a reload under way restarts after this row (syncLog)
  writeRow(S.key, "b", n, "")
  S.log.before, S.log.beforeV1 = n, false
  S.version = S.version + 1
  diag("before", S.key .. " " .. n)
  return true
end

function core.lastFlight()
  if not core.ready() then return nil end
  local n = #S.log.ts
  if n == 0 then return nil end
  return { ts = S.log.ts[n], date = S.log.date[n] }
end

-- The flight number (lifetime count) of the flight logged at ts, or nil. `from`: where to start
-- looking back from, the second result of the call before (several flights, newest first).
function core.flightNumberAt(ts, from)
  if not core.ready() or not ts then return nil end
  local L = S.log
  for i = math.min(from or #L.ts, #L.ts), 1, -1 do
    if L.ts[i] <= ts then return L.before + i, i end
  end
  return nil, 0
end

function core.undo()
  local last = core.lastFlight()
  if not last then return false end
  closeJob()                                       -- a reload under way restarts after this row (syncLog)
  writeRow(S.key, "u", -1, last.date or "")
  removeFlight(S.log)
  local nl = core.lastFlight()
  S.log.lastTs = nl and nl.ts or nil
  S.version = S.version + 1
  diag("undo", S.key .. " " .. tostring(last.ts))
  return true
end

function core.erase()
  if not core.ready() then return false end
  closeJob()                                       -- a reload under way restarts after this row (syncLog)
  writeRow(S.key, "e", 0, "")
  S.log = emptyLog()
  S.log.startDate = today()
  S.countedThisPower[S.key] = nil
  S.lastLoggedAt = nil
  S.version = S.version + 1
  diag("erase", S.key)
  return true
end

M.core = core
M.diag = core.diag
end
