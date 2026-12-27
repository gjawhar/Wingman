-- wm_config.lua: what stays loaded of Wingman's settings page (4.6.0): opening it, saying
-- what went wrong on it, and applying what was picked. The page itself is wm_settings.lua,
-- loaded when it opens. Flight Count keeps the counter's own page (cnt_config.lua).

-- Family module (build/MODULE_STANDARD.md).
return function(M)

local core = M.core
local config = {}

-- A fault while building the page: the whole message on rows of its own (a value slot cut
-- it to "RADIO:/scripts/Wingman/config.lua:1" on an X20 Pro, 2026-12-09, which hid the line
-- number and the reason) and a row in diag.csv.
function config.showError(title, err)
  local msg = tostring(err)
  pcall(core.diag, "cfgerr", (string.gsub(msg, "[,\r\n]", " ")))
  msg = string.gsub(msg, "^.-/scripts/", "")            -- the folder is always the same
  form.addLine(title)
  for i = 1, math.min(#msg, 4 * 28), 28 do form.addLine("  " .. string.sub(msg, i, i + 27)) end
end

-- The two rows counting cannot do without; the whole page starts with them, and they are
-- all there is when the rest of Wingman did not load.
function config.countRows()
  local cfg = core.cfg()
  form.addSwitchField(form.addLine("Count a flight when"), nil, function() return cfg.switch end,
    function(val) cfg.switch = core.asSrc(val) end)
  local f = form.addNumberField(form.addLine("After it stays on for"), nil, 0, 1000, function() return cfg.delay end,
    function(val) cfg.delay = val end)
  pcall(function() f:suffix("s") end)
end

function config.build(widget)
  config.countRows()
  local ok, err = pcall(function()
    if not M.wm then error("Wingman's files did not load") end
    if not M.need("wm_settings.lua") or not M.wmset then error("wm_settings.lua did not load") end
    M.wmset.build(widget)
  end)
  if not ok then config.showError("Settings error", err) end
  -- A text button, not static text: static text cannot take focus and an Ethos form only
  -- scrolls to follow focus, so this last row could not be reached on a short screen
  -- (Twin X Lite, 2026-11-11).
  form.addTextButton(form.addLine("Version"), nil, "Wingman " .. core.VERSION, function() return true end)
end

-- Called from write(): applies what was picked on the page, then clears it. Scrolling a
-- number never writes a line per step, and Delete takes two deliberate actions: pick it,
-- then leave Settings.
function config.apply(widget)
  local pend = widget.pending
  if pend.erase then
    core.erase()
    if M.wm then pcall(M.wm.erase) end
  elseif pend.before ~= nil then core.setBefore(pend.before) end
  widget.pending = {}
end

M.config = config
end
