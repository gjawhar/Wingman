-- Flight Count -- main.lua, assembled by tools/build.py from template/main.lua.in.
-- Do not edit the copy in dist/: change the template and rebuild.
--
-- Every family app ships this same file; only the four constants below differ.
-- Rules it keeps (BEST_PRACTICES 3, 4b; proposed 12a, 12b):
--  * Nothing loads at power-up. Ethos runs every installed main.lua on every
--    model, so modules load on the first create, read or configure.
--  * A folder is accepted only if its app.lua names this app's id, so a sibling
--    family app (same shared files) or another app's core.lua is never used.
--  * No require and no globals: two apps in one Lua state would share
--    package.loaded. Each app keeps its modules in its own table M.
--  * Every callback is pcall'd; a failure is painted as text and kept for diag.

local APP_ID = "flightcount"
local KEY    = "flcnt40"
local NAME   = "Flight Count"
local FOLDER = "FlightCount4"

local DIRS = { "/scripts/" .. FOLDER .. "/", "SCRIPTS:/" .. FOLDER .. "/", "" }
local RETRY_SEC = 5

local M = nil                    -- the app's private module table, nil until loaded
local loadError, loadTriedAt = nil, nil
local lastError = nil

-- Load one module file from the accepted folder: it returns a function that
-- receives M and adds itself to it.
local function loadInto(base, file, mods)
  local f, e = loadfile(base .. file)
  if not f then error(file .. ": " .. tostring(e)) end
  local init = f()
  if type(init) ~= "function" then error(file .. " does not return a module function") end
  init(mods)
end

local function loadModules()
  if M then return true end
  local now = os.time()
  if loadTriedAt and now >= loadTriedAt and now - loadTriedAt < RETRY_SEC then return false end
  loadTriedAt = now
  local ok, err = pcall(function()
    local base, app, firstErr
    for _, d in ipairs(DIRS) do
      local f, e = loadfile(d .. "app.lua")
      if f then
        local okA, a = pcall(f)
        if okA and type(a) == "table" and a.id == APP_ID then base, app = d, a break end
        e = okA and ("not this app's app.lua in '" .. d .. "'") or a
        firstErr = e                               -- a file that exists says more
      else
        firstErr = firstErr or e
      end
    end
    if not app then error(firstErr or "app.lua not found") end
    local mods = { app = app, base = base }
    -- Lazy modules load on first use: M.need("wm_detail.lua").
    mods.need = function(file)
      local key = string.gsub(file, "%.lua$", "")
      if mods.loaded and mods.loaded[key] then return true end
      local okN, errN = pcall(loadInto, base, file, mods)
      if not okN then lastError = "load " .. file .. ": " .. tostring(errN) return false end
      mods.loaded = mods.loaded or {}
      mods.loaded[key] = true
      return true
    end
    for _, file in ipairs(app.core or {}) do loadInto(base, file, mods) end
    if type(mods.widget) ~= "table" then error("no module provided the widget callbacks") end
    M = mods
  end)
  if not ok then loadError = tostring(err) return false end
  loadError = nil
  return true
end

-- A fault is kept for the error line and, once per distinct message, handed to the
-- app's diag (BEST_PRACTICES 3: log the text, not just the fact).
local loggedError = nil
local function failText(where, err)
  lastError = where .. ": " .. tostring(err)
  if lastError ~= loggedError and M and M.diag then
    loggedError = lastError
    pcall(M.diag, "err", string.sub(lastError, 1, 120))
  end
end

local function call(name, ...)
  local fn = M and M.widget[name]
  if not fn then return nil end
  local ok, res = pcall(fn, ...)
  if not ok then failText(name, res) return nil end
  return res
end

-- The widget table is made here and only ever filled by the app: its create hook
-- fills the table it is given (the return value is ignored), so a create that runs
-- late, after a failed first load, fills the same table Ethos already holds.
local function create()
  local widget = {}
  if loadModules() then call("create", widget) end
  return widget
end

-- Ethos can call a callback with no widget after "reload scripts" (proposed 3b).
local function wakeup(widget)
  if widget == nil then return end
  if not M then
    if loadModules() then call("create", widget) end   -- a failed first load self-heals
    return
  end
  call("wakeup", widget)
end

local function paint(widget)
  if widget == nil then return end
  if not M then
    lcd.color(lcd.RGB(255, 93, 93))
    lcd.drawText(4, 4, NAME .. " failed to load:")
    lcd.drawText(4, 22, string.sub(loadError or "loading", 1, 60))
    return
  end
  call("paint", widget)
  if lastError then
    local _, h = lcd.getWindowSize()
    lcd.color(lcd.RGB(255, 93, 93))
    pcall(lcd.font, FONT_XS)
    lcd.drawText(4, h - 16, string.sub(NAME .. " error " .. lastError, 1, 120))
  end
end

local function event(widget, category, value, x, y)
  if widget == nil or not M then return false end
  return call("event", widget, category, value, x, y) == true
end

local function configure(widget)
  if widget == nil or not loadModules() then return end
  call("configure", widget)
end

local function read(widget)
  if widget == nil or not loadModules() then return end
  call("read", widget)
end

local function write(widget)
  if widget == nil or not M then return end
  call("write", widget)
end

local function init()
  system.registerWidget({
    key = KEY, name = NAME,
    create = create, wakeup = wakeup, paint = paint, event = event,
    configure = configure, read = read, write = write,
    persistent = true, title = false,
  })
end

-- Harness only: reading `M` loads the modules as a create would; `lastError`
-- and `loadError` report what went wrong. Ethos reads only `init`.
return setmetatable({ init = init }, { __index = function(_, k)
  if k == "M" then loadModules() return M end
  if k == "lastError" then return lastError end
  if k == "loadError" then return loadError end
  return nil
end })
