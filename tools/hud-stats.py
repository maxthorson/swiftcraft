import re,sys,statistics as st
rows=[]
for l in open(sys.argv[1],errors='replace'):
    if 'launch: host' in l: print('launch',l[11:23])
    m=re.match(r'\S+ (\S+) .*metal-HUD: ([\d.,-]+)',l)
    if m:
        v=[float(x) for x in m[2].strip(',').split(',') if x]; rows.append((m[1],v))
print('first HUD',rows[0][0],rows[0][1][:7],'last',rows[-1][0],'reports',len(rows))
print('peak metal MB',max(v[1] for _,v in rows),'peak app MB',max(v[2] for _,v in rows))
step=int(sys.argv[2]) if len(sys.argv)>2 else 10
for i in range(0,len(rows),step):
    c=rows[i:i+step]; iv=[x for _,v in c for x in v[3::2]]; g=[x for _,v in c for x in v[4::2]]
    if iv: s=sorted(iv); print(c[0][0][:8],'frames',len(iv),'fps %.1f'%(1000*len(iv)/sum(iv)),'p50 %.1f p95 %.1f max %.0f gpu50 %.1f'%(st.median(iv),s[int(.95*(len(s)-1))],s[-1],st.median(g)),'app %.0fMB'%c[-1][1][2])
