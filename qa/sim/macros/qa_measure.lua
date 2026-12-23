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
-- QA extras: Compare's empty right side (copy E15, Gihad 2026-12-22), 186 px room at full screen
for _, c in ipairs({ { "FONT_BOLD", "Nothing to compare yet" }, { "FONT_S_BOLD", "Nothing to compare yet" }, { "FONT_S", "Fly another plane" },
                     { "FONT_S", "with Wingman" }, { "FONT_XS", "Fly another plane" } }) do
  local f = _G[c[1]]
  if f then
    lcd.font(f); local w = lcd.getTextSize(c[2])
    row("copy", "E15", c[1], '"' .. c[2] .. '"', tostring(w), "", "186", "", (w <= 186) and "fits" or "over")
  end
end
local f = io.open("/documents/qa_measure.csv", "w")
if f then f:write(table.concat(out, "\n") .. "\n"); f:close() end
print("QA measure rows=" .. #out .. " written=" .. tostring(f ~= nil))
pcall(simulator.screenshot, "/documents/qa_firmware_shot.png")
