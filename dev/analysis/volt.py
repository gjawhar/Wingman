import csv,glob,os,statistics as st,json
d=os.path.expanduser('~/mnt/SD CARD/logs')
ok={m['name'] for m in json.load(open(os.path.expanduser('~/work/flights2.json')))}
R=[]
for p in sorted(glob.glob(d+'/SKYWING-88-*.csv')):
    nm=os.path.basename(p)[11:27]
    if nm not in ok: continue
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={n:i for i,n in enumerate(h)}
    sf=[x[ix['SF']] for x in rows]; k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    v=[]
    for x in rows[:k]:
        try:
            a=float(x[ix['RxBatt(V)']])
            if a>3.7: v.append(a)
        except: pass
    n=len(v); s=st.median(v[:40]); e=st.median(v[-40:])
    R.append((nm,max(v),min(v),round(max(v)-min(v),2),round(s-e,2),round(st.median(v)-min(v),2)))
def q(a,p): a=sorted(a); return a[min(len(a)-1,int(p*len(a)))]
for name,i in (('top',1),('bottom',2),('top-bottom',3),('start-to-end drift',4),('typical-to-bottom',5)):
    a=[r[i] for r in R]; print('%-20s min %.2f p10 %.2f median %.2f p90 %.2f max %.2f'%(name,min(a),q(a,.1),st.median(a),q(a,.9),max(a)))
print('largest top-bottom:',sorted(R,key=lambda r:-r[3])[:5])
print('last 4:',R[-4:])
