-- wm_small.lua: Wingman in the smaller slots (W-21): the latest flight's result and the
-- mini counter. Moved out of wm_screens in 4.2.0 (memory, 4f): loaded by the first wakeup of
-- a widget in a smaller slot (wm_widget) and kept; a full-page widget never loads it.

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core, draw, wm = M.core, M.draw, M.wm
local scr = M.wms
local colour, square, shortLabel, shortWord = scr.colour, scr.square, scr.shortLabel, scr.shortWord
local resultSquare = scr.resultSquare

local function durText(sec)
  sec = math.floor((sec or 0) + 0.5)
  if sec < 60 then return sec .. " s" end
  if sec >= 3600 then return math.floor(sec / 3600) .. " h " .. math.floor(sec % 3600 / 60) .. " min" end
  return math.floor(sec / 60) .. " min " .. (sec % 60) .. " s"
end

-- "Landed 4:31 PM" and "6 min 37 s" (Gihad, 2026-12-14: "4:31 PM - 6:37" read as two clock
-- times). Another day puts the date on the second line.
local function whenLines(rep, now)
  local ts = rep.ts and math.floor(rep.ts) or nil
  if not ts then return "", durText(rep.dur) end
  local d = os.date("%Y-%m-%d", ts)
  local dur = durText(rep.dur)
  if d ~= os.date("%Y-%m-%d", now) then
    dur = tonumber(string.sub(d, 6, 7)) .. "/" .. tonumber(string.sub(d, 9, 10)) .. ", " .. dur
  end
  return "Landed " .. (scr.screen and scr.screen.clockText(ts) or ""), dur
end

local S = {}

