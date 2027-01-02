-- FamProbeB: the second half of the family probe (see probe/FAMPROBE.md).
-- It only has to be installed: at power-up it leaves a mark in the Lua state that
-- FamProbeA looks for (P1), and it registers two test widgets with the candidate
-- Flight Count keys (P2). Remove both folders after the probe.
local G = _G
G.FAMPROBE = G.FAMPROBE or { loaded = {} }
G.FAMPROBE.loaded.B = os.time()
local pk = G.package
if pk and pk.loaded then pk.loaded.famprobe_mark = pk.loaded.famprobe_mark or "B" end

local function create() return {} end
local function paint(widget)
  local _, h = lcd.getWindowSize()
  lcd.drawText(4, 4, "FamProbe B: installed")
  lcd.drawText(4, h > 40 and 24 or 4, "Open FamProbe A for results")
end

local function init()
  system.registerWidget({ key = "fmprbb", name = "FamProbe B", create = create, paint = paint })
  -- P2: candidate keys for Flight Count. Each shows in the widget list if Ethos takes it.
  for _, k in ipairs({ "flcnt40", "fltcnt4" }) do
    pcall(system.registerWidget, { key = k, name = "FC key " .. k, create = create, paint = function()
      lcd.drawText(4, 4, "Key " .. k .. " works")
    end })
  end
end

return { init = init }
