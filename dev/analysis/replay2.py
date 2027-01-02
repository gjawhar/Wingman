import csv,glob,os,statistics as st,json
from collections import Counter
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
    L=[f(x[ix['LEFT TEMP(°F)']]) or 0 for x in fl]; R=[f(x[ix['RIGHT TEMP(°F)']]) or 0 for x in fl]
    ft=[v for v,t in zip(rpm,thr) if t>950 and v>0]
    m=by[nm]; m['Lmed']=st.median(L); m['Rmed']=st.median(R); m['spread_med']=st.median([b-a for a,b in zip(L,R)])
    m['rpm_full']=st.median(ft) if len(ft)>20 else None
    m['sb']=Counter(x[ix['SB']] for x in fl).most_common(1)[0][0]
    m['zerofrac']=sum(1 for v in rpm if v==0)/len(rpm)
    zs=[];i=0
    while i<len(rpm):
        if rpm[i]==0:
            j=i
            while j<len(rpm) and rpm[j]==0:j+=1
            zs.append((j-i)*0.27); i=j
        else:i+=1
    m['glitch_max']=max([z for z in zs if z<=10],default=0)
F=[m for m in F if m['zerofrac']<0.5]
print('flights used',len(F),'max glitch zero run s',max(m['glitch_max'] for m in F))
def sim(steps,rule):
    tot={k:[0,0] for k in steps}; pop=0;redpop=0
    for i,m in enumerate(F):
        if i<5: continue
        hist=F[max(0,i-10):i]; a=False;rd=False
        for k,(y,r) in steps.items():
            hv=[h[k] for h in hist if h[k] is not None]
            if m[k] is None or len(hv)<5: continue
            med=st.median(hv); sig=1.4826*st.median([abs(v-med) for v in hv])
            if rule=='A': dv=abs(m[k]-med); ty,tr=y,r
            elif rule=='B': dv=abs(m[k]-med); ty,tr=max(y,2*sig),max(r,3*sig)
            else: dv=max(m[k]-max(hv),min(hv)-m[k]); ty,tr=y,r   # beyond last-10 range by step
            if dv>=tr: tot[k][1]+=1;a=True;rd=True
            elif dv>=ty: tot[k][0]+=1;a=True
        pop+=a;redpop+=rd
    return pop,redpop,tot
n=len(F)-5
S1={'Lmax':(15,25),'Rmax':(15,25),'spread':(10,20),'rpm_hi':(125,250),'sag':(.1,.2),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
S2={'Lmed':(15,25),'Rmed':(15,25),'spread_med':(10,20),'rpm_full':(125,250),'sag':(.1,.2),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
for nm,S in (('peaks',S1),('medians+fullthrottle',S2)):
    for rule in 'ABC':
        p,rp,t=sim(S,rule); print(nm,'rule',rule,'popups %d/%d (%d%%) red %d'%(p,n,100*p/n,rp),t)
for k in ['Lmax','Lmed','Rmax','Rmed','spread','spread_med','rpm_hi','rpm_full']:
    a=[m[k] for m in F if m[k] is not None]; dd=sorted(abs(b-c) for b,c in zip(a,a[1:]))
    print(k,'f2f change median',round(st.median(dd),1),'p90',round(dd[int(.9*len(dd))],1))
print('SB=1 flights',sum(1 for m in F if m['sb']=='1'),'rpm_hi med',st.median([m['rpm_hi'] for m in F if m['sb']=='1']),'vs',st.median([m['rpm_hi'] for m in F if m['sb']!='1']),'Lmax',st.median([m['Lmax'] for m in F if m['sb']=='1']),'vs',st.median([m['Lmax'] for m in F if m['sb']!='1']))
import itertools
mo={}
for m in F: mo.setdefault(m['name'][:7],[]).append(m)
for k,v in mo.items(): print(k,len(v),'Rmed',st.median([x['Rmed'] for x in v]),'Lmed',st.median([x['Lmed'] for x in v]),'rpm_full',st.median([x['rpm_full'] for x in v if x['rpm_full']]),'vfr24',st.median([x['vfr24'] for x in v]),'rssi24',st.median([x['rssi24'] for x in v]))
