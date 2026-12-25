-- What the firmware makes of the model's picture (page_check.sh): its name, and which path loads.
local out = { "QA PICTURE" }
local function add(k, f) local ok, v = pcall(f) out[#out + 1] = k .. "=" .. tostring(ok and v or ("err " .. tostring(v))) end
add("name", function() return model.bitmap() end)
for _, d in ipairs({ "/bitmaps/models/", "BITMAPS:/models/", "/bitmaps/", "BITMAPS:/" }) do
  add(d, function()
    local f = io.open(d .. "qaplane.bmp", "rb")
    local got = f and "file" or "none"
    if f then f:close() end
    local b = lcd.loadBitmap(d .. "qaplane.bmp")
    return got .. "," .. tostring(b and b:width())
  end)
end
print(table.concat(out, " "))
