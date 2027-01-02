-- The made-up flight the README's screenshots show. make.py puts this at the top of a COPY of
-- the built wm_host.lua; it is never shipped. Only what comes from outside Wingman is made up:
-- sensors, switches, the Ethos timer. Wingman judges, counts and draws it with its own code.
local DEMO = {}
M.demo = DEMO
do
  local MODE = "@MODE@"             -- flight (ground run, flight, landing) or alarm (too hot, battery low)
  local t0
  local TAKEOFF, IDLE, STOP = 75, 335, 350
  local function at()
    local c = os.clock()
    t0 = t0 or c
    return c - t0
  end
  local function wave(t, period, size) return math.sin(t * 2 * math.pi / period) * size end
  local function full(t)                       -- full throttle: the run-up, then bursts in the air
    if t < TAKEOFF then return t >= 52 and t < 58 end
    local f = t - TAKEOFF
    return t < IDLE and (f < 12 or f % 50 < 16)
  end
  local function running(t) return t >= 40 and t < STOP end
  local V = {}
  function V.rpm(t)
    if not running(t) then return 0 end
    if t < TAKEOFF then return math.floor(full(t) and 6310 + wave(t, 1.7, 15) or 1850 + wave(t, 2.3, 30)) end
    if t >= IDLE then return math.floor(2100 + wave(t, 2.9, 60)) end
    return math.floor(full(t) and 6790 + wave(t, 3.1, 30) or 5240 + wave(t, 7, 160))
  end
  function V.t1(t)
    if t < 40 then return 68 end
    local g = math.min(1, (t - 40) / 150)
    return math.floor(68 + 146 * (1 - (1 - g) ^ 2) + (full(t) and 4 or 0) + wave(t, 23, 2))
  end
  function V.t2(t)
    if t < 40 then return 70 end
    local g = math.min(1, (t - 40) / 150)
    local v = 70 + 190 * (1 - (1 - g) ^ 2) + (full(t) and 6 or 0) + wave(t, 29, 2)
    if MODE == "alarm" then return math.floor(v + math.max(0, math.min(118, (t - 110) * 2))) end
    return math.floor(v + math.max(0, 29 * (1 - math.abs(t - 265) / 45)))       -- a hot spell late in the flight
  end
  function V.volt(t)
    if MODE == "alarm" and t > 150 then return 7.4 end
    return 8.1 - math.max(0, t - TAKEOFF) * 0.0006 - (t >= TAKEOFF and full(t) and 0.06 or 0)
  end
  function V.vfr24(t) return math.floor(97.5 + wave(t, 17, 2)) end
  function V.vfr9(t) return math.floor(98 + wave(t, 19, 2)) end
  function V.rssi24(t) return math.floor((t < TAKEOFF and -42 or -54) + wave(t, 31, 5)) end
  function V.rssi9(t) return math.floor((t < TAKEOFF and -40 or -50) + wave(t, 37, 4)) end
  function V.fuel(t) return math.floor(math.max(0, t - 40) * 0.62) end          -- ml used
  local function source(name, fn, unit)
    return { name = function() return name end, value = function() return fn(at()) end, unit = function() return unit end,
             state = function() return true end, decimals = function() return 0 end, age = function() return 100 end,
             stringValue = function() return tostring(fn(at())) end }
  end
  local function switch(name, fn) return { name = function() return name end, state = function() return fn(at()) end } end
  DEMO.sensor = {
    rpm = source("ENGINE RPM", V.rpm, UNIT_RPM), t1 = source("LEFT TEMP", V.t1, UNIT_FAHRENHEIT),
    t2 = source("RIGHT TEMP", V.t2, UNIT_FAHRENHEIT), volt = source("RxBatt", V.volt, UNIT_VOLT),
    vfr24 = source("VFR 2.4G", V.vfr24), vfr9 = source("VFR 900M", V.vfr9),
    rssi24 = source("RSSI 2.4G", V.rssi24), rssi9 = source("RSSI 900M", V.rssi9),
  }
  DEMO.fuel = source("FUEL USED", V.fuel)
  DEMO.telemetry = { state = function() return true end }
  DEMO.kill = switch("Ignition", function(t) return t >= STOP end)               -- on = the engine is killed
  DEMO.count = switch("Flying", function(t) return t >= TAKEOFF and t < STOP end)
  local throttle = source("Throttle", function(t) return full(t) and 1024 or (t < TAKEOFF or t >= IDLE) and -900 or 200 end)
  DEMO.sticks = { source("Rudder", function(t) return wave(t, 5, 200) end), source("Elevator", function(t) return wave(t, 7, 200) end),
                  throttle, source("Aileron", function(t) return wave(t, 3, 300) end) }
  DEMO.at = at
  local timer = {
    value = function() return 480 - math.floor(math.max(0, math.min(at(), STOP) - TAKEOFF)) end,
    running = function() local t = at() return t >= TAKEOFF and t < STOP end,
    direction = function() return -1 end, start = function() return 480 end, name = function() return "Flight" end,
  }
  DEMO.getTimer = function() return timer end
end
