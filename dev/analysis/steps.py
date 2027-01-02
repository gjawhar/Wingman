import csv,glob,os,statistics as st,json
d=os.path.expanduser('~/mnt/SD CARD/logs')
F=json.load(open(os.path.expanduser('~/work/flights.json')))
by={m['name']:m for m in F}
def f(x):
    try: return float(x)
    except: return None
for p in sorted(glob.glob(d+'/SKYWING-88-*.csv')):
    nm=os.path.basename(p)[11:27]
    if nm not in by: continue
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={}
    for i,n in enumerate(h): ix[n]=i
    sf=[x[ix['SF']] for x in rows]; k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    fl=rows[:k]
    rpm=[f(x[ix['ENGINE RPM(r/m)']]) or 0 for x in fl]; thr=[f(x[ix['Throttle']]) or 0 for x in fl]
    ft=[v for v,t in zip(rpm,thr) if t>950 and v>0]
    m=by[nm]; m['full_s']=round(len(ft)*0.27,1); m['rpm_full']=st.median(ft) if len(ft)*0.27>=5 else None
    m['zerofrac']=sum(1 for v in rpm if v==0)/len(rpm)
F=[m for m in F if m['zerofrac']<0.5]
json.dump(F,open(os.path.expanduser('~/work/flights2.json'),'w'))
fs=sorted(m['full_s'] for m in F)
print('full-throttle seconds per flight: min',fs[0],'p5',fs[4],'p10',fs[9],'median',st.median(fs),'flights <5s',sum(1 for x in fs if x<5),'<10s',sum(1 for x in fs if x<10),'<20s',sum(1 for x in fs if x<20))
M=['Lmax','Rmax','spread','rpm_full','rpm_lo','sag','vfr24','vfr9','rssi24','rssi9']
for m in M:
    hist=[];ex=[]
    for fl in F:
        v=fl[m]
        if v is None: continue
        h=hist[-10:]
        if len(h)>=5: ex.append(max(v-max(h),min(h)-v))
        hist.append(v)
    pos=sorted(e for e in ex if e>0)
    rng=[];hist=[]
    for fl in F:
        v=fl[m]
        if v is None: continue
        h=hist[-10:]
        if len(h)>=5: rng.append(max(h)-min(h))
        hist.append(v)
    print('%-9s n %d outside-range %d  exceedances %s  typical 10-flight range %.2f'%(m,len(ex),len(pos),[round(x,2) for x in pos],st.median(rng)))
