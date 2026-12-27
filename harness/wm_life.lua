-- One radio card and one pilot, whole days at a time: flights, power-ups, plane changes, card
-- trouble. Each check is a fault the separate tester found in Wingman 4.6.0 (2026-12-27).
-- harness/wm_life.py gives DIST, the built folder.
ROOTS = { dist = DIST }
local realTime, realOpen, realLoad = os.time, io.open, loadfile
clock = 100.0
BASE = realTime({ year = 2026, month = 11, day = 16, hour = 12, min = 0, sec = 0 })
CLKOFF = 0           -- real-time clock step
os.time = function(t) if t then return realTime(t) end return BASE + math.floor(clock) + CLKOFF end
os.clock = function() return clock end
FS, DIRS, NOREAD, NOWRITE, READS = {}, { ["SCRIPTS:"]=true, ["/models"]=true, ["SCRIPTS:/FlightCountData"]=true }, {}, {}, {}
OPENLOG = nil
local function dirOf(p) return p:match("^(.*)/[^/]*$") end
local function handle(p, mode)
  local buf = (mode=="w") and "" or (FS[p] or "")
  local pos, h = 1, {}
  function h:write(v) if NOWRITE.all or NOWRITE[p] then return end buf = buf..tostring(v) FS[p]=buf end
  function h:read(n) if NOREAD[p] then error("read err") end if pos>#buf then return nil end local c=buf:sub(pos,pos+n-1) pos=pos+#c return c end
  function h:close() end
  return h
