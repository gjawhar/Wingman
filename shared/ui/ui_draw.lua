-- Flight Counter 2 rendering helpers. Every lcd.* call lives here.
-- Built-in Ethos fonts only (simple beats pixel-perfect). Rounded corners are
-- stepped filled rectangles, not anti-aliased circles: Ethos repaints a page on
-- every frame while it slides in, and the X20RS stuttered on the home page's
-- 24-70 circles (pilot, 2026-11-24). Fonts are switched and text measured only
-- when something changed; the palette is built once per theme.
-- Colours follow the radio's own light/dark theme (lcd.darkMode()).

-- Family module (build/MODULE_STANDARD.md): returns one function that receives the
-- app's private table M and adds itself to it. Lifted from Wingman 3.1.0 for Flight Count 4.0.0.
return function(M)

local core = M.core
local draw = {}

local C = lcd.RGB

local PALETTE = {}          -- one table per theme, not fourteen lcd.RGB calls and a table per paint
function draw.palette()
  local dark = true
  if lcd.darkMode then
    local ok, d = pcall(lcd.darkMode)
    if ok then dark = d and true or false end
  end
  local cached = PALETTE[dark]
  if cached then return cached end
  cached = draw.buildPalette(dark)
  PALETTE[dark] = cached
  return cached
end

function draw.buildPalette(dark)
  if dark then
    return { bg = C(27, 31, 38), text = C(242, 244, 248), sub = C(143, 152, 168), dim = C(79, 88, 104), tile = C(43, 50, 62),
             bar = C(64, 76, 94), acc = C(60, 207, 110), accInk = C(13, 26, 18), warn = C(240, 160, 44),
             bad = C(255, 93, 93), grid = C(58, 66, 80), info = C(52, 80, 107), infoInk = C(232, 241, 255) }
  end
  return { bg = C(255, 255, 255), text = C(20, 24, 32), sub = C(107, 115, 131), dim = C(185, 192, 204), tile = C(236, 239, 244),
           bar = C(190, 198, 211), acc = C(31, 157, 79), accInk = C(255, 255, 255), warn = C(217, 130, 11),
           bad = C(214, 58, 58), grid = C(210, 216, 225), info = C(52, 80, 107), infoInk = C(255, 255, 255) }
end

-- ---------------------------------------------------------------- fonts

-- 1.6.7 X20RS ("8" w x h): XS 8x15 S 9x18 STD 12x25 L 14x27 XL 19x37 XXL 24x49.
-- Bold exists for XS, S, STD and L only. Missing names fall back down the list.
local SIZES = {
  xxl = { "FONT_XXL", "FONT_XL" },
  xl  = { "FONT_XL", "FONT_L_BOLD" },
  lb  = { "FONT_L_BOLD", "FONT_L", "FONT_STD" },
  l   = { "FONT_L", "FONT_STD" },
  b   = { "FONT_BOLD", "FONT_STD" },
  std = { "FONT_STD", "FONT_S" },
  sb  = { "FONT_S_BOLD", "FONT_S" },
  s   = { "FONT_S" },
  xsb = { "FONT_XS_BOLD", "FONT_XS", "FONT_S" },
  xs  = { "FONT_XS", "FONT_S" },
}
-- The font constant for each size key is resolved once. Within one paint the
-- font Ethos holds is ours, so a size already set is not set again; draw.begin()
-- at the start of every paint forgets it (Ethos may have changed it in between).
local FONT_OF = {}
local curFont = nil
function draw.begin() curFont = nil end

-- A vertical origin for everything drawn below (Wingman 4.1: the Report drawn under the
-- phase strip). 0 outside that one paint.
local OY = 0
function draw.originY(y) OY = y or 0 end

function draw.font(size)
  local f = FONT_OF[size]
  if f then
    if f ~= curFont then lcd.font(f) curFont = f end
    return
  end
  local list = SIZES[size] or SIZES.s
  for i = 1, #list do
    f = rawget(_G, list[i])
    if f ~= nil and pcall(lcd.font, f) then FONT_OF[size] = f curFont = f return end
  end
  pcall(lcd.font, FONT_S)
  curFont = FONT_S
end

-- Width and height of `text` in the current font (uncached: the caller set the font).
function draw.size(text)
  local w, h = lcd.getTextSize(tostring(text))
  return w or 0, h or 0
end

