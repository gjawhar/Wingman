-- QA probe macro for the FrSky WASM simulator (real Ethos firmware).
-- Run inside the simulator: node run_wasm.js startMacro /macros/qa_probe.lua 60000
-- Prints "QA ..." lines (read them with getLog). Every step is pcall'd and prints
-- its error text, so one failure never hides the others.
local function say(...) print("QA " .. table.concat({ ... }, " ")) end
local function try(name, fn)
  local ok, err = pcall(fn)
  if ok then say(name, "ok", tostring(err or "")) else say(name, "ERROR", tostring(err)) end
end

try("version", function()
  local v = system.getVersion()
  return string.format("board=%s version=%s.%s.%s sim=%s lcd=%sx%s", tostring(v.board), tostring(v.major),
    tostring(v.minor), tostring(v.revision), tostring(v.simulation), tostring(v.lcdWidth), tostring(v.lcdHeight))
end)
try("model", function() return tostring(model.name()) .. " path=" .. tostring(model.path()) end)
try("fonts", function()
  local out = {}
  for _, n in ipairs({ "FONT_XS", "FONT_S", "FONT_STD", "FONT_L", "FONT_XL", "FONT_XXL" }) do
    if _G[n] then lcd.font(_G[n]); local w, h = lcd.getTextSize("8"); out[#out + 1] = n .. "=" .. tostring(h) end
  end
  return table.concat(out, " ")
end)
-- The real 3.1.0 counter core on real firmware storage: finds or creates
-- FlightCountData, binds the loaded model, reads its log in 2 KB chunks.
try("core", function()
  local core
  local chunk, err = loadfile("/scripts/Wingman/core.lua")      -- 3.1.0 layout
  if chunk then core = chunk()
  else                                                          -- 4.x template layout
    chunk, err = loadfile("/scripts/Wingman/cnt_core.lua")
    if not chunk then error("loadfile: " .. tostring(err)) end
    local M = { app = { id = "wingman", name = "Wingman", version = "4.x" } }
    chunk()(M); core = M.core; core.APP = "wingman"
  end
  core.init()
  for _ = 1, 400 do core.service(); if not core.ready or core.ready() then break end end
  local v = core.view(os.time())
  return string.format("app=%s v=%s key=%s ready=%s lifetime=%s error=%s dir=%s", tostring(core.APP),
    tostring(core.VERSION), tostring(core.S.key), tostring(v.ready), tostring(v.lifetime), tostring(v.error), tostring(core.S.dir))
end)
-- Wingman 4.x Compare needs: the triangle call for its arrows, the middle dot in its fonts
try("lcdapi", function()
  local out = { "drawFilledTriangle=" .. type(lcd.drawFilledTriangle), "drawTriangle=" .. type(lcd.drawTriangle) }
  for _, n in ipairs({ "FONT_S", "FONT_STD" }) do
    if _G[n] then
      lcd.font(_G[n])
      local wd = lcd.getTextSize("\194\183")      -- U+00B7 middle dot, UTF-8
      local wp = lcd.getTextSize(".")
      local wq = lcd.getTextSize("?")
      out[#out + 1] = string.format("%s middot=%s dot=%s q=%s", n, tostring(wd), tostring(wp), tostring(wq))
    end
  end
  return table.concat(out, " ")
end)
try("datafiles", function()
  local f = io.open("/scripts/FlightCountData/models.csv", "r")
  if not f then return "models.csv missing" end
  local s = f:read(2048) or ""
  f:close()
  return "models.csv " .. #s .. " bytes: " .. s:gsub("\n", " | "):sub(1, 120)
end)
say("done")