end
io.open = function(p, mode)
  mode = mode or "r"
  if OPENLOG then OPENLOG[#OPENLOG+1]=mode.." "..p end
  if mode=="r" then if FS[p]==nil or NOREAD[p] then return nil,"missing" end return handle(p,"r") end
  if not DIRS[dirOf(p)] then return nil,"no dir" end
  if mode=="w" and not (NOWRITE.all or NOWRITE[p]) then FS[p]="" end
  if FS[p]==nil and not (NOWRITE.all or NOWRITE[p]) then FS[p]="" end
  return handle(p, mode)
end
os.stat = function(p) if FS[p] then return { mode=0, size=#FS[p] } end if DIRS[p] or DIRS[(p:gsub("/$",""))] then return { mode=16, size=4096 } end return nil,"missing" end
os.mkdir = function(p) DIRS[p]=true return true end
os.remove = function(p) FS[p]=nil return true end
os.rename = function(a,b) if FS[a]==nil then return nil end FS[b]=FS[a] FS[a]=nil return true end

EVT_KEY, EVT_TOUCH = 0,1
KEY_ENTER_BREAK, KEY_EXIT_BREAK, KEY_RTN_BREAK, KEY_ROTARY_LEFT, KEY_ROTARY_RIGHT = 33,35,35,4099,4100
TOUCH_START, TOUCH_END = 16640,16641
FONT_XS, FONT_XS_BOLD, FONT_S, FONT_S_BOLD, FONT_STD, FONT_BOLD, FONT_L, FONT_L_BOLD, FONT_XL, FONT_XXL = 1,2,3,4,5,6,7,8,9,10
UNIT_VOLT, UNIT_CELSIUS, UNIT_FAHRENHEIT, UNIT_RPM, UNIT_MILLILITER_PER_MINUTE = 2,21,22,39,77
CATEGORY_ANALOG, CATEGORY_SYSTEM_EVENT, TELEMETRY_ACTIVE, TEXT_LEFT, CATEGORY_TELEMETRY_SENSOR = 1,2,3,0,4
DOTTED, SOLID = 1,0
drawn, dcol, rects = {}, {}, {}
local cc
WIN_W, WIN_H = 800, 480
local FH = {[1]=15,[2]=15,[3]=18,[4]=18,[5]=22,[6]=22,[7]=28,[8]=28,[9]=36,[10]=52}
local cf = 5
lcd = { getWindowSize=function() return WIN_W,WIN_H end, RGB=function(r,g,b) return string.format("%d/%d/%d",r,g,b) end,
  color=function(c) cc=c end, font=function(f) cf=f or 5 end, pen=function() end,
  getTextSize=function(t) return #t*9, FH[cf] end,
  drawText=function(x,y,t) drawn[#drawn+1]=tostring(t) dcol[tostring(t)]=cc end,
  drawFilledRectangle=function() end, drawRectangle=function() end, drawFilledCircle=function() end, drawLine=function() end,
  invalidate=function() end, darkMode=function() return true end, hasFocus=function() return true end, isVisible=function() return true end }
VAL = { rpm=0,t1=150,t2=160,volt=7.9,vfr24=96,vfr9=93,rssi24=62,rssi9=58,thr=-1024,r=0,e=0,a=0,fuel=0 }
SW = { trigger=false, kill=false }
TEL = true
TUNIT = UNIT_FAHRENHEIT
function source(name,key,unit) return { nm=name, name=function() return name end, value=function() return VAL[key] end, stringValue=function() return tostring(VAL[key]) end,
  unit=function() if unit=="T" then return TUNIT end return unit end, decimals=function() return 0 end, state=function() return VAL[key]~=nil end, age=function() return 100 end } end
SWOBJ = {}
function switch(k) SWOBJ[k]=SWOBJ[k] or { nm=k, name=function() return k end, state=function() return SW[k] end, value=function() return SW[k] and 1024 or -1024 end } return SWOBJ[k] end
local analogs = {[0]=source("Rudder","r"),[1]=source("Elevator","e"),[2]=source("Throttle","thr"),[3]=source("Aileron","a")}
SENSORS = { ["ENGINE RPM"]=source("ENGINE RPM","rpm",UNIT_RPM), ["LEFT TEMP"]=source("LEFT TEMP","t1","T"), ["RIGHT TEMP"]=source("RIGHT TEMP","t2","T"),
  ["RxBatt"]=source("RxBatt","volt",UNIT_VOLT), ["VFR 2.4G"]=source("VFR 2.4G","vfr24"), ["VFR 900M"]=source("VFR 900M","vfr9"),
  ["RSSI 2.4G"]=source("RSSI 2.4G","rssi24"), ["RSSI 900M"]=source("RSSI 900M","rssi9") }
FUEL = source("Fuel used","fuel",50)
ENUM = { SENSORS["ENGINE RPM"],SENSORS["LEFT TEMP"],SENSORS["RIGHT TEMP"],SENSORS["RxBatt"],SENSORS["VFR 2.4G"],SENSORS["VFR 900M"],SENSORS["RSSI 2.4G"],SENSORS["RSSI 900M"] }
audio = {}
function N(s) audio[#audio+1]=s end
local telSrc = { state=function() return TEL end }
system = { registerWidget=function(t) registered=t end,
  getSource=function(q) if type(q)=="string" then for _,s in ipairs(ENUM) do if s.nm==q then return s end end return nil end
    if q.category==CATEGORY_TELEMETRY_SENSOR then return ENUM[q.member+1] end
    if q.category==CATEGORY_ANALOG then return analogs[q.member] end
    if q.category==CATEGORY_SYSTEM_EVENT then return telSrc end end,
  playNumber=function(v) N("num "..v) end, playTone=function(f) N("tone "..f) end, playHaptic=function() N("haptic") end,
  getVersion=function() return {version="26.2.1"} end }
local last
fields = {}
local function field(kind,get,set,ch) local f={kind=kind,line=last,get=get,set=set,choices=ch,value=function(s,v) s.v=v end,enable=function() end,suffix=function() end,decimals=function() end,default=function() end,step=function() end} fields[#fields+1]=f return f end
function F_(l) for i=#fields,1,-1 do if fields[i].line==l and fields[i].kind~="static" then return fields[i] end end end
PANELS = true
form = { clear=function() fields={} end, addLine=function(t) last=t return {} end,
  addSwitchField=function(l,r,g,s) return field("switch",g,s) end, addSourceField=function(l,r,g,s) return field("source",g,s) end, addSensorField=function(l,r,g,s) return field("sensor",g,s) end,
  addNumberField=function(l,r,a,b,g,s) local f=field("number",g,s) f.lo,f.hi=a,b return f end, addTextField=function(l,r,g,s) return field("text",g,s) end, addBooleanField=function(l,r,g,s) return field("bool",g,s) end,
  addChoiceField=function(l,r,c,g,s) return field("choice",g,s,c) end, addStaticText=function() return field("static") end, addTextButton=function() return field("button") end,
  getFieldSlots=function() return {{},{},{}} end, openDialog=function() N("dialog") return {close=function() end} end, invalidate=function() end }
form.addExpansionPanel=function(t) last=t return { open=function() end, addLine=function(_,t2) last=t2 return {} end } end
-- models
MODEL = { name="SKYWING 88", path="skywing 88.bin" }
FS["/models/skywing 88.bin"]="x" FS["/models/carf.bin"]="x"
TIMERS = {}
model = { name=function() return MODEL.name end, path=function() return MODEL.path end, id=function() return {48,49} end, bitmap=function() return "" end,
  getTimer=function(i) local t=TIMERS[i+1] if not t then return nil end
    return { name=function() return t.name end, value=function() return t.value end, start=function() return t.start or 0 end, direction=function() return t.dir or 1 end, running=function() return t.running end } end }
-- positional storage, one list per widget slot key
SLOTS = {}
local cur, idx, writing
storage = { read=function(k) idx=idx+1 local l=SLOTS[cur] or {} local v=l[idx] if v==nil then return nil end
     if v=="\0nil" then return false end return v end,             -- 26.2.1: an empty slot is a boolean
  write=function(k,v) if v==nil then v="\0nil" end SLOTS[cur][#SLOTS[cur]+1]=v end }
-- boot(ver): fresh power-up
function boot(ver)
  VER = ver
  loadfile = function(p) local f = p:match("([^/]+)$") if p:find("scripts",1,true) or p:find("SCRIPTS:",1,true) then return nil,"no" end
    if OPENLOG then OPENLOG[#OPENLOG+1]="load "..p end return realLoad(ROOTS[ver]..p) end
  app = assert(realLoad(ROOTS[ver].."main.lua"))()
  app.init()
  widgets = {}
  fields = {}
  return app
end
function create(slot) local w = registered.create() w.slotName = slot or MODEL.path cur=w.slotName idx=0 if SLOTS[cur] then registered.read(w) end widgets[#widgets+1]=w widget=widget and widget or w widget=w return w end
function save(w) w=w or widget cur=w.slotName SLOTS[cur]={} registered.write(w) end
MAXW, MAXP = 0, 0
COUNT = false
local function cnt(fn,...) if not COUNT then return 0, fn(...) end local n=0 debug.sethook(function() n=n+1 end,"",1) local r=fn(...) debug.sethook() return n,r end
function tick(dt) clock=clock+(dt or 0.05) for _,w in ipairs(widgets) do local n=cnt(registered.wakeup,w) if n>MAXW then MAXW=n end LASTW=n end end
function run(sec,dt) dt=dt or 0.05 for _=1,math.floor(sec/dt+0.5) do tick(dt) end end
function paint(w) w=w or widget drawn,dcol,rects={},{},{} if w.W then WIN_W,WIN_H=w.W,w.H end local n=cnt(registered.paint,w) if n>MAXP then MAXP=n end LASTP=n return table.concat(drawn,"|") end
function touch(x,y,w) return registered.event(w or widget,EVT_TOUCH,TOUCH_END,x,y) end
function key(k,w) return registered.event(w or widget,EVT_KEY,k) end
function M() return app.M end
function sees(s) for _,t in ipairs(drawn) do if t:find(s,1,true) then return true end end return false end
function err() for _,t in ipairs(drawn) do if t:find("error",1,true) then return t end end end
fails=0
function ck(l,c,d) if not c then fails=fails+1 end print((c and "ok   " or "BAD  ")..l..((not c or d) and d~=nil and " -- "..tostring(d) or "")) end
D = "SCRIPTS:/FlightCountData/"
function setup(o) o=o or {} local c,k=M().wm.cfg(),M().core.cfg() k.switch=switch("trigger") k.delay=o.delay or 0 if o.kill~=false then c.kill=switch("kill") end if o.timer then c.timer=o.timer end end
-- a flight: o.sec, t2, o.nokill, o.volt
function fly(o) o=o or {} SW.trigger=false SW.kill=false VAL.rpm=0 VAL.thr=-1024 run(2) VAL.rpm=1500 run(3) VAL.thr,VAL.rpm=1000,6400 run(6) VAL.thr,VAL.rpm=-1024,1500 run(12)
  SW.trigger=true run(2) VAL.rpm=6700 for i=1,(o.sec or 60) do VAL.thr=(i%30)<15 and 1000 or -1024 VAL.t1=o.t1 or 220 VAL.t2=o.t2 or 260 VAL.volt=o.volt or (i==40 and 7.7 or 7.9) run(1,FDT or 0.1) if o.each then o.each(i) end end
  if o.stay then return end
  if not o.nokill then SW.kill=true run(2) end VAL.rpm=0 VAL.thr=-1024 run(5) SW.trigger=false run(2) end
function rowsOf(k,kind) local n,l=0,{} for line in (FS[D..k.."_wm.csv"] or ""):gmatch("[^\n]+") do if line:match("^%d+,"..(kind or "flight")..",") then n=n+1 l[n]=line end end return n,l end
function counts(k) local n=0 for line in (FS[D..k..".csv"] or ""):gmatch("[^\n]+") do if line:match(",f,") then n=n+1 end end return n end
function diagTail(pat) local o={} for line in (FS[D.."diag.csv"] or ""):gmatch("[^\n]+") do if line:find(pat) then o[#o+1]=line end end return table.concat(o,"\n") end

local DAY = 86400
-- a fresh card on the next day, one plane set up
local function fresh(o)
  for p in pairs(FS) do if p:find("FlightCountData") then FS[p] = nil end end
  NOREAD, NOWRITE, SLOTS, TIMERS, OPENLOG = {}, {}, {}, {}, nil
  SW.trigger, SW.kill, TEL, FDT, CLKOFF = false, false, true, nil, 0
  VAL.rpm, VAL.fuel = 0, 0
  BASE = BASE + DAY
  MODEL = { name = "SKYWING 88", path = "skywing 88.bin" }
  boot("dist") create() run(3) setup(o) save() paint()
end
local function plane(name, path) MODEL = { name = name, path = path } widgets = {} widget = nil create() run(6) end
local A, B = { "SKYWING 88", "skywing 88.bin" }, { "CARF", "carf.bin" }
local function detail(row) paint() local r = widget.repL touch(r.tableX + 10, (widget.repTop or 0) + r.rows[row].y + 4) run(3) return paint() end
local function rows(k) return (rowsOf(k)) end

-- ------------------------------------------------ one flight, one count
fresh()
fly{ stay = true }
for _ = 1, 3 do SW.trigger = false run(2) SW.trigger = true run(5) end      -- touch and go
SW.kill = true run(3)                                                       -- lands with the switch still on
ck("count: a touch and go, then landing with the switch still on, counts once", counts("M1") == 1, counts("M1"))
SW.kill = false run(5)
ck("count: the ignition back on with the switch still on counts nothing", counts("M1") == 1, counts("M1"))
SW.trigger = false run(1) SW.trigger = true run(3)
ck("count: the switch off and on again after that counts", counts("M1") == 2, counts("M1"))

fresh() fly()
SW.kill = true run(2)
for _ = 1, 3 do SW.trigger = true run(3) SW.trigger = false run(1) end       -- bench: the ignition stays off
ck("count: flipping the switch with the ignition off counts nothing more", counts("M1") == 1, counts("M1"))
fly()
ck("count: and the next flight counts", counts("M1") == 2, counts("M1"))

fresh() fly()
plane(B[1], B[2]) setup() fly()
plane(A[1], A[2]) fly() fly()
ck("count: after flying another plane every flight counts", counts("M1") == 3 and counts("M2") == 1, counts("M1") .. " " .. counts("M2"))
fresh() fly{ nokill = true } TEL = false run(12)                            -- receiver off, ignition left on
plane(B[1], B[2]) TEL = true
plane(A[1], A[2]) fly() fly()
ck("count: ignition left on, another plane, back: all three count", counts("M1") == 3 and rows("M1") == 3, counts("M1") .. " " .. rows("M1"))
fresh{ kill = false } fly{ nokill = true } fly{ nokill = true }
ck("count: no ignition switch, once until the radio is off", counts("M1") == 1, counts("M1"))
plane(B[1], B[2]) setup{ kill = false } fly{ nokill = true }
plane(A[1], A[2]) fly{ nokill = true }
ck("count: or until another plane is loaded", counts("M1") == 2 and counts("M2") == 1, counts("M1") .. " " .. counts("M2"))

-- ------------------------------------------------ a flight belongs to its plane
fresh() fly() fly()
NOREAD[D .. "M1_wm.csv"] = true
boot("dist") create() run(3) fly()
plane(B[1], B[2]) setup() run(3)
ck("history: a flight that waits for its history is never written to another plane", rows("M2") == 0, rows("M2"))
NOREAD = {} plane(A[1], A[2])
ck("history: it is written when its own plane is back", rows("M1") == 3, rows("M1"))

fresh() fly()
NOREAD[D .. "M1_wm.csv"] = true
boot("dist") create() run(3)
fly{ t1 = 202, each = function(i) if i == 20 then NOREAD = {} end end }
local _, two = rowsOf("M1")
ck("history: back in mid-flight, the flight is saved whole at landing", #two == 2 and two[2]:find(",flight,1,", 1, true) ~= nil, two[2])

fresh() fly()
NOREAD[D .. "M1_wm.csv"] = true
boot("dist") create() run(3) fly() paint()
widget.pending.erase = true save() run(1) NOREAD = {} run(5)
ck("delete all: a flight waiting for its history goes too", app.M.core.lifetime() == 0 and rows("M1") == 0, app.M.core.lifetime() .. " " .. rows("M1"))
fresh() fly() fly{ stay = true, sec = 600 }                                 -- power lost in the air
boot("dist") create()
local hit
for _ = 1, 400 do
  tick(0.05)
  local o = app.M.wm and app.M.wm.S.orphans
  if o and o[1] and o[1].job then hit = true run(0.2) widget.pending.erase = true save() break end
end
run(8)
ck("delete all: while a flight is recovered, nothing comes back", hit and app.M.core.lifetime() == 0 and rows("M1") == 0, tostring(hit) .. " " .. rows("M1"))

-- ------------------------------------------------ the fuel beside the time
fresh()
app.M.wm.cfg().fuel, app.M.wm.cfg().tank = FUEL, 1000
local lost, wrong = nil, nil
fly{ each = function(i)
  VAL.fuel = 900 run(0.3, 0.1) VAL.fuel = nil run(0.5, 0.1) VAL.fuel = 900
  if i > 5 then VAL.fuel = nil run(0.3, 0.1) paint() if not (sees("Fuel critical") and sees("10%")) then lost = lost or i end VAL.fuel = 900 end
end }
ck("fuel: a sensor that drops out for a moment keeps Fuel critical", lost == nil, lost)
VAL.fuel = 0 SW.kill = false run(1) VAL.rpm = 1500 run(5) paint()           -- refueled
VAL.fuel = 1000 SW.trigger = true
for i = 1, 14 do
  run(0.25)
  if i > 1 then VAL.fuel = 0 end                                            -- one false first reading
  paint() if sees("Fuel critical") or sees("Fuel low") then wrong = wrong or i end
end
ck("fuel: a full tank is never called critical at takeoff", wrong == nil and sees("Fuel remaining") and sees("100%"), wrong)
VAL.fuel = nil run(6) paint()
ck("fuel: gone for more than 5 s it says so", sees("No fuel data"))

-- ------------------------------------------------ the other planes' figures
fresh()
local function fl(ts, t1) return ts .. ",flight,1,300," .. t1 .. ",260,40,6400,6700,0.20,96,93,62,58,,,kill,27,0,\n" end
FS[D .. "models.csv"] = "# Flight Counter 2 models: key,file,rxid,name,created,v1\nM1,skywing 88.bin,48|49,SKYWING 88,2026-09-26,\nM2,carf.bin,1,CARF,2026-09-26,\nM3,extra.bin,2,EXTRA,2026-09-26,\n"
FS["/models/extra.bin"] = "x"
FS[D .. "M2.csv"] = "1794000000,2026-11-01,id,0,CARF | carf.bin\n"
FS[D .. "M3.csv"] = "1794000000,2026-11-01,id,0,EXTRA | extra.bin\n"
FS[D .. "M2_wm.csv"] = fl(1794000000, 200) .. fl(1794000100, 210) .. "17" .. fl(1794000200, 999)     -- a cut date
FS[D .. "M3_wm.csv"] = fl(1794500000, 200) .. "1794500100,flight,1,300,25" .. fl(1794500200, 230)   -- a power cut mid-row
boot("dist") create() run(3) setup() save() fly()
local t = detail(1)
ck("other planes: a damaged row is no flight", t:find("EXTRA|200°", 1, true) ~= nil and t:find("CARF|205°", 1, true) ~= nil, t)
key(KEY_RTN_BREAK) run(1)
plane(B[1], B[2]) setup() for _ = 1, 3 do fly{ t1 = 300 } end
plane(A[1], A[2]) fly()
t = detail(1)
ck("other planes: flights flown since show", t:find("CARF|300°", 1, true) ~= nil, t)

-- ------------------------------------------------ in the air
fresh() fly() detail(1)
ck("in flight: a reading's page is open (test setup)", widget.curView == "detail", widget.curView)
SW.kill = false VAL.rpm = 0 run(2) VAL.rpm = 1500 run(5) SW.trigger = true VAL.rpm = 6700 run(10) paint()
ck("in flight: it gives way to the Flight screen at takeoff", app.M.wmph.phase() == "flight" and widget.curView ~= "detail", widget.curView)
OPENLOG = {}
touch(700, 10) run(0.5) paint()
local r = widget.repL
if r then touch(r.tableX + 10, (widget.repTop or 0) + r.rows[1].y + 4) end
run(5) paint()
local loaded = {}
for _, o in ipairs(OPENLOG) do if o:find("^load ") or o:find("^r ") then loaded[#loaded + 1] = o end end
OPENLOG = nil
ck("in flight: tapping a reading loads nothing", #loaded == 0 and widget.curView ~= "detail", table.concat(loaded, "; "))

fresh{ timer = 1 }                                                          -- a radio busy enough for 4 wakeups a second
TIMERS = { { name = "T", value = 600, start = 600, dir = -1, running = true } }
FDT = 0.25
local stale
fly{ sec = 40, each = function(i) TIMERS[1].value = 600 - i
  VAL.t1, VAL.t2, VAL.rpm, VAL.volt = 200 + i % 9, 210 + i % 7, 5000 + i % 9 * 300, 7.9 - i % 5 / 10     -- every reading moves
  run(0.5, FDT) paint()
  local d = app.M.wmph.P.d
  if i > 5 and app.M.wmph.phase() == "flight" then
    local m, s = tostring(d and d.big or ""):match("(%d+):(%d+)")
    local shown = m and m * 60 + s
    if not shown or math.abs(shown - TIMERS[1].value) > 2 then stale = stale or (i .. ": " .. tostring(d and d.big) .. " for " .. TIMERS[1].value) end
  end end }
ck("in flight: slow wakeups never freeze the time on screen", stale == nil, stale)

print(string.format("\nwm_life: %d failed", fails))
if fails > 0 then error("wm_life: failures") end