-- The flagged rows of a report, red first (built once per report, never per paint).
local flaggedFor, flaggedList = nil, nil
local function flaggedRows(rep)
  if flaggedFor == rep then return flaggedList end
  local reds, yellows = {}, {}
  for _, r in ipairs(rep.rows) do
    if r.colour == "red" then reds[#reds + 1] = r elseif r.colour == "yellow" then yellows[#yellows + 1] = r end
  end
  for _, r in ipairs(yellows) do reds[#reds + 1] = r end
  flaggedFor, flaggedList = rep, reds
  return reds
end

local function statusColour(kind, p)
  if kind == "counting" or kind == "warn" then return p.warn end
  if kind == "just" then return p.acc end
  if kind == "bad" then return p.bad end
  return p.sub
end

-- Today | Lifetime side by side: the mini counter of the smaller slots.
local function miniCounts(x, y, w, v, f, p)
  local half = math.floor(w / 2)
  local sc = scr.screen
  draw.label(x, y, "Today", p)
  draw.label(x + half, y, "Lifetime", p)
  draw.number(x, y + 16, v.ready and v.today or nil, { f, "b" }, half - 8, sc and sc.todayColor(v, p) or p.text)
  draw.number(x + half, y + 16, v.ready and v.lifetime or nil, { f, "b" }, w - half, p.text)
end

local function counterStatus(v)
  local sc = scr.screen
  if not sc then return nil end
  local ok, kind, text, extra = pcall(sc.status, v, core.counter(), core.cfg())
  if not ok then return nil end
  return kind, (type(extra) == "string" and extra) or text or "", extra
end

-- 784x132 and 388x132: the latest flight's result first, then the mini counter (3.1.0
-- showed only the counter here); smaller cells: Today and Lifetime only.
function S.paint(widget, w, h)
  draw.begin()
  local p = draw.palette()
  draw.rect(0, 0, w, h, p.bg)
  local now = os.time()
  local v = core.cachedView(now)
  local kind, line, extra = counterStatus(v)
  local layoutName = scr.screen and scr.screen.layout(w, h) or "small"
  local rep = wm.report()
  if layoutName == "wide" or layoutName == "half" then
    local number = rep and rep.number
    local result = rep and rep.result or "Loading..."
    local sq = rep and resultSquare(rep, p) or nil
    local l1, l2 = "", ""
    if rep and rep.empty then l1, l2 = rep.landed, rep.learning elseif rep then l1, l2 = whenLines(rep, now) end
    local fl = rep and flaggedRows(rep) or {}
    if layoutName == "wide" then
      draw.round(8, 8, 300, h - 16, 8, p.tile)
      draw.text(20, 16, "Flight " .. (number and tostring(number) or "--"), p.sub, "xs")
      if sq then square(20, 46, sq) draw.text(37, 40, result, p.text, "b", 260)
      else draw.text(20, 40, result, p.sub, "b", 276) end
      local c1 = p.text
      if l1 == "" then l1, l2, c1 = l2, "", p.sub end
      draw.text(20, 76, l1, c1, "s", 276)
      draw.text(20, 96, l2, p.sub, "s", 276)
      local x, y = 324, 12
      if #fl == 0 and rep then
        local msg = (rep.empty and "Readings show after a flight") or (#rep.rows == 0 and "Pick them in settings")   -- copy H34 small slots
          or "All clear"                                -- copy H35
        draw.text(x, y + 4, msg, p.sub, "s", w - 184 - x - 8)
      end
      for i = 1, math.min(3, #fl) do
        local r, yy = fl[i], y + (i - 1) * 36
        square(x, yy + 7, colour(p, r.colour))
        draw.text(x + 17, yy, shortLabel(r.label), p.text, "sb", 150)
        draw.text(x + 172, yy, shortWord(r.word), p.text, "sb", 100)
        draw.text(x + 17, yy + 18, r.value .. ", usual " .. wm.fmtRange(r.key, r.range, " to "), p.sub, "xs", 250)   -- copy H36
      end
      draw.rect(w - 184, 10, 1, h - 20, p.grid)
      miniCounts(w - 170, 12, 160, v, "lb", p)
      if line then draw.text(w - 170, h - 30, line, statusColour(kind, p), "xs", 160) end
      if kind == "counting" then draw.bar(w - 170, h - 10, 160, 4, extra, p.warn, p.tile) end
    else
      local tall = h >= 200                       -- X18 standard slot, about 472x260 (design, 21 Dec)
      local div = tall and (w - 150) or 238
      draw.text(10, 4, "Flight " .. (number and tostring(number) or "--"), p.sub, "xs")
      if sq then square(10, 30, sq) draw.text(27, 24, result, p.text, "b", div - 38)
      else draw.text(10, 24, result, p.sub, "b", div - 28) end
      if tall then
        -- the flagged readings under the result, as many as fit, as in the 784x132 layout
        local y, room = 60, h - 40
        for i = 1, #fl do
          if y + 36 > room then break end
          local r = fl[i]
          square(10, y + 7, colour(p, r.colour))
          draw.text(27, y, shortLabel(r.label), p.text, "sb", div - 140)
          draw.text(div - 110, y, shortWord(r.word), p.text, "sb", 100)
          draw.text(27, y + 18, r.value .. ", usual " .. wm.fmtRange(r.key, r.range, " to "), p.sub, "xs", div - 40)
          y = y + 36
        end
        if #fl == 0 then
          local msg = rep and ((rep.empty and "Readings show after a flight") or (#rep.rows == 0 and "Pick them in settings")
            or "All clear") or l1                       -- copy H34/H35
          draw.text(10, 60, msg, p.sub, "s", div - 20)
        end
      elseif fl[1] then draw.text(10, 56, shortLabel(fl[1].label) .. ": " .. shortWord(fl[1].word), p.text, "s", 220)
      else draw.text(10, 56, l1, p.sub, "s", 220) end
      draw.rect(div, 8, 1, h - 16, p.grid)
      miniCounts(div + 12, 6, w - div - 20, v, "lb", p)
      if line then draw.text(10, h - 26, line, statusColour(kind, p), "s", w - 20) end
      if kind == "counting" then draw.bar(6, h - 6, w - 12, 4, extra, p.warn, p.tile) end
    end
  else
    miniCounts(10, 8, w - 20, v, "xl", p)
    if kind == "counting" then draw.bar(6, h - 6, w - 12, 4, extra, p.warn, p.tile) end
  end
end

M.wmsmall = S
end
