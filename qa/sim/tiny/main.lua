-- The smallest widget there is: shows whether a blank screen after a restart needs an app at all.
local function create() print("TINY create") return {} end
local function paint(w) lcd.drawText(10, 10, "tiny") end
local function init()
  system.registerWidget({ key = "qatiny", name = "QA Tiny", create = create, paint = paint, title = false })
end
return { init = init }
