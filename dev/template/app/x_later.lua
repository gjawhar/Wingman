-- x_later.lua: a lazy module (loaded on first use with M.need("x_later.lua")).
-- Use for rare pages (detail, live, comparison) so they cost no RAM until opened.
return function(M)
  M.xLater = { hello = function() return "loaded on demand" end }
end
