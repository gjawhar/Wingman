import csv,glob,os,statistics as st,json
d=os.path.expanduser('~/mnt/SD CARD/logs')
ok={m['name'] for m in json.load(open(os.path.expanduser('~/work/flights2.json')))}
tot=[];lng=[];cnt=[]
for p in sorted(glob.glob(d+'/SKYWING-88-*.csv')):
    nm=os.path.basename(p)[11:27]
    if nm not in ok: continue
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={n:i for i,n in enumerate(h)}
    sf=[x[ix['SF']] for x in rows]; k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    thr=[float(x[ix['Throttle']] or 0) for x in rows[:k]]
    best=cur=0;runs=[]
    for t in thr:
        if t>950: cur+=1
        else:
            if cur: runs.append(cur*0.27)
            cur=0
    if cur: runs.append(cur*0.27)
    tot.append(sum(runs)); lng.append(max(runs,default=0)); cnt.append(sum(1 for x in runs if x>=10))
n=len(tot)
print('flights',n)
print('total full throttle: >=10s',sum(1 for x in tot if x>=10),'median',round(st.median(tot)),'min',round(min(tot),1),'max',round(max(tot)))
print('longest continuous: median',round(st.median(lng),1),'max',round(max(lng),1),'>=10s',sum(1 for x in lng if x>=10),'>=5s',sum(1 for x in lng if x>=5),'>=3s',sum(1 for x in lng if x>=3),'>=2s',sum(1 for x in lng if x>=2))
print('runs >=10s per flight: median',st.median(cnt),'total',sum(cnt))
