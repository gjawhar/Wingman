-- QA measuring macro (WASM simulator, real firmware fonts).
-- Writes /documents/qa_measure.csv: font heights for design (F10), widths of
-- "Flights" and "0000", and copy's firmware width checks (copy/tools/firmware_checks.lua,
-- copied next to this macro as /macros/firmware_checks.lua). Also saves a screenshot
-- taken by the firmware itself, to compare with the remote one.
local out = {}
local function row(...) out[#out + 1] = table.concat({ ... }, ",") end
row("kind", "id", "font", "text", "width", "height", "room", "estimate", "result")
local FONTS = { "FONT_XS", "FONT_XS_BOLD", "FONT_S", "FONT_S_BOLD", "FONT_STD", "FONT_BOLD", "FONT_L", "FONT_L_BOLD",
                "FONT_XL", "FONT_XL_BOLD", "FONT_XXL", "FONT_XXL_BOLD" }
for _, n in ipairs(FONTS) do
  if _G[n] then
    lcd.font(_G[n])
    local w, h = lcd.getTextSize("0")
    row("font", "", n, "0", tostring(w), tostring(h), "", "", "")
  else
    row("font", "", n, "0", "", "", "", "", "missing")
  end
end
for _, n in ipairs({ "FONT_STD", "FONT_XL" }) do
  for _, t in ipairs({ "Flights", "0000" }) do
    lcd.font(_G[n]); local w, h = lcd.getTextSize(t)
    row("width", "", n, t, tostring(w), tostring(h), "", "", "")
  end
end
local ok, checks = pcall(function() return assert(loadfile("/macros/firmware_checks.lua"))() end)
if ok and type(checks) == "table" then
  for _, c in ipairs(checks) do
    local f = _G[c.font]
    if f then
      lcd.font(f); local w = lcd.getTextSize(c.text)
      row("copy", c.id, c.font, '"' .. c.text:gsub('"', "'") .. '"', tostring(w), "", tostring(c.room), tostring(c.est or ""),
          (w <= c.room) and "fits" or "over")
    else
      row("copy", c.id, c.font, c.text, "", "", tostring(c.room), "", "font missing")
    end
  end
else
  row("copy", "", "", "", "", "", "", "", "firmware_checks.lua: " .. tostring(checks))
end
-- 4.6.0: the new words at their tightest places (wm_phase, wm_detail; rooms from the layout).
-- The app picks a smaller font or shorter words where they don't fit, so "over" is only news.
for _, c in ipairs({
  { "FONT_S", "Receiver battery critical", 233 }, { "FONT_XS", "Receiver battery critical", 164 },   -- standard page: 3 readings, 4 readings
  { "FONT_S", "Receiver battery very low", 233 }, { "FONT_XS", "Receiver battery very low", 164 }, { "FONT_STD", "very low", 130 },
  { "FONT_S", "Receiver battery low", 233 }, { "FONT_XS", "Receiver battery low", 164 },
  { "FONT_XS", "Receiver", 144 }, { "FONT_L", "remaining", 150 }, { "FONT_XL", "remaining", 240 },
  { "FONT_L", "Receiver power unknown", 409 }, { "FONT_S", "Receiver power unknown", 445 },
  { "FONT_XS", "Fuel remaining", 120 }, { "FONT_S", "Other planes, typical over their last 10 flights", 700 },
}) do
  local fo = _G[c[1]]
  if fo then
    lcd.font(fo); local w = lcd.getTextSize(c[2])
    row("copy", "W46", c[1], '"' .. c[2] .. '"', tostring(w), "", tostring(c[3]), "", (w <= c[3]) and "fits" or "over")
  end
end
local f = io.open("/documents/qa_measure.csv", "w")
if f then f:write(table.concat(out, "\n") .. "\n"); f:close() end
print("QA measure rows=" .. #out .. " written=" .. tostring(f ~= nil))
pcall(simulator.screenshot, "/documents/qa_firmware_shot.png")
