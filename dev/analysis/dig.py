import csv,glob,os,statistics as st
from collections import Counter
d=os.path.expanduser('~/mnt/SD CARD/logs')
files=sorted(glob.glob(d+'/SKYWING-88-*.csv'))
def f(x):
    try: return float(x)
    except: return None
zr=[];zthr=[];zprev=[];rows_out=[]
for p in files:
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={}
    for i,n in enumerate(h): ix[n]=i
    sf=[x[ix['SF']] for x in rows]; k=len(rows)
    for i in range(len(rows)-1,0,-1):
        if sf[i]=='1' and sf[i-1]!='1': k=i;break
    fl=rows[:k]
    if len(fl)<200: continue
    rpm=[f(x[ix['ENGINE RPM(r/m)']]) or 0 for x in fl]; thr=[f(x[ix['Throttle']]) or 0 for x in fl]
    L=[f(x[ix['LEFT TEMP(°F)']]) or 0 for x in fl]; R=[f(x[ix['RIGHT TEMP(°F)']]) or 0 for x in fl]
    sb=Counter(x[ix['SB']] for x in fl).most_common(1)[0][0]; sc=Counter(x[ix['SC']] for x in fl).most_common(1)[0][0]; se=Counter(x[ix['SE']] for x in fl).most_common(1)[0][0]
    ft=[v for v,t in zip(rpm,thr) if t>950 and v>0]
    i=0
    while i<len(rpm):
        if rpm[i]==0:
            j=i
            while j<len(rpm) and rpm[j]==0: j+=1
            zr.append((j-i)*0.27); zthr.append(st.median(thr[i:j])); zprev.append(rpm[i-1] if i>0 else -1)
            i=j
        else: i+=1
    nz=[v for v in rpm if v>0]
    rows_out.append((os.path.basename(p)[11:27],sb,sc,se,int(max(thr)),round(sum(1 for t in thr if t>950)/len(thr),2),int(st.median(ft)) if len(ft)>8 else None,int(sorted(ft)[int(.9*len(ft))]) if len(ft)>8 else None,int(max(rpm)),int(st.median(L)),int(st.median(R)),int(max(L)),int(max(R)),round(sum(1 for v in rpm if v==0)/len(rpm),2)))
print('name sb sc se thrmax fracFull rpmFullMed rpmFullP90 rpmMax Lmed Rmed Lmax Rmax zeroFrac')
for r in rows_out: print(*r)
print('zero runs n',len(zr),'<=0.6s',sum(1 for z in zr if z<=0.6),'0.6-2s',sum(1 for z in zr if 0.6<z<=2),'2-10s',sum(1 for z in zr if 2<z<=10),'>10s',sum(1 for z in zr if z>10))
long=[(round(z,1),int(t),int(p)) for z,t,p in zip(zr,zthr,zprev) if z>2]
print('long zero runs (sec, median throttle, rpm before):',long[:60])
print('throttle median during short zeros:',st.median([t for z,t in zip(zr,zthr) if z<=2]))
