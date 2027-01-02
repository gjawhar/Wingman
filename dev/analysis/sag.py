import csv,glob,os,statistics as st,json
d=os.path.expanduser('~/mnt/SD CARD/logs')
ok={m['name'] for m in json.load(open(os.path.expanduser('~/work/flights2.json')))}
def f(x):
    try: return float(x)
    except: return None
one=[];four=[];cur=[];vhi=[];vlo=[];chg=[];big=[]
for p in sorted(glob.glob(d+'/SKYWING-88-*.csv')):
    nm=os.path.basename(p)[11:27]
    if nm not in ok: continue
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={n:i for i,n in enumerate(h)}
    sf=[x[ix['SF']] for x in rows]; k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    fl=rows[:k]
    v=[f(x[ix['RxBatt(V)']]) for x in fl]
    cc=[n for n in h if 'CUR' in n]
    I=[sum((f(x[ix[n]]) or 0) for n in cc) for x in fl]
    ok_=[a is not None and a>3.7 for a in v]
    # local baseline: median of +-37 samples (~10 s each side)
    dips=[];W=37
    for i in range(len(v)):
        if not ok_[i]: dips.append(0); continue
        w=sorted(a for a,b in zip(v[max(0,i-W):i+W+1],ok_[max(0,i-W):i+W+1]) if b)
        dips.append(w[len(w)//2]-v[i])
    one.append(max(dips)); four.append(max(min(dips[i:i+4]) for i in range(len(dips)-4)))
    cur.append(max(I))
    thr=sorted(I)[int(.98*len(I))]
    # detrend not applied here; use dips instead
    dh=[dp for dp,b in zip(dips,I) if b>=thr]; dl=[dp for dp,b in zip(dips,I) if b<=1.0]
    vhi.append(st.mean(dh)); vlo.append(st.mean(dl) if dl else 0)
    ch=[i for i in range(1,len(v)) if v[i]!=v[i-1]]; gaps=[(b-a)*0.27 for a,b in zip(ch,ch[1:])]
    chg.append(min(gaps) if gaps else 9); big.append((round(max(dips),2),nm,round(max(I),1)))
def q(a,p): a=sorted(a); return a[min(len(a)-1,int(p*len(a)))]
for name,a in (('dip single reading',one),('dip held ~1 s',four),('peak total servo current A',cur),('avg dip at top-2% current',vhi),('avg dip at low current',vlo)):
    print('%-28s min %.2f median %.2f p90 %.2f max %.2f'%(name,min(a),st.median(a),q(a,.9),max(a)))
print('fastest voltage refresh seen (s):',min(chg),'median of per-flight fastest',st.median(chg))
print('biggest dips:',sorted(big,reverse=True)[:6]); print('current columns',cc)
import json
json.dump(one,open('sag_one.json','w'))
hist=[];ex=[]
for v in one:
    h=hist[-10:]
    if len(h)>=5: ex.append(round(max(v-max(h),min(h)-v),2))
    hist.append(v)
print('sag(single) exceedances beyond last-10 range:',sorted(e for e in ex if e>0),'typical 10-flight range',st.median([max(one[i-10:i])-min(one[i-10:i]) for i in range(10,len(one))]))
