import csv,glob,os,statistics as st,json
d=os.path.expanduser('~/mnt/SD CARD/logs')
files=sorted(glob.glob(d+'/SKYWING-88-*.csv'))
DT=0.27
def f(x):
    try: return float(x)
    except: return None
def runs(mask):
    best=0;cur=0;n=0
    for m in mask:
        if m:
            cur+=1
            if cur==1:n+=1
            best=max(best,cur)
        else: cur=0
    return best,n
def rollmin(a,w): return [min(a[i:i+w]) for i in range(0,max(1,len(a)-w+1))]
def rollmax(a,w): return [max(a[i:i+w]) for i in range(0,max(1,len(a)-w+1))]
F=[]
upd={}
for p in files:
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={}
    for i,n in enumerate(h): ix[n]=i   # last occurrence
    def col(n,rs): 
        i=ix[n]; return [f(x[i]) for x in rs]
    sf=[x[ix['SF']] for x in rows]
    k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    haskill = k<len(rows)
    fl=rows[:k]
    if len(fl)<200: 
        print('skip',os.path.basename(p),len(fl)); continue
    rpm=[v or 0 for v in col('ENGINE RPM(r/m)',fl)]
    L=[v for v in col('LEFT TEMP(°F)',fl)]; R=[v for v in col('RIGHT TEMP(°F)',fl)]
    vb=[v for v in col('RxBatt(V)',fl)]
    blanks=sum(1 for v in vb if v is None)+sum(1 for v in L if v is None)
    L=[v or 0 for v in L];R=[v or 0 for v in R];vbc=[v for v in vb if v is not None and v>3.7]
    v24=[v for v in col('VFR 2.4G(%)',fl) if v is not None]; v9=[v for v in col('VFR 900M(%)',fl) if v is not None]
    r24=[v for v in col('RSSI 2.4G(dB)',fl) if v is not None]; r9=[v for v in col('RSSI 900M(dB)',fl) if v is not None]
    post=rows[k:]
    pL=max([f(x[ix['LEFT TEMP(°F)']]) or 0 for x in post],default=0); pR=max([f(x[ix['RIGHT TEMP(°F)']]) or 0 for x in post],default=0)
    z_long,z_n=runs([v==0 for v in rpm])
    run=[v for v in rpm if v>1000]
    # update cadence
    for name,a in (('rpm',rpm),('Ltemp',L),('vbatt',vb),('vfr24',col('VFR 2.4G(%)',fl)),('rssi24',col('RSSI 2.4G(dB)',fl))):
        ch=sum(1 for x,y in zip(a,a[1:]) if x!=y); upd.setdefault(name,[]).append(len(a)*DT/max(1,ch))
    lo72,_=runs([ (v is not None and 3.7<v<7.2) for v in vb])
    hi375,_=runs([max(a,b)>375 for a,b in zip(L,R)])
    m=dict(name=os.path.basename(p)[11:27],dur=round(len(fl)*DT),kill=haskill,post=round(len(post)*DT),
      Lmax=max(L),Rmax=max(R),spread=max(R)-max(L),Lmax_s=max(rollmin(L,4)),Rmax_s=max(rollmin(R,4)),
      rpm_raw=max(rpm),rpm_hi=max(rollmin(rpm,4)),rpm_lo=min(rollmax(run,4)) if len(run)>8 else None,
      zero_long=round(z_long*DT,1),zero_n=z_n,
      v_start=st.median(vbc[:20]),v_med=st.median(vbc),v_min=min(vbc),v_min_s=min(rollmax(vbc,3)),
      vfr24=min(v24) if v24 else None,vfr9=min(v9) if v9 else None,rssi24=min(r24) if r24 else None,rssi9=min(r9) if r9 else None,
      vfr24_lt80=sum(1 for v in v24 if v<80),vfr9_lt80=sum(1 for v in v9 if v<80),
      lo72=round(lo72*DT,1),hi375=round(hi375*DT,1),blanks=blanks,postL=pL,postR=pR,day=os.path.basename(p)[11:21])
    m['sag']=round(m['v_med']-m['v_min_s'],2); m['sag_raw']=round(m['v_med']-m['v_min'],2)
    F.append(m)
