import json,os
B=json.load(open('/home/user/ds/blobs.json'))
P='/home/user/ds/project/components'
def ref(dark=None,light=None):
    o={}
    if dark: o['dark']='/_blob/'+B[dark]
    if light: o['light']='/_blob/'+B[light]
    return json.dumps(o)
def screen(name,group,subtitle,items):
    h=sum((h+70) for (_,_,h,_,_,_) in items)+20
    js=[]
    for (title,w,hh,refs,fn,note) in items:
        js.append("E.compare(r,%s,%d,%d,%s,function(d,w,h){%s},%s);"%(json.dumps(title),w,hh,refs,fn,json.dumps(note) if note else 'null'))
    html='<!-- @dsCard group="%s" height=%d width=1680 page subtitle="%s" -->\n<div id="root" class="eds-page"></div>\n<script>\n(function(){var E=window.EthosDS,S=E.screens,F=E.fixtures,r=document.getElementById("root");\n%s\n})();\n</script>\n'%(group,h,subtitle,"\n".join(js))
    os.makedirs(P+'/'+name,exist_ok=True)
    open(P+'/'+name+'/preview.html','w').write(html)
def comp(name,group,height,body,subtitle=''):
    html='<!-- @dsCard group="%s" height=%d subtitle="%s" -->\n<div id="root" class="eds-demo"></div>\n<script>\n(function(){var E=window.EthosDS,C=E.components,S=E.screens,F=E.fixtures,r=document.getElementById("root");\nfunction add(label,w,h,fn){var f=document.createElement("figure");f.className="eds-cell";var c=document.createElement("figcaption");c.textContent=label;f.appendChild(c);r.appendChild(f);E.mount(f,w,h,fn);}\n%s\n})();\n</script>\n'%(group,height,subtitle,body)
    os.makedirs(P+'/'+name,exist_ok=True)
    open(P+'/'+name+'/preview.html','w').write(html)

