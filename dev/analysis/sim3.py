import json,os
F=json.load(open(os.path.expanduser('~/work/flights.json')))
F=[m for m in F if m['rpm_hi']>3000 and m['Lmax']>200 or True]
F=[m for m in F if not (m['name']=='2016-06-29-14-13')]
S={'Lmax':(15,25),'Rmax':(15,25),'spread':(10,20),'rpm_hi':(125,250),'sag':(.1,.2),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
def sim(mode,k=3):
    hist={m:[] for m in S}; streak={m:0 for m in S}; pop=0; n=0
    for i,f in enumerate(F):
        a=False
        for m,(y,r) in S.items():
            v=f[m]
            if v is None: continue
            h=hist[m][-10:]
            if len(h)<5: hist[m].append(v); continue
            dv=max(v-max(h),min(h)-v)
            if dv>=y:
                a=True; streak[m]+=1
                if mode=='absorb' or (mode=='auto' and streak[m]>=k): hist[m].append(v); streak[m]=0
            else: hist[m].append(v); streak[m]=0
        if i>=5: n+=1; pop+=a
    return pop,n
print('absorb immediately',sim('absorb'))
print('never accepted',sim('never'))
for k in (2,3,5): print('auto after',k,sim('auto',k))