-- Width and height of `text` in a size, remembered per size and string: the
-- home page measures the same thirty strings on every repaint. A miss sets the
-- font (through the tracker) and asks Ethos once. Bounded: cleared when full.
local SIZE_W, SIZE_H, sizeEntries = {}, {}, 0
function draw.measure(size, text)
  text = tostring(text)
  local byText = SIZE_W[size]
  local w = byText and byText[text]
  if w then return w, SIZE_H[size] end
  draw.font(size)
  local h
  w, h = lcd.getTextSize(text)
  if w == nil then return 0, h or SIZE_H[size] or 0 end     -- a failed measurement is not remembered
  h = h or SIZE_H[size] or 0
  if sizeEntries >= 300 then SIZE_W, sizeEntries, byText = {}, 0, nil end
  if not byText then byText = {} SIZE_W[size] = byText end
  byText[text] = w
  SIZE_H[size] = h
  sizeEntries = sizeEntries + 1
  return w, h
end

-- The truncation candidates are measured uncached: a long name would fill the
-- width cache with strings drawn once.
function draw.fit(text, maxW, size)
  text = tostring(text)
  if size then
    if draw.measure(size, text) <= maxW then return text end
    draw.font(size)                       -- a cache hit leaves the lcd font where it was
  elseif draw.size(text) <= maxW then
    return text
  end
  for i = #text - 1, 1, -1 do
    local cut = string.sub(text, 1, i) .. ".."
    if draw.size(cut) <= maxW then return cut end
  end
  return ""
end

function draw.text(x, y, text, color, size, maxW)
  if size then draw.font(size) end
  if color then lcd.color(color) end
  text = tostring(text)
  if maxW then text = draw.fit(text, maxW, size) end
  lcd.drawText(math.floor(x), math.floor(y) + OY, text)
  -- no return: measuring every string after drawing it was a third of all lcd calls
end

function draw.textRight(xr, y, text, color, size)
  if size then draw.font(size) end
  if color then lcd.color(color) end
  local w = size and draw.measure(size, text) or draw.size(text)
  lcd.drawText(math.floor(xr - w), math.floor(y) + OY, tostring(text))
end

function draw.textCenter(xc, y, text, color, size)
  if size then draw.font(size) end
  if color then lcd.color(color) end
  local w = size and draw.measure(size, text) or draw.size(text)
  lcd.drawText(math.floor(xc - w / 2), math.floor(y) + OY, tostring(text))
end

function draw.label(x, y, text, p)
  draw.text(x, y, string.upper(text), p.sub, "xs")
end

-- The first size in `sizes` whose width fits maxW; "--" while unreadable.
-- bold = true draws it twice one pixel apart: Ethos has no bold XL/XXL.
function draw.number(x, y, value, sizes, maxW, color, bold)
  local text = value == nil and "--" or tostring(value)
  for i = 1, #sizes do
    local w, th = draw.measure(sizes[i], text)
    if w + (bold and 1 or 0) <= maxW or i == #sizes then
      if bold then draw.text(x + 1, y, text, color, sizes[i]) end
      draw.text(x, y, text, color, sizes[i])
      return w + (bold and 1 or 0), th
    end
  end
end

-- ---------------------------------------------------------------- shapes

function draw.rect(x, y, w, h, color)
  lcd.color(color)
  lcd.drawFilledRectangle(math.floor(x), math.floor(y) + OY, math.max(0, math.floor(w)), math.max(0, math.floor(h)))
end