FC='Screens: Flight Count'; PH='Screens: Plane health (today\'s Wingman)'
screen('FlightCountStandard',FC,'Counter page at 784x294, every state: the 3.1.0 render beside the redraw',[
 ('Counter page, idle',784,294,ref('fc_std_idle','fc_std_idle_day'),'S.counter(d,w,h,F.idle)',None),
 ('Counting (5 s delay, 3 s left)',784,294,ref('fc_std_counting'),'S.counter(d,w,h,F.counting)',None),
 ('Flight just logged',784,294,ref('fc_std_just'),'S.counter(d,w,h,F.just)',None),
 ('Flight log unreadable: dashes, never zeros',784,294,ref('fc_std_error'),'S.counter(d,w,h,F.error)',None),
 ('Install day, 150 earlier flights',784,294,ref('fc_std_day1'),'S.counter(d,w,h,F.day1)',None),
])
screen('FlightCountFullScreen',FC,'Counter page at 800x480 (Ethos full-screen layout)',[
 ('Counter page, idle',800,480,ref('fc_fs_idle','fc_fs_idle_day'),'S.counter(d,w,h,F.idle)','At 800x480 the tile rows and the chart stretch to the taller slot; nothing else moves.'),
 ('Counting (5 s delay, 3 s left)',800,480,ref('fc_fs_counting'),'S.counter(d,w,h,F.counting)',None),
 ('Flight log unreadable',800,480,ref('fc_fs_error'),'S.counter(d,w,h,F.error)',None),
 ('Install day, 150 earlier flights',800,480,ref('fc_fs_day1'),'S.counter(d,w,h,F.day1)',None),
])
screen('FlightCountSmallSlots',FC,'Smaller slots: full width half height, half page, small, tiny',[
 ('Full width, half height',784,152,ref('wide_idle_night'),'S.counter(d,w,h,F.idle)',None),
 ('Half page, idle (12-month strip)',388,152,ref('half_idle_night'),'S.counter(d,w,h,F.idle)',None),
 ('Half page, counting',388,152,ref('half_counting'),'S.counter(d,w,h,F.counting)',None),
 ('Half page, no trigger switch',388,152,ref('half_noswitch'),'S.counter(d,w,h,F.noswitch)',None),
 ('Half page, log unreadable',388,152,ref('half_error'),'S.counter(d,w,h,F.error)',None),
 ('Small (estimated slot)',256,95,ref('small_idle_night'),'S.counter(d,w,h,F.idle)','Small and tiny sizes are estimates; not yet measured on a radio.'),
 ('Tiny (estimated slot)',190,56,ref('tiny_idle_night'),'S.counter(d,w,h,F.idle)',None),
])
screen('PlaneHealthReportHome',PH,'The last flight\'s report is home: standard panel layout and full-screen band layout',[
 ('Report home, standard layout',784,294,ref('full_wingman_night','full_wingman_day'),'S.report(d,w,h,F.report,F.idle)',None),
 ('Report home, full-screen layout',800,480,ref('fullscreen_wingman_night','fullscreen_wingman_day'),'S.report(d,w,h,F.report,F.idle)','A slot 400 px or taller moves the flight facts into a band across the top; the table takes the full width in FONT_L.'),
 ('Wheel on a row (standard)',784,294,ref('full_wingman_focus'),'S.report(d,w,h,F.report,F.idle,{sel:5})','The row highlight shows only while the widget has focus.'),
 ('Wheel on a row (full screen)',800,480,ref('fullscreen_wingman_focus'),'S.report(d,w,h,F.report,F.idle,{sel:4})',None),
 ('Wheel on the count tile (standard)',784,294,ref('full_wingman_focus_counts'),'S.report(d,w,h,F.report,F.idle,{sel:11})',None),
 ('Wheel on the count tile (full screen)',800,480,ref('fullscreen_wingman_focus_counts'),'S.report(d,w,h,F.report,F.idle,{sel:11})',None),
 ('New plane, still learning',784,294,ref('full_wingman_learning'),'S.report(d,w,h,F.learning,F.idle)',None),
])
screen('PlaneHealthCountPage',PH,'The flight count page, opened from the report\'s count tile; its Flight report button goes back',[
 ('Count page (standard)',784,294,ref('full_wingman_counts'),'S.counter(d,w,h,F.idle,{mark:F.mark})',None),
 ('Count page (full screen)',800,480,ref('fullscreen_wingman_counts'),'S.counter(d,w,h,F.idle,{mark:F.mark})',None),
])
screen('PlaneHealthDetail',PH,'Metric detail pages: one metric, timeline, trend strip, buttons',[
 ('Cylinder 2 max temp, flagged',784,294,ref('std_detail_t2'),'S.detail(d,w,h,F.detailT2)','The 3.1.0 render had no trace file, so it shows "No timeline kept"; the redraw shows the timeline the code draws when a trace exists (made-up trace). Both truncate the reading line at 280 px: see Findings.'),
 ('Ground run-up RPM, no run-up value',784,294,ref('full_wingman_detail_runup'),'S.detail(d,w,h,F.detailRunup)',None),
 ('Run-up detail at full screen',800,480,ref('fs_detail_runup'),'S.detail(d,w,h,F.detailRunup)','Today the detail page keeps its 784x294 geometry at 800x480, so the lower part of the screen stays empty: see Findings.'),
])
screen('PlaneHealthLive',PH,'Live pre-flight screen, forced while the live switch is on',[
 ('Live screen (standard)',784,294,ref('std_live','std_live_day'),'S.live(d,w,h,F.live)',None),
 ('Live screen (full screen)',800,480,ref('fs_live'),'S.live(d,w,h,F.live)','Fixed 784x294 geometry today: the lower part stays empty at 800x480 (Findings).'),
])
screen('PlaneHealthPopup',PH,'Post-flight pop-up: a standard Ethos dialog over whatever is on screen',[
 ('Pop-up over the report (standard)',784,294,ref(),'S.report(d,w,h,F.report,F.idle);S.popup(d,w,h,F.popup)','Ethos draws the dialog itself; this shows the words, order and buttons from the 3.1.0 code, not Ethos\'s exact dialog look. The box is taller than a 294 px slot because Ethos opens it over the whole screen.'),
 ('Pop-up over the report (full screen)',800,480,ref(),'S.report(d,w,h,F.report,F.idle);S.popup(d,w,h,F.popup)',None),
])

