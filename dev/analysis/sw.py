import csv,glob,os
d=os.path.expanduser('~/mnt/SD CARD/logs')
for p in sorted(glob.glob(d+'/SKYWING-88-2026-1*.csv'))[:6]+sorted(glob.glob(d+'/SKYWING-88-2026-08-03-16-26*.csv')):
    with open(p,newline='',encoding='utf-8',errors='replace') as fh:
        r=csv.reader(fh); h=next(r); rows=[x for x in r if len(x)>10]
    ix={n:i for i,n in enumerate(h)}
    def ch(n):
        i=ix[n]; out=[]; prev=None
        for k,x in enumerate(rows):
            if x[i]!=prev: out.append((k,x[i])); prev=x[i]
        return out
    rpm=[float(x[ix['ENGINE RPM(r/m)']] or 0) for x in rows]
    lastrun=max(k for k,v in enumerate(rpm) if v>500)
    first0=next((k for k,v in enumerate(rpm) if v==0),None)
    L=[float(x[ix['LEFT TEMP(°F)']] or 0) for x in rows]; R=[float(x[ix['RIGHT TEMP(°F)']] or 0) for x in rows]
    print(os.path.basename(p)[11:30],'n',len(rows),'SF',ch('SF')[:4],'SA',ch('SA')[:4],'LS7',ch('LS7')[:4],'LS2',ch('LS2')[:5],'LS3',ch('LS3')[:5],'lastrun',lastrun,'first0',first0,
      'Lmax@',L.index(max(L)),'Rmax@',R.index(max(R)),'thr_end',[x[ix['Throttle']] for x in rows[-3:]],'rpm tail',[int(v) for v in rpm[lastrun-12:lastrun+3:3]])