-- Corner rows for a radius: { {rows, inset}, ... } from the edge inwards, rows
-- with the same inset merged. Computed once per radius (r 8 = 4 strips a side).
local STEPS = {}
local function cornerSteps(r)
  local s = STEPS[r]
  if s then return s end
  s = { rows = 0 }
  local k = 0
  while k < r do
    local inset = r - math.floor(math.sqrt(r * r - (r - k - 0.5) ^ 2) + 0.5)
    if inset <= 0 then break end
    local last = s[#s]
    if last and last[2] == inset then last[1] = last[1] + 1 else s[#s + 1] = { 1, inset } end
    k = k + 1
  end
  s.rows = k
  STEPS[r] = s
  return s
end

-- Filled rectangle with rounded corners (radius r) from plain filled rectangles:
-- a strip per corner row above and below a middle block. topOnly rounds the top
-- corners only (chart bars standing on the baseline).
function draw.round(x, y, w, h, r, color, topOnly)
  x, y, w, h = math.floor(x), math.floor(y) + OY, math.floor(w), math.floor(h)
  if w <= 0 or h <= 0 then return end
  r = math.floor(math.min(r, w / 2, h / 2))
  lcd.color(color)
  if r < 2 then
    lcd.drawFilledRectangle(x, y, w, h)
    return
  end
  local s = cornerSteps(r)
  local used = 0
  for i = 1, #s do
    local rows, inset = s[i][1], s[i][2]
    lcd.drawFilledRectangle(x + inset, y + used, w - 2 * inset, rows)
    if not topOnly then lcd.drawFilledRectangle(x + inset, y + h - used - rows, w - 2 * inset, rows) end
    used = used + rows
  end
  lcd.drawFilledRectangle(x, y + used, w, h - used - (topOnly and 0 or used))
end

function draw.dotted(x0, y0, x1, y1, color)
  y0, y1 = y0 + OY, y1 + OY
  lcd.color(color)
  local ok = lcd.pen and rawget(_G, "DOTTED") and pcall(lcd.pen, DOTTED)
  if ok then
    lcd.drawLine(math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1))
    pcall(lcd.pen, SOLID)
    return
  end
  -- no pen styles: short dashes by hand
  local len = math.max(math.abs(x1 - x0), math.abs(y1 - y0))
  if len <= 0 then return end
  for s = 0, len, 6 do
    local e = math.min(s + 2, len)
    local fx, fy = x0 + (x1 - x0) * s / len, y0 + (y1 - y0) * s / len
    local tx, ty = x0 + (x1 - x0) * e / len, y0 + (y1 - y0) * e / len
    lcd.drawLine(math.floor(fx), math.floor(fy), math.floor(tx), math.floor(ty))
  end
end

-- ---------------------------------------------------------------- pieces

function draw.pill(x, y, text, bg, ink, size)
  local w, h = draw.measure(size or "sb", text)
  local ph = h + 6
  local pw = w + ph
  draw.round(x, y, pw, ph, ph / 2, bg)
  draw.text(x + ph / 2, y + 3, text, ink, size or "sb")
  return pw, ph
end

function draw.bar(x, y, w, h, frac, fg, bg)
  draw.round(x, y, w, h, h / 2, bg)
  local fw = math.floor(w * math.max(0, math.min(1, frac or 0)))
  if fw > 0 then draw.round(x, y, math.max(fw, h), h, h / 2, fg) end
end

-- Rounded tile: small label on top, number centred in the space below it,
-- optional note line at the bottom.
function draw.tile(x, y, w, h, label, value, p, opts)
  opts = opts or {}
  draw.round(x, y, w, h, 8, p.tile)
  local pad = 10
  draw.label(x + pad, y + 6, label, p)
  local _, lh = draw.measure("xs", "8")
  local sizes = opts.sizes or { "xl", "lb", "std" }
  local text = value == nil and "--" or tostring(value)
  local nh = 0
  for i = 1, #sizes do
    local tw, th = draw.measure(sizes[i], text)
    if tw + 1 <= w - 2 * pad or i == #sizes then nh = th break end
  end
  local areaTop = y + 6 + lh
  local areaBottom = y + h - (opts.note and 22 or 6)
  local ny = areaTop + math.max(0, math.floor((areaBottom - areaTop - nh) / 2))
  draw.number(x + pad, ny, value, sizes, w - 2 * pad, opts.color or p.text, opts.bold)
  if opts.note then draw.text(x + pad, y + h - 20, opts.note, p.sub, "xs", w - 2 * pad) end
end

local MONTH_LETTERS = { "J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D" }
local MONTH_NAMES = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
draw.MONTH_NAMES = MONTH_NAMES

local function barHeight(n, peak, maxBar) return math.max(3, math.floor(n / peak * maxBar + 0.5)) end

-- 12-month bars with rounded tops. opts: title, values, letters, range, avg,
-- earlier ("150 earlier"), started ("logging started 9/26/26").
function draw.chart(x, y, w, h, v, p, opts)
  opts = opts or {}
  -- opts.lite: a frame of a page slide (main.lua). The bars keep their exact geometry
  -- (the room for the labels stays reserved) but no text is drawn: on the X20RS each
  -- drawText costs 1-3 ms and this chart has 24 of them.
  local txt = not opts.lite
  local months = v.months
  local n = #months
  local top = y
  if opts.title then
    if txt then draw.label(x, y, "Flights per month", p) end
    top = y + 20
  end
  local bottomPad = (opts.letters and 18 or 0) + (opts.range and 16 or 0)
  local base = y + h - bottomPad - 1
  local valueRoom = opts.values and 18 or 0
  local maxBar = base - top - valueRoom
  local slot = w / n
  local bw = math.max(4, math.floor(slot * 0.66))
  local peak = 1
  for _, mo in ipairs(months) do if mo.n and mo.n > peak then peak = mo.n end end

  local firstTracked = nil
  for i, mo in ipairs(months) do
    if mo.n ~= nil and not firstTracked then firstTracked = i end
  end

  -- Average line only once all 12 months are logged; a partial year would
  -- put it among the start-line labels.
  if opts.avg and firstTracked == 1 and v.avg and v.avg > 0 and maxBar > 40 then
    local ay = math.floor(base - v.avg / peak * maxBar)
    draw.dotted(x, ay, x + w, ay, p.grid)
    if txt then draw.text(x + 2, ay - 16, "avg " .. math.floor(v.avg + 0.5), p.sub, "xs") end
  end

  -- Three passes, one font each (bars, values, letters): interleaving them cost a
  -- font switch per bar, and Ethos repaints this page on every frame of a swipe.
  local radius = math.max(2, math.floor(bw / 5))
  for i, mo in ipairs(months) do
    if mo.n ~= nil then
      local bx = math.floor(x + (i - 1) * slot + (slot - bw) / 2)
      local col = (i == n) and p.acc or p.bar
      if mo.n == 0 then
        draw.rect(bx, base - 2, bw, 2, col)
      else
        local bh = barHeight(mo.n, peak, maxBar)
        if bh < radius * 3 then
          draw.rect(bx, base - bh, bw, bh, col)                    -- too short to round nicely
        else
          draw.round(bx, base - bh, bw, bh, radius, col, true)     -- rounded top, square foot
        end
      end
    end
  end
  draw.rect(x, base, w, 2, p.grid)
  if opts.values and txt then
    for i, mo in ipairs(months) do
      if mo.n ~= nil and mo.n > 0 then
        local bx = math.floor(x + (i - 1) * slot + (slot - bw) / 2)
        local bh = barHeight(mo.n, peak, maxBar)
        draw.textCenter(bx + bw / 2, base - bh - 17, mo.n, (i == n) and p.acc or p.text, "xsb")
      end
    end
  end
  if opts.letters and txt then
    for i, mo in ipairs(months) do
      local bx = math.floor(x + (i - 1) * slot + (slot - bw) / 2)
      local col = (i == n) and p.acc or ((mo.n == nil) and p.dim or p.sub)
      draw.textCenter(bx + bw / 2, base + 3, MONTH_LETTERS[mo.month], col, "xs")
    end
  end

  -- Months before logging began: a dotted start line, and the blank area
  -- says how many undated flights it stands for.
  if firstTracked and firstTracked > 1 then
    local lx = math.floor(x + (firstTracked - 1) * slot)
    draw.dotted(lx, top, lx, base, p.sub)
    local blankW = lx - x - 8
    if not txt then
      -- no labels in a lite frame
    elseif opts.earlier and v.before and v.before > 0 then
      if maxBar >= 60 then
        if draw.measure("b", opts.earlier) <= blankW then
          local cx, cy = x + (lx - x) / 2, top + maxBar / 2
          draw.textCenter(cx, cy - 14, opts.earlier, p.sub, "b")
          if opts.started and draw.measure("xs", opts.started) <= blankW then
            draw.textCenter(cx, cy + 12, opts.started, p.sub, "xs")
          end
        end
      else
        local tw = draw.measure("xs", opts.earlier)
        if tw <= blankW then draw.text(lx - 6 - tw, base - 17, opts.earlier, p.sub, "xs") end
      end
    elseif opts.started and maxBar >= 60 then
      local tw = draw.measure("xs", opts.started)
      if tw <= blankW then draw.text(lx - 6 - tw, top, opts.started, p.sub, "xs") end
    end
  end

  if opts.range and txt then
    local first, last = months[1], months[n]
    draw.text(x, y + h - 15, MONTH_NAMES[first.month] .. " " .. first.year, p.sub, "xs")
    draw.textRight(x + w, y + h - 15, MONTH_NAMES[last.month] .. " " .. last.year, p.sub, "xs")
  end
end

M.draw = draw
end
