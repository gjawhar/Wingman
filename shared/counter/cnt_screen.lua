-- Flight Counter 2 layouts. One paint per slot size, all reading core.view().
-- Sizes measured on the X20RS 1.6.7 simulator: full page 784x294, full width
-- half height 784x132, half page 388x132. Smaller cells get the compact
-- layouts.

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Flight Count 4.0.0.
return function(M)

local core, draw = M.core, M.draw
local screen = {}
-- M.hooks (N3, 4.0): what an app adds to the counter's screens, all optional and each
-- pcall'd: status() -> kind, text, short; mark() -> { text, colour };
-- headerButton(xr, y, p, focused) -> rect; panel(widget, x, y, w, h, p, lite) -> rect.
-- No hooks = the plain counter (Flight Count).
-- screen.words: an app's own wording for the status line (Wingman 4.6.0), all optional.
screen.words = {}

local function shortDate(date)            -- "2026-09-26" -> "9/26/26"
  if not date or #date < 10 then return "" end
  return tonumber(date:sub(6, 7)) .. "/" .. tonumber(date:sub(9, 10)) .. "/" .. date:sub(3, 4)
end
screen.shortDate = shortDate

function screen.clockText(ts)
  ts = math.floor(tonumber(ts) or 0)        -- a float would kill the paint
  local h = tonumber(os.date("%H", ts))
  local m = os.date("%M", ts)
  local suffix = h >= 12 and "PM" or "AM"
  h = h % 12
  if h == 0 then h = 12 end
  return h .. ":" .. m .. " " .. suffix
end

local function lastFlightText(v, now)
  if not v.lastTs then return "No flights logged yet" end
  local d = os.date("%Y-%m-%d", math.floor(v.lastTs))
  if d == os.date("%Y-%m-%d", now) then return "Last flight today " .. screen.clockText(v.lastTs) end
  return "Last flight " .. shortDate(d) .. " " .. screen.clockText(v.lastTs)
end
screen.lastFlightText = lastFlightText

local function switchName(cfg)
  if not cfg.switch then return nil end
  local ok, n = pcall(function() return cfg.switch:name() end)
  if ok and type(n) == "string" and n ~= "" then return n end
  return "switch"
end

-- The one message the bottom line shows, most important first.
-- Returns kind, text, extra (progress for "counting").
function screen.status(v, inst, cfg)
  -- the third value, when a string, is the short form (a narrow line, Wingman's mini counter);
  -- 4.0 short forms: copy H30 (tile only; the status line keeps the long forms)
  local W = screen.words
  if v.error then return "bad", "Can't read flight log - retrying", "Can't read log" end
  if not v.ready then return "sub", "Loading...", "Loading..." end
  if inst.state == "noswitch" then return "warn", W.noSwitch or "No trigger switch - set one in widget settings", W.noSwitchShort or "No trigger" end
  if inst.state == "counting" then return "counting", "Counting " .. (inst.left or 0) .. " s", inst.progress end
  if v.just then return "just", "Flight " .. v.just .. " logged", "Flight logged" end
  if v.note then return "note", v.note end
  if v.pending and v.pending > 0 then
    return "warn", v.pending .. (v.pending == 1 and " flight" or " flights") .. " not saved yet - retrying",
      v.pending .. " not saved"                     -- copy H31 short form (tile only)
  end
  local hk = M.hooks
  if hk and hk.status then
    local okw, kind, text, short = pcall(hk.status)
    if okw and kind then return kind, text, short end
  end
  if inst.state == "counted" then return "sub", W.counted or "Counted - power-cycle to count again", "Counted" end
  local sw = switchName(cfg) or "?"
  local tr = W.trigger or "Trigger"
  return "idle", tr .. " " .. sw .. " - " .. (cfg.delay or 0) .. " s delay", tr .. " " .. sw
end

-- Today is the hero: accent once there is something to celebrate.
function screen.todayColor(v, p)
  if not v.ready then return p.sub end
  return (v.today or 0) > 0 and p.acc or p.text
end

-- ---------------------------------------------------------------- entry

function screen.layout(w, h)
  if w >= 600 and h >= 220 then return "full" end
  if w >= 600 then return "wide" end
  if w >= 300 and h >= 100 then return "half" end
  if w >= 170 and h >= 70 then return "small" end
  return "tiny"
end

function screen.paint(w, h, inst, cfg, now, widget)
  now = now or os.time()
  draw.begin()
  local p = draw.palette()
  local v = core.cachedView(now)       -- built in wakeup; a paint never walks the log
  draw.rect(0, 0, w, h, p.bg)
  -- the counter's own pages are in cnt_paint.lua since Wingman 4.4.0 (memory, 4f): Wingman
  -- shows them only when its own files didn't load, so they are read at that moment
  if not screen.PAINT and not (M.need and M.need("cnt_paint.lua")) then error("cnt_paint.lua did not load") end
  screen.PAINT[screen.layout(w, h)](w, h, v, inst, cfg, p, now, widget)
  if cfg.border then
    lcd.color(p.grid)
    lcd.drawRectangle(0, 0, w, h)
  end
end

M.screen = screen
end
