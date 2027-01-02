import json,os
F=json.load(open(os.path.expanduser('~/work/flights2.json')))
S={'Lmax':(15,25),'Rmax':(15,25),'spread':(10,20),'rpm_full':(125,250),'rpm_lo':(125,250),'sag':(.05,.1),'vfr24':(10,20),'vfr9':(10,20),'rssi24':(6,10),'rssi9':(6,10)}
hist={m:[] for m in S}; streak={m:0 for m in S}; pop=0;red=0;n=0;out=[]
for i,f in enumerate(F):
    fl=[]
    for m,(y,r) in S.items():
        v=f[m]
        if v is None: continue
        h=hist[m][-10:]
        if len(h)<5: hist[m].append(v); continue
        dv=max(v-max(h),min(h)-v)
        if dv>=y-1e-9:
            fl.append((m,'R' if dv>=r-1e-9 else 'Y',round(v,2),round(min(h),2),round(max(h),2))); streak[m]+=1
            if streak[m]>=3: hist[m].append(v); streak[m]=0
        else: hist[m].append(v); streak[m]=0
    if i>=5:
        n+=1
        if fl: pop+=1; red+=any(x[1]=='R' for x in fl); out.append((f['name'],fl))
print('popups',pop,'of',n,'with a red',red)
for o in out: print(o)
