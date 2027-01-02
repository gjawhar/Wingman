import csv,glob,os,statistics as st,sys
from datetime import datetime
d=os.path.expanduser('~/mnt/SD CARD/logs')
files=sorted(glob.glob(d+'/SKYWING-88-*.csv'))
hdrs={}
def f(x):
    try: return float(x)
    except: return None
for p in files:
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    hk=tuple(h); hdrs.setdefault(hk,[]).append(os.path.basename(p))
    ix={}
    for i,n in enumerate(h): ix.setdefault(n,[]).append(i)
    def col(n,k=-1):
        if n not in ix: return []
        i=ix[n][k]; return [f(x[i]) if i<len(x) else None for x in rows]
    t=[datetime.strptime(x[0]+' '+x[1],'%Y-%m-%d %H:%M:%S.%f') for x in rows]
    dur=(t[-1]-t[0]).total_seconds()
    dts=[(b-a).total_seconds() for a,b in zip(t,t[1:])]
    rpm=[v for v in col('ENGINE RPM(r/m)') if v is not None]
    L=[v for v in col('LEFT TEMP(°F)') if v is not None]; R=[v for v in col('RIGHT TEMP(°F)') if v is not None]
    vb=[v for v in col('RxBatt(V)') if v is not None]
    sw=[]
    for n in h:
        if n in('SA','SB','SC','SD','SE','SF','SG','SH','SI','SJ') or n.startswith('LS'):
            c=col(n); s=sorted(set(c)-{None})
            if len(s)>1: sw.append('%s:%s>%s'%(n,int(c[0]),int(c[-1])))
    print(os.path.basename(p)[11:30],'n',len(rows),'dur',int(dur),'dt',round(st.median(dts),2),'maxgap',round(max(dts),1),
      'rpm',int(rpm[0]) if rpm else None,int(max(rpm)) if rpm else None,int(rpm[-1]) if rpm else None,
      'L',int(max(L)) if L else None,'R',int(max(R)) if R else None,'vb',min(vb) if vb else None, st.median(vb) if vb else None,' '.join(sw))
print(len(hdrs),'header variants')
for k,v in hdrs.items(): print(len(v),v[0],len(k))