json.dump(F,open(os.path.expanduser('~/work/flights.json'),'w'))
print('flights',len(F),'with ignition kill',sum(1 for m in F if m['kill']))
def q(a,p): a=sorted(a); return a[min(len(a)-1,int(p*len(a)))]
print('update interval s (median over flights):',{k:round(st.median(v),2) for k,v in upd.items()})
for key in ['dur','post','Lmax','Rmax','spread','rpm_raw','rpm_hi','rpm_lo','sag','sag_raw','v_start','v_min','vfr24','vfr9','rssi24','rssi9','zero_long','lo72','hi375']:
    a=[m[key] for m in F if m[key] is not None]
    print('%-9s min %7.2f p5 %7.2f med %7.2f p95 %7.2f max %7.2f'%(key,min(a),q(a,.05),st.median(a),q(a,.95),max(a)))
print('flights with RPM zero run before kill:',sum(1 for m in F if m['zero_n']>0),'longest s',max(m['zero_long'] for m in F))
print('rpm raw-sustained diff >300:',[(m['name'],m['rpm_raw'],m['rpm_hi']) for m in F if m['rpm_raw']-m['rpm_hi']>300])
print('Lmax raw vs sustained differ:',sum(1 for m in F if m['Lmax']!=m['Lmax_s']),'Rmax',sum(1 for m in F if m['Rmax']!=m['Rmax_s']))
print('post-kill temp higher than flight max: L',sum(1 for m in F if m['postL']>m['Lmax']),'R',sum(1 for m in F if m['postR']>m['Rmax']))
print('lo72>=3s:',[(m['name'],m['lo72'],m['v_min'],m['v_med']) for m in F if m['lo72']>=3], 'any below 7.2:',[(m['name'],m['lo72'],m['v_min']) for m in F if m['lo72']>0])
print('live color at start: green',sum(1 for m in F if m['v_start']>=7.6),'yellow',sum(1 for m in F if 7.4<=m['v_start']<7.6),'red',sum(1 for m in F if m['v_start']<7.4))
print('blank cells total',sum(m['blanks'] for m in F))
# change replay
steps={'Lmax':(15,25),'Rmax':(15,25),'spread':(10,20),'rpm_hi':(125,250),'sag':(.1,.2),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
for rule in ('A','B'):
    tot={k:[0,0] for k in steps}; pop=0; reds=[]
    for i,m in enumerate(F):
        if i<5: continue
        hist=F[max(0,i-10):i]; any_=False
        for k,(y,r) in steps.items():
            hv=[h[k] for h in hist if h[k] is not None]
            if m[k] is None or len(hv)<5: continue
            med=st.median(hv); sig=1.4826*st.median([abs(v-med) for v in hv])
            dv=abs(m[k]-med)
            ty,tr=(y,r) if rule=='A' else (max(y,2*sig),max(r,3*sig))
            if dv>=tr: tot[k][1]+=1; any_=True; reds.append((m['name'],k,round(m[k],2),round(med,2)))
            elif dv>=ty: tot[k][0]+=1; any_=True
        pop+=any_
    print('RULE',rule,'popups',pop,'of',len(F)-5,'yellow/red per metric',tot)
    if rule=='B': print('reds B:',reds)
# sigma per metric overall (flight-to-flight)
for k in steps:
    a=[m[k] for m in F if m[k] is not None]; d=[abs(b-c) for b,c in zip(a,a[1:])]
    print(k,'median flight-to-flight abs change',round(st.median(d),2),'p90',round(q(d,.9),2))
# day pattern
from collections import defaultdict
dd=defaultdict(list)
for m in F: dd[m['day']].append(m)
first=[x[0] for x in dd.values() if len(x)>1]; later=[y for x in dd.values() for y in x[1:]]
print('first flight of day vs later: Rmax',st.median([m['Rmax'] for m in first]),st.median([m['Rmax'] for m in later]),'Lmax',st.median([m['Lmax'] for m in first]),st.median([m['Lmax'] for m in later]),'v_start',st.median([m['v_start'] for m in first]),st.median([m['v_start'] for m in later]))
print('v_start by flight-of-day index:',[(i+1,round(st.median([x[i]['v_start'] for x in dd.values() if len(x)>i]),2)) for i in range(6)])
