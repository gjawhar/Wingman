import csv,glob,os,json
from collections import Counter
d=os.path.expanduser('~/mnt/SD CARD/logs')
F=json.load(open('flights2.json')); one=json.load(open('sag_one.json'))
for m,s in zip(F,one): m['sag1']=s
by={m['name']:m for m in F}
for p in sorted(glob.glob(d+'/SKYWING-88-*.csv')):
    nm=os.path.basename(p)[11:27]
    if nm not in by: continue
    c=Counter()
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); i=h.index('SB')
        for x in r:
            if len(x)>i: c[x[i]]+=1
    by[nm]['sb']=c.most_common(1)[0][0]
json.dump(F,open('flights3.json','w'))
S={'Lmax':(15,25),'Rmax':(15,25),'spread':(10,20),'rpm_full':(125,250),'sag1':(.05,.1),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
def sim(permode):
    hist={};streak={};pop=0;red=0;n=0;out=[]
    for i,f in enumerate(F):
        key=f['sb'] if permode else 'all'; fl=[]; learning=False
        for m,(y,r) in S.items():
            v=f[m]
            if v is None: continue
            H=hist.setdefault((key,m),[]); h=H[-10:]
            if len(h)<5: H.append(v); learning=True; continue
            dv=max(v-max(h),min(h)-v)
            if dv>=y-1e-9:
                fl.append((m,'R' if dv>=r-1e-9 else 'Y')); streak[(key,m)]=streak.get((key,m),0)+1
                if streak[(key,m)]>=3: H.append(v); streak[(key,m)]=0
            else: H.append(v); streak[(key,m)]=0
        if not learning or fl:
            n+=1
            if fl: pop+=1; red+=any(x[1]=='R' for x in fl); out.append((f['name'],f['sb'],fl))
    return pop,red,n,out
for pm in (False,True):
    p,r,n,o=sim(pm); print('per-mode' if pm else 'single history','popups',p,'red',r,'evaluated',n)
    for x in o: print('  ',x)
print('modes',Counter(m['sb'] for m in F))