G='Components'
comp('Tile',G,220,'''add("Today (hero, accent above 0)",128,128,function(d){C.tile(d,0,0,128,128,"Today",3,{sizes:["xxl","xl","lb"],color:d.p.acc,bold:true})});
add("Lifetime with note",156,128,function(d){C.tile(d,0,0,156,128,"Lifetime",254,{sizes:["lb","b","std"],note:"incl. 250 earlier"})});
add("Month",128,104,function(d){C.tile(d,0,0,128,104,"Sep",12,{sizes:["lb","b","std"]})});
add("Unreadable (dashes)",156,104,function(d){C.tile(d,0,0,156,104,"Year",null,{sizes:["lb","b","std"]})});''')
comp('CountTile',G,170,'''add("Standard panel",140,96,function(d){C.countTile(d,{x:0,y:0,w:140,h:96},F.idle,false,false)});
add("Standard, wheel on it",140,96,function(d){C.countTile(d,{x:0,y:0,w:140,h:96},F.idle,true,false)});
add("Full-screen band",164,74,function(d){C.countTile(d,{x:0,y:0,w:164,h:74},F.idle,false,true)});
add("Band, counting",164,74,function(d){var v=Object.assign({},F.idle,{tileStatus:{text:"Counting 5 s",kind:"counting"}});C.countTile(d,{x:0,y:0,w:164,h:74},v,false,true)});''')
comp('StatusLine',G,300,'''var rows=[F.idle.status,F.counting.status,F.just.status,F.counted.status,F.noswitch.status,F.error.status,F.note.status];
add("The counter's status line, every kind (290 px wide, FONT_S)",300,rows.length*34+6,function(d){rows.forEach(function(st,i){C.statusLine(d,4,10+i*34,290,"s",st)})});''')
comp('MonthChart',G,360,'''add("Full page chart",450,250,function(d){C.chart(d,0,0,450,250,F.idle,{title:true,values:true,letters:true,range:true,avg:true})});
add("Logging started this month",450,250,function(d){C.chart(d,0,0,450,250,F.day1,{title:true,values:true,letters:true,range:true,avg:true,earlier:"150 earlier",started:"logging started 9/26/26"})});
add("Half-page strip",368,30,function(d){C.chart(d,0,2,368,26,F.idle,{})});''')
comp('StatusBadge',G,330,'''var W=[["Normal","green"],["Up 33\\u00b0","yellow"],["Down 140","red"],["Limit reached","red"],["Adopted","grey"],["No data","yellow"],["Learning 3 of 5","grey"],["Incomplete","grey"],["Short run-up","grey"],["No run-up","grey"],["Not enough data","grey"],["All clear","green"],["3 changes","red"]];
add("Square + word, FONT_STD; flagged words bold",260,W.length*22+6,function(d){W.forEach(function(x,i){C.badge(d,4,4+i*22,x[0],x[1],"s",x[1]==="yellow"||x[1]==="red")})});''')
comp('Button',G,110,'''add("Detail page buttons",260,40,function(d){C.button(d,{x:4,y:6,w:120,h:28},"Next change",true);C.button(d,{x:136,y:6,w:104,h:28},"Back",false)});
add("Wheel moved to Back",260,40,function(d){C.button(d,{x:4,y:6,w:120,h:28},"Next change",false);C.button(d,{x:136,y:6,w:104,h:28},"Back",true)});''')
comp('ReportButton',G,110,'''add("Counter page header",300,38,function(d){C.reportButton(d,296,4,F.mark,false)});
add("Widget has focus",300,38,function(d){C.reportButton(d,296,4,F.mark,true)});
add("All clear",300,38,function(d){C.reportButton(d,296,4,{text:"All clear",colour:"green"},false)});''')
comp('LiveTile',G,190,'''add("Cylinder",369,130,function(d){C.liveTile(d,0,0,369,130,"Cylinder 1","221\\u00b0","Alarm limit 375\\u00b0")});
add("Voltage 7.9 (green)",369,130,function(d){C.liveTile(d,0,0,369,130,"Voltage","7.9 V","Alarm limit 7.2 V",d.p.acc)});
add("Voltage 7.5 (yellow)",369,130,function(d){C.liveTile(d,0,0,369,130,"Voltage","7.5 V","Alarm limit 7.2 V",d.p.warn)});
add("Voltage 7.3 (red)",369,130,function(d){C.liveTile(d,0,0,369,130,"Voltage","7.3 V","Alarm limit 7.2 V",d.p.bad)});
add("No data",369,130,function(d){C.liveTile(d,0,0,369,130,"Cylinder 2",null,"Alarm limit 375\\u00b0")});''')
comp('Timeline',G,200,'''add("Flagged metric: band, takeoff line, out-of-range stretch thicker in the status colour",620,140,function(d){var x=F.detailT2;C.timeline(d,0,6,500,114,x.plot,x.colour,x.usual)});
add("Flight older than the last five",620,140,function(d){C.timeline(d,0,6,500,114,null)});''')
comp('TrendStrip',G,120,'''add("Last 11 flights, this one flagged yellow",170,60,function(d){var x=F.detailT2;C.trend(d,0,2,56,x.trend,x.range,x.colour)});
add("Flagged and not adopted = hollow",170,60,function(d){var t=F.detailT2.trend.map(function(v,i){return {value:v.value,flagged:i===6||i===7}});C.trend(d,0,2,56,t,F.detailT2.range,"red")});''')
comp('Dialog',G,330,'''add("Post-flight pop-up (Ethos dialog, 540 px wide)",600,300,function(d,w,h){S.popup(d,w,h,F.popup)});''')
print('ok')
