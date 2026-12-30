import re, math
S=[];P=[];F=[]
for l in open('/tmp/log.txt',errors='replace'):
    m=re.search(r'ZRSTEP (\d+) (\S+) (\S+) (\d+)',l);  S+= [(int(m[1]),float(m[2]),float(m[3]),int(m[4]))] if m else []
    m=re.search(r'ZRPOS (\d+) (\S+) (\S+) (\S+) (\S+) (\S+)',l); P+=[(int(m[1]),m[4],int(float(m[5])),m[6])] if m else []
    m=re.search(r'ZRFIX (\d+)',l); F+=[int(m[1])] if m else []
q=lambda a,p: sorted(a)[int(len(a)*p)] if a else None
G=[]
print('steps',len(S),'readings',len(P),'reading gap ms p50/p95',q([b[0]-a[0] for a,b in zip(P,P[1:])],.5),q([b[0]-a[0] for a,b in zip(P,P[1:])],.95),'age p50',q([p[2] for p in P],.5),'speed sample',[p[1] for p in P[20:23]])
print('fix answer ms p50/p95',q(F,.5),q(F,.95)); print('step setting ms',sorted(set(s[3] for s in S)))
cx=111320*math.cos(math.radians(34))
def along(a,b):
    y=(a-34)*111320; x=(b-71.5)*cx; ry=.0027*111320
    return (y,abs(x)) if y<ry-1 and x<3 else (ry+x,abs(y-ry))
A=[(t,*along(a,b)) for t,a,b,_ in S]
mv=[(t,s,d) for t,s,d in A if 40<s<760]
sp=[];gap=[b[0]-a[0] for a,b in zip(mv,mv[1:])]
i=0
for j in range(len(mv)):
    while mv[j][0]-mv[i][0]>400: i+=1
    if mv[j][0]-mv[i][0]>250: sp.append((mv[j][1]-mv[i][1])/((mv[j][0]-mv[i][0])/1000))
print('shown speed m/s (true 11.1) p1/p50/p99',[round(q(sp,x),1) if sp else None for x in(.01,.5,.99)],'step gap ms p50/p95/max',q(gap,.5),q(gap,.95),max(gap or [0]),'off line max m',round(max([d for _,_,d in mv] or [0]),2))
print('backwards max m',round(max([a[1]-b[1] for a,b in zip(mv,mv[1:])] or [0]),2))
# timeline: every reading, and the shown place just before the next one
t0=A[0][0] if A else 0; k=0
for l in open('/tmp/log.txt',errors='replace'):
    m=re.search(r'ZRPOS (\d+) (\S+) (\S+)',l)
    if m: G.append(tuple(round(x,1) for x in along(float(m[2]),float(m[3]))))
for n,p in enumerate(P):
    nx=P[n+1][0] if n+1<len(P) else p[0]+1000
    w=[a for a in A if p[0]<=a[0]<nx]
    print('TL',p[0]-t0,'spd',p[1][:4],'age',p[2],'acc',p[3][:4],'gps',G[n],'shown',round(w[0][1],1) if w else '-','->',round(w[-1][1],1) if w else '-','steps',len(w))
