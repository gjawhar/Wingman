-- x_app.lua: the template app module (no app behaviour).
-- A new family app copies template/app/ to apps/<name>/, renames x_ to its own
-- prefix, lists its modules in app.json, and fills these hooks. In a real app the
-- shared shell (lib_shell) provides M.widget and calls the app's hooks; this stub
-- provides M.widget itself so the template builds, loads and paints on its own.
--
-- Module standard (build/MODULE_STANDARD.md): the file returns ONE function that
-- receives the app's private table M, adds its own table to it, and reaches other
-- modules only through M. No globals, no require, nothing runs at load but
-- definitions.
return function(M)
  local X = {}
  M.x = X

  local S = { createdAt = nil }          -- module state lives in one table

  function X.status() return "Template: no app behaviour" end

  M.widget = {
    create = function(widget)
      S.createdAt = S.createdAt or os.time()
      return widget
    end,
    wakeup = function(widget) end,
    paint = function(widget)
      lcd.color(lcd.RGB(200, 200, 200))
      lcd.drawText(4, 4, M.app.name or "Template")
      lcd.drawText(4, 22, X.status())
    end,
    event = function(widget, category, value, x, y) return false end,
    configure = function(widget) form.addLine(X.status()) end,
    read = function(widget) end,
    write = function(widget) end,
  }
end
