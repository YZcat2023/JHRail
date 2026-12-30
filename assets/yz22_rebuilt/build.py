"""Independent YZ22 mesh generator. Python 3 + NumPy. Arguments: age, seed."""
from pathlib import Path
from math import sin,cos,pi
import numpy as np
import sys,json,struct,shutil
root=Path(__file__).parent
age=float(sys.argv[1]) if len(sys.argv)>1 else .48
seed=int(sys.argv[2]) if len(sys.argv)>2 else 30880
materials=[
 ('Enamel','24583e',0,.34),('Ivory','ead598',0,.42),('Roof','bebdab',.08,.62),
 ('Seal','242727',0,.82),('Sash','aba897',.64,.37),('Glass','56726f',0,.1),
 ('Chassis','363333',.35,.66),('Tread','939292',.84,.31),('Seat','244739',0,.39),
 ('Cast iron','57504a',.56,.62),('Interior','d6ccb1',0,.65),('Linoleum','733f36',0,.48),('Bronze','a58a63',.55,.39),('Wood','69432a',0,.44)]
def build(L):
 parts={}
 N=[24,12,8][L]
 group='Body'
 def face(m,a,b,c,d=None):
  v=parts.setdefault((group,m),[])
  v.extend([a,b,c])
  if d is not None:v.extend([a,c,d])
 def box(m,x,y,z,w,h,l):
  # Split the end faces into narrow strips before rounding.
  if group=='Body' and y>1.1 and abs(z)+l/2>11.74 and abs(x)+w/2>1.54:
   if l>.16:
    e=np.sign(z)
    box(m,x,y,z-e*.06,w,h,l-.12)
    for j in range(6):box(m,x,y,z+e*(l/2-.11+.02*j),w,h,.02)
    return
   if w>.16:
    e=np.sign(x)
    box(m,x-e*.06,y,z,w-.12,h,l)
    for j in range(6):box(m,x+e*(w/2-.11+.02*j),y,z,.02,h,l)
    return
  a=[(x+i*w/2,y+j*h/2,z+k*l/2) for k in (-1,1) for j in (-1,1) for i in (-1,1)]
  for f in [(0,2,3,1),(4,5,7,6),(0,4,6,2),(1,3,7,5),(0,1,5,4),(2,6,7,3)]:
   face(m,*(a[i] for i in f))
 def bridge(m,a,b):
  for i in range(len(a)):face(m,a[i-1],a[i],b[i],b[i-1])
 def tube(m,a,b,r,n=0):
  a,b=np.array(a),np.array(b)
  v=b-a
  v=v/np.linalg.norm(v)
  u=np.cross(v,[0,1,0] if abs(v[1])<.9 else [1,0,0])
  u/=np.linalg.norm(u)
  t=np.arange(n or N)*2*pi/(n or N)
  q=r*(np.outer(np.cos(t),u)+np.outer(np.sin(t),np.cross(v,u)))
  bridge(m,a+q,b+q)
  for i in range(len(q)):
   face(m,a,a+q[i],a+q[i-1])
   face(m,b,b+q[i-1],b+q[i])
 def ring(x,y,z,w,h,r):
  return [(x,y+j*(h/2-r)+r*sin(t),z+i*(w/2-r)+r*cos(t))
   for k,(i,j) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)])
   for t in np.linspace(k*pi/2,(k+1)*pi/2,[8,4,2][L])]
 def pad(m,x,y,z,w,h,l,r):
  # Rounded rectangular cross sections swept over both rolled edges.
  sections=[]
  for side in (-1,1):
   for t in np.linspace(0,pi/2,4 if not L else 2):
    a=t if side>0 else pi/2-t
    d=r*(1-cos(a))
    rr=r+.008-d
    sections.append([(x+b,y+c,z+side*(l/2-r+r*sin(a))) for _,c,b in ring(0,0,0,w-2*d,h-2*d,rr)])
  for a,b in zip(sections,sections[1:]):bridge(m,a,b)
  for end in (0,-1):
   q=sections[end]
   for i in range(len(q)):face(m,(x,y,q[i][2]),q[i-1],q[i])
 def window(s,z,w,door=False):
  y=2.64
  def outline(x,d):
   return ring(s*x,y,z,w-2*d,1.08-2*d,max(.018,.09-d))
  outer=outline(1.55,0)
  corners=[(x,y+np.sign(b-y)*.54,z+np.sign(c-z)*w/2) for x,b,c in outer]
  for i in range(len(outer)):
   if corners[i]==corners[i-1]:face(0,corners[i],outer[i],outer[i-1])
  prev=outer
  for m,x,d in [(3,1.563,.017),(4,1.568,.032),(4,1.54,.048),(3,1.479,.052)]:
   if L==2 and x>1.55:continue
   nxt=outline(x,d)
   bridge(m,prev,nxt)
   prev=nxt
  for i in range(len(prev)):face(5,(s*1.479,y,z),prev[i-1],prev[i])
  if not door:
   box(4,s*1.51,2.61,z,.065,.054,w-.08)
   if L==0:
    for side in (-1,1):
     box(4,s*1.523,2.89,z+side*(w/2-.062),.042,.49,.023)
    box(3,s*1.54,2.575,z,.01,.012,w-.09)
    box(4,s*1.546,2.59,z,.022,.031,.11)
 box(6,0,1.11,0,3.04,.18,23.5)
 box(11,0,1.22,0,2.99,.05,23.42)
 for s in (-1,1):
  for low,hi,m in [(1.11,2,0),(2,2.1,1),(3.18,3.245,0),(3.245,3.295,1),(3.295,3.57,0)]:
   box(m,s*1.514,(low+hi)/2,0,.072,hi-low,21.1)
  last=-10.55
  for j in range(15):
   z=(j-7)*1.395
   w=.78 if j in (0,14) else 1.1
   gap=z-w/2-last
   box(0,s*1.514,2.64,last+gap/2,.072,1.08,gap)
   window(s,z,w)
   last=z+w/2
  box(0,s*1.514,2.64,(last+10.55)/2,.072,1.08,10.55-last)
  if L<2:
   for y in (1.4,1.73,3.45,3.56):
    tube(0 if y<3.5 else 2,(s*1.548,y,-10.55),(s*1.548,y,10.55),.018,10 if not L else 5)
  for e in (-1,1):
   z=e*11.15
   window(s,z,.53,True)
   for y,h in [(1.605,.99),(3.375,.39)]:box(0,s*1.514,y,z,.072,h,1.2)
   for k in (-1,1):
    box(0,s*1.514,2.64,z+k*.4325,.072,1.08,.335)
    box(3,s*1.552,2.29,z+k*.422,.009,2.32,.014)
    if L<2:
     a=z+k*.48
     tube(4,(s*1.61,1.29,a),(s*1.61,2.48,a),.016,12)
     for y in (1.29,2.48):
      tube(4,(s*1.54,y,a),(s*1.61,y,a),.022,10)
   for j in range(3):
    box(9,s*(1.28+j*.095),.95-j*.215,z,.26,.045,.81)
    for k in (-1,1):box(6,s*(1.28+j*.095),1.055-j*.215,z+k*.397,.26,.21,.02)
   if not L:
    tube(4,(s*1.59,2.04,z+.26),(s*1.59,2.04,z+.4),.018)
    tube(4,(s*1.54,2.04,z+.36),(s*1.59,2.04,z+.36),.024)
  if L<2:
   group='Cabin'+str(s)
   box(10,s*1.468,1.67,0,.019,.86,21.1)
   box(10,s*1.468,3.375,0,.019,.39,21.1)
   box(4,s*1.438,2.09,0,.074,.025,21.1)
   for j in range(15):
    z=(j-7)*1.395
    w=.78 if j in (0,14) else 1.1
    box(13,s*1.46,3.16,z,.034,.04,w)
    box(4,s*1.466,2.61,z,.03,.05,w)
    for k in (-1,1):
     box(4,s*1.465,2.64,z+k*(w/2-.022),.026,1.08,.044)
    if j==14:continue
    a=z+w/2
    b=z+1.395-(.39 if j==13 else .55)
    mid=(a+b)/2
    box(10,s*1.468,2.64,mid,.019,1.08,b-a)
    if not L:
     for k in (-1,1):
      q=mid+k*.068
      box(12,s*1.45,2.885,q,.018,.122,.026)
      for height,reach,rise in [(2.91,.103,.078),(2.868,.065,.018)]:
       path=[(s*(1.45-reach*sin(t)),height+rise*(1-cos(t))-.021*sin(2*t),q) for t in np.linspace(0,pi/2,8)]
       for u,v in zip(path,path[1:]):tube(12,u,v,.007,6)
     box(4,s*1.44,3.326,mid,.032,.216,.032)
     box(4,s*1.19,3.32,mid,.52,.032,.035)
     tube(4,(s*1.44,3.23,mid),(s*1.29,3.32,mid),.015,8)
   if not L:
    for k in range(8):
     x=s*(.948+k*.066)
     tube(4,(x,3.35,-9.81),(x,3.35,9.81),.011,10)
   width=1.22 if s==1 else .94
   x=s*(1.44-width/2)
   for j in range(13):
    z=(j-6)*1.395
    pad(10,s*1.22,2.062,z,.45,.035,.37,.008)
    for k in (-1,1):
     q=z+k*.388
     pad(8,x,1.68,q,width,.106,.51,.036)
     pad(8,x,2.116,z+k*.639,width,.934,.107,.04)
     box(4,x,1.604,q,width-.04,.046,.456)
     if not L:
      for dx in (-1,1):
       a=x+dx*(width/2-.09)
       tube(4,(a,1.248,q),(a,1.587,q),.016,8)
       box(4,a,1.251,q,.078,.012,.071)
      tube(4,(x-width/2+.09,1.48,q),(x+width/2-.09,1.48,q),.013,8)
   group='Body'
 # Elliptical rolling roof, closed ends and raised seam bands.
 def arc(z,r=0):
  return [((1.55+r)*cos(t),3.57+(.68+r)*sin(t),z) for t in np.linspace(0,pi,[81,33,15][L])]
 def shell(a,b):
  for i in range(1,len(a)):face(2,a[i-1],a[i],b[i],b[i-1])
 stations=[-11.75,-11.72,-11.69,-11.66,-11.63,11.63,11.66,11.69,11.72,11.75]
 for a,b in zip(stations,stations[1:]):shell(arc(a),arc(b))
 if L<2:
  def lining(z):
   return [(1.46*cos(t),3.56+.55*sin(t),z) for t in np.linspace(0,pi,37)]
  a,b=lining(-10.55),lining(10.55)
  for i in range(1,len(a)):face(10,a[i-1],a[i],b[i],b[i-1])
 if not L:
  for z in np.arange(-10.5,11,1.5):shell(arc(z-.013,.007),arc(z+.013,.007))
 for z in np.linspace(-10,10,11):
  tube(9,(0,4.21,z),(0,4.39,z),.098)
  tube(2,(0,4.36,z),(0,4.445,z),.155)
  if not L:tube(9,(0,4.35,z),(0,4.365,z),.16)
 for e in (-1,1):
  z=11.75*e
  a=arc(z)
  for i in range(1,len(a)):face(0,(0,3.57,z),a[i-1],a[i])
  for s in (-1,1):
   box(0,s*1.05,2.385,z-e*.038,1,2.37,.076)
  box(0,0,3.435,z-e*.038,1.1,.27,.076)
  box(0,0,2.25,z-e*.18,1.1,2.1,.05)
  for j in range([7,3,1][L]):
   depth=.44/[7,3,1][L]
   p=z+e*(j+.5)*depth
   w=.13 if j%2==0 else .085
   for s in (-1,1):box(3,s*.605,2.31,p,w,2.31,depth)
   for y in (1.22,3.4):box(3,0,y,p,1.1,w,depth)
  box(9,0,.87,e*12,.22,.21,.8)
  box(6,.05,.87,e*12.32,.36,.29,.17)
  if not L:
   for s in (-1,1):
    path=[(s*(.47-.25*t),.92-.43*sin(pi*t),z+e*(.04+.44*t)) for t in np.linspace(0,1,18)]
    for a,b in zip(path,path[1:]):tube(3,a,b,.028,10)
 for x in (-1,1):
  box(6,x,.975,0,.15,.15,21)
  for z in (-3,2):
   box(9,x,.68,z,.73,.59,1.85)
   if L<2:
    for j in (-1,0,1):
     box(6,x*1.37,.68,z+j*.59,.025,.5,.56)
     box(9,x*1.39,.79,z+j*.59,.022,.038,.19)
 tube(6,(0,.65,-2),(0,.65,2),.31)
 for e in (-1,1):
  center=e*8.5
  group='Bogie'+str(e)
  def spring(x,z,bottom,top,r,wire):
   if L:
    tube(9,(x,bottom,z),(x,top,z),r+wire,10)
    return
   prev=None
   for t in np.linspace(0,12*pi,97):
    radial=np.array([cos(t),0,sin(t)])
    c=np.array([x,bottom+wire+(top-bottom-2*wire)*t/(12*pi),z])+r*radial
    section=[c+wire*(radial*cos(u)+np.array([0,sin(u),0])) for u in np.arange(8)*pi/4]
    if prev is not None:bridge(9,prev,section)
    prev=section
  for s in (-1,1):
   x=s*1.115
   # Tapered side beam and return flanges
   stations=[(-1.72,.755,.835),(-1.49,.726,.879),(-.64,.727,.91),(0,.73,.983),(.64,.727,.91),(1.49,.726,.879),(1.72,.755,.835)]
   sections=[[(x+dx,y,center+z) for dx,y in [(-.102,lo),(.102,lo),(.102,hi),(-.102,hi)]] for z,lo,hi in stations]
   for u,v in zip(sections,sections[1:]):bridge(6,u,v)
   for u in (sections[0],sections[-1]):face(6,*u)
   box(6,x,.726,center,.238,.028,3.37)
   box(9,x,.271,center,.37,.055,.77)
   for k in (-1,1):
    box(6,x,.494,center+k*.41,.13,.48,.052)
    spring(x,center+k*.182,.3,.711,.132,.022)
    z=center+k*1.142183
    box(9,x,.457,z,.243,.26,.245)
    tube(9,(s*1.19,.457,z),(s*1.312,.457,z),.142)
    tube(9,(s*1.31,.457,z),(s*1.34,.457,z),.103)
    for h in (-1,1):
     q=z+h*.276
     box(9,x,.687,q,.265,.05,.248)
     box(9,x,.31,q,.24,.044,.24)
     box(9,x,.311,z+h*.126,.19,.054,.25)
     if L<2:spring(x,q,.33,.665,.088,.017)
     if not L:
      for d in (-1,1):
       tube(7,(x+s*.075,.695,q+d*.082),(x+s*.075,.73,q+d*.082),.019,6)
    if not L:
     for t in np.arange(6)*pi/3:
      y=.457+.117*sin(t)
      q=z+.117*cos(t)
      tube(7,(s*1.305,y,q),(s*1.335,y,q),.016,6)
   if L<2:
    tube(9,(s*1.29,.27,center),(s*1.29,.617,center),.05)
    tube(7,(s*1.29,.612,center),(s*1.29,.724,center),.026)
    for y in (.279,.72):box(6,s*1.23,y,center,.26,.03,.134)
  box(6,0,.828,center,2.14,.18,.32)
  for j in (-1,1):
   z=center+j*1.142183
   group="Bogie"+str(e)
   tube(6,(-1.06,.92,z),(1.06,.92,z),.053,10)
   group='Axle'+str(e)+'_'+str(j)
   tube(6,(-1.11,.457,z),(1.11,.457,z),.094)
   for s in (-1,1):
    for m,x1,x2,r in [(9,.69,.72,.445),(7,.72,.85,.41367),(6,.85,.867,.369),(9,.865,.96,.153)]:
     tube(m,(s*x1,.457,z),(s*x2,.457,z),r,N*2)
 # Vertex colours: stable spatial masks independent of LOD.
 buf=bytearray()
 g=dict(asset=dict(version='2.0'),scene=0,scenes=[dict(nodes=[])],nodes=[],meshes=[],materials=[],accessors=[],bufferViews=[])
 for name,color,metal,rough in materials:
  base=[(v/255)**2.2 for v in bytes.fromhex(color)]+[.47 if name=='Glass' else 1]
  g['materials'].append(dict(name=name,doubleSided=True,alphaMode='BLEND' if name=='Glass' else 'OPAQUE',pbrMetallicRoughness=dict(baseColorFactor=base,metallicFactor=metal,roughnessFactor=rough)))
 def attr(a):
  a=np.asarray(a,'<f4')
  assert np.isfinite(a).all()
  i=len(g['accessors'])
  g['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=a.nbytes))
  g['accessors'].append(dict(bufferView=i,componentType=5126,count=len(a),type='VEC3',min=a.min(0).tolist(),max=a.max(0).tolist()))
  buf.extend(a.tobytes())
  return i
 total=0
 for name in dict.fromkeys(k[0] for k in parts):
  idx=len(g['nodes'])
  g['scenes'][0]['nodes'].append(idx)
  g['nodes'].append(dict(name=name,mesh=idx))
  prim=[]
  g['meshes'].append(dict(primitives=prim))
  for (key,m),points in parts.items():
   if key!=name:continue
   tri=np.array(points).reshape(-1,3,3)
   normal=np.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0])
   length=np.linalg.norm(normal,axis=1)
   assert length.min()>1e-10
   total+=len(tri)
   pos=tri.reshape(-1,3).copy()
   # Map the end pillars and roof perimeter onto a 120 mm corner fillet.
   if name=='Body':
    u=np.abs(pos[:,0])-1.43
    v=np.abs(pos[:,2])-11.63
    sel=(u>0)&(v>0)&(pos[:,1]>=1.1)
    scale=np.maximum(u[sel],v[sel])/np.hypot(u[sel],v[sel])
    for axis,offset in [(0,u),(2,v)]:
     pos[sel,axis]+=np.sign(pos[sel,axis])*offset[sel]*(scale-1)
    t=pos.reshape(-1,3,3)
    normal=np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0])
    length=np.linalg.norm(normal,axis=1)
    assert length.min()>1e-10
   x,y,z=pos.T
   dust=np.clip((2.15-y)*.63,0,1)
   noise=.5+.25*np.sin(z*11+seed+x)+.25*np.sin(z*39+seed)
   mask=age*(.12+.62*dust+.26*noise) if m not in (5,7) else age*.04*noise
   colors=1-np.outer(mask,[.21,.35,.46])
   pivot=np.zeros(3)
   if name.startswith("Bogie"):pivot=[0,.045,int(name[5:])*8.5]
   if name.startswith("Axle"):
    e,j=map(int,name[4:].split("_"))
    pivot=[0,.456823,e*8.5+j*1.142183]
   g['nodes'][idx]['translation']=list(pivot)
   pos=pos-pivot
   prim.append(dict(material=m,attributes=dict(POSITION=attr(pos),NORMAL=attr(np.repeat(normal/length[:,None],3,axis=0)),COLOR_0=attr(colors))))
 g['buffers']=[dict(byteLength=len(buf))]
 js=json.dumps(g,separators=(',',':')).encode()
 js+=b' '*(-len(js)%4)
 target=root/f'Coach{L}.glb'
 target.write_bytes(struct.pack('<4sIIII',b'glTF',2,28+len(js)+len(buf),len(js),0x4e4f534a)+js+struct.pack('<II',len(buf),0x004e4942)+buf)
 print(target,total,len(buf))
for level in range(3):build(level)
