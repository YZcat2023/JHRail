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
 ('Cast iron','57504a',.56,.62),('Interior','d6ccb1',0,.65),('Linoleum','733f36',0,.48),('Bronze','a58a63',.55,.39),('Wood','69432a',0,.44),('Privacy glass','899890',.03,.57),('Door paint','204e37',0,.39),('Roof joint','837f75',.23,.69),('Case panel','494542',.24,.67)]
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
 # Dimensions in metres; longitudinal centres follow the two original side atlases.
 def pane(s,z,w,y,h,x,kind):
  radius={'door':.085,'saloon':.102,'washroom':.078}[kind]
  def loop(depth,inset):
   return ring(s*depth,y,z,w-2*inset,h-2*inset,max(.019,radius-inset))
  edge=loop(x,0)
  for i,(a,b,c) in enumerate(edge):
   if (edge[i-1][1]-y)*(b-y)>0 and (edge[i-1][2]-z)*(c-z)>0:
    face(15 if kind=='door' else 0,(a,y+np.sign(b-y)*h/2,z+np.sign(c-z)*w/2),edge[i-1],edge[i])
  # Rolled steel lip, dark gasket, inset channels, stepped sash.
  if kind=='door':
   profile=[(15,.005,.009),(3,.008,.019),(4,.001,.026),(3,-.012,.035)]
  else:
   profile=[(0,.006,.009),(3,.008,.017),(4,.004,.029),(4,-.009,.039),(3,-.015,.047)]
  if L==2:profile=[(3,.001,.019),profile[-1]]
  prev=edge
  for m,dx,d in profile:
   nxt=loop(x+dx,d)
   bridge(m,prev,nxt)
   prev=nxt
  inset=profile[-1][2]
  depth=x+profile[-1][1]
  if L<2:
   bridge(13 if kind=='saloon' else 4,prev,loop(1.463,inset))
  def fill(poly,m):
   for i in range(1,len(poly)-1):face(m,poly[0],poly[i],poly[i+1])
  # A formed sill raises the clear opening to the datum of the reference pane.
  if kind!='door':
   box(4,s*1.507,y-h/2+.068,z,.075,.048,w-.094)
   if L<2:
    box(3,s*1.543,y-h/2+.092,z,.012,.009,w-.127)
    box(4,s*1.551,y-h/2+.014,z,.016,.027,w-.049)
  if kind!='saloon':
   fill(prev,14 if kind=='washroom' else 5)
   return
  # Both halves have their own physical glazing plane and edge at the meeting rail.
  joint=y+.015
  for sign in (-1,1):
   yy=joint+sign*.034
   dx=0 if sign<0 else -.019
   half=[]
   for i,current in enumerate(prev):
    old=prev[i-1]
    if (old[1]-yy)*(current[1]-yy)<0:
     half.append((s*(depth+dx),yy,current[2]))
    if sign*(current[1]-yy)>0:half.append((current[0]+s*dx,current[1],current[2]))
   fill(half,5)
  box(4,s*1.507,joint,z,.072,.068,w-.089)
  if L<2:
   for k in (-1,1):
    box(4,s*1.518,joint+.208,z+k*(w/2-.058),.034,.362,.022)
   box(3,s*1.544,joint-.031,z,.007,.012,w-.089)
   box(4,s*1.547,joint+.029,z,.009,.011,w-.09)
   box(4,s*1.527,y+h/2-.064,z,.023,.034,w-.14)
  if not L:
   box(4,s*1.464,joint,z,.023,.04,.104)
   for k in (-1,1):
    tube(7,(s*1.539,joint,z+k*(w/2-.084)),(s*1.549,joint,z+k*(w/2-.084)),.007,8)
 box(6,0,1.11,0,3.04,.18,23.5)
 box(11,0,1.22,0,2.99,.05,23.42)
 for s in (-1,1):
  centres=[(i-5.5)*1.594-.008-.020*s for i in range(12)]
  openings=[(-10.055,.526)]+[(z,.998) for z in centres]+[(10.04,.526)]
  assert len(openings)==14 and all(b-u/2>a+w/2 for (a,w),(b,u) in zip(openings,openings[1:]))
  for low,hi,m in [(1.11,1.947,0),(1.947,2.074,1),(3.01,3.048,0),(3.048,3.158,1),(3.158,3.57,0)]:
   box(m,s*1.514,(low+hi)/2,0,.072,hi-low,21.56)
  last=-10.78
  for j,(z,w) in enumerate(openings):
   gap=z-w/2-last
   box(0,s*1.514,2.542,last+gap/2,.072,.936,gap)
   pane(s,z,w,2.542,.936,1.55,'washroom' if j in (0,13) else 'saloon')
   last=z+w/2
  box(0,s*1.514,2.542,(last+10.78)/2,.072,.936,10.78-last)
  if L<2:
   for y in (1.445,1.765,3.395,3.56):
    tube(0 if y<3.5 else 2,(s*1.548,y,-10.78),(s*1.548,y,10.78),.017,10 if not L else 5)
   for (a,w),(b,u) in zip(openings,openings[1:]):
    for y in (2.345,2.755):
     tube(0,(s*1.548,y,a+w/2+.025),(s*1.548,y,b-u/2-.025),.012,8)
  for e in (-1,1):
   z=e*11.225
   # Recess the entire leaf between jambs. Door lite is higher than the side windows.
   box(0,s*1.514,2.34,e*11.71,.072,2.46,.08)
   box(0,s*1.514,3.463,e*11.225,.072,.214,.89)
   box(0,s*1.514,1.17,e*11.225,.072,.12,.89)
   for k in (-1,1):
    box(3,s*1.504,2.293,z+k*.433,.074,2.126,.024)
    box(15,s*1.493,2.653,z+k*.374,.072,.966,.094)
   box(15,s*1.493,1.707,z,.072,.926,.842)
   box(15,s*1.493,3.239,z,.072,.206,.842)
   for y in (1.237,3.349):box(3,s*1.503,y,z,.068,.014,.842)
   pane(s,z,.654,2.653,.966,1.529,'door')
   box(9,s*1.538,1.236,z,.076,.021,.849)
   if L<2:
    box(0,s*1.58,3.354,z,.11,.035,.955)
    # Enamel class plate and raised border, oriented outward on both sides.
    rim=ring(s*1.557,3.456,z,.504,.153,.065)
    inner=ring(s*1.562,3.456,z,.483,.132,.055)
    bridge(4,rim,inner)
    bridge(3,ring(s*1.55,3.456,z,.504,.153,.065),rim)
    fill_plate=[(s*1.562,3.456,z),*inner,inner[0]]
    for t in range(1,len(fill_plate)-1):
     face(10,fill_plate[0],fill_plate[t],fill_plate[t+1])
    if not L:
     # Raised lettering: 硬 座 车, in local coordinates on a ten-unit grid.
     glyphs=(
      ('09 49','29 06','16 12 42 46 16','59 99','56 96 93 53 56','54 94','79 73 61 40','53 71 90'),
      ('59 68','28 98','28 23 10','47 35 24','46 54','87 76 65','86 94','63 67','33 93','63 61','21 91'),
      ('18 98','59 24 94','66 60','02 92'))
     for col,strokes in enumerate(glyphs):
      for stroke in strokes:
       line=[np.array([(col-1)*.106+(int(v[0])-4.5)*.008,(int(v[1])-4.5)*.0088]) for v in stroke.split()]
       for u,v in zip(line,line[1:]):
        offset=np.array([v[1]-u[1],u[0]-v[0]])*.0042/np.linalg.norm(v-u)
        face(0,*[(s*1.564,3.456+q[1],z-s*q[0]) for q in (u+offset,u-offset,v-offset,v+offset)])
    for k in (-1,1):
     a=z+k*.456
     tube(9,(s*1.61,1.275,a),(s*1.61,2.477,a),.016,12)
     for y in (1.275,2.477):
      tube(4,(s*1.523,y,a),(s*1.61,y,a),.021,10)
      tube(9,(s*1.538,y,a),(s*1.566,y,a),.032,10)
    a=z-e*.373
    box(9,s*1.537,2.073,a,.019,.139,.045)
    tube(4,(s*1.541,2.104,a),(s*1.598,2.104,a),.019,10)
    tube(4,(s*1.598,2.104,a),(s*1.598,2.104,a+e*.136),.014,10)
    if not L:
     for y in (1.44,2.34,3.185):
      tube(9,(s*1.544,y-.052,z+e*.421),(s*1.544,y+.052,z+e*.421),.015,10)
     for k in (-1,1):
      box(9,s*1.539,3.283,z+k*.247,.025,.023,.019)
   for j in range(3):
    box(9,s*(1.28+j*.095),.95-j*.215,z,.26,.045,.81)
    for k in (-1,1):box(6,s*(1.28+j*.095),1.055-j*.215,z+k*.397,.26,.21,.02)
  if L<2:
   group='Cabin'+str(s)
   box(10,s*1.468,1.657,0,.019,.834,21.56)
   box(10,s*1.468,3.29,0,.019,.56,21.56)
   box(4,s*1.438,2.064,0,.074,.025,21.56)
   for j,(z,w) in enumerate(openings):
    box(13,s*1.46,2.99,z,.034,.04,w)
    for k in (-1,1):
     box(4,s*1.465,2.542,z+k*(w/2-.022),.026,.936,.044)
    if j==13:continue
    a=z+w/2
    b=openings[j+1][0]-openings[j+1][1]/2
    mid=(a+b)/2
    box(10,s*1.468,2.542,mid,.019,.936,b-a)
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
   for z in centres:
    pad(10,s*1.22,2.062,z,.45,.035,.37,.008)
    for k in (-1,1):
     q=z+k*.475
     pad(8,x,1.68,q,width,.106,.51,.036)
     pad(8,x,2.116,z+k*.738,width,.934,.107,.04)
     box(4,x,1.604,q,width-.04,.046,.456)
     if not L:
      for dx in (-1,1):
       a=x+dx*(width/2-.09)
       tube(4,(a,1.248,q),(a,1.587,q),.016,8)
       box(4,a,1.251,q,.078,.012,.071)
      tube(4,(x-width/2+.09,1.48,q),(x+width/2-.09,1.48,q),.013,8)
   group='Body'
 # Cross-section stations trace the reference crown, shoulders and rolled eaves.
 group='Roof'
 profile=np.array([[0,4.291],[.192,4.286],[.578,4.237],[.865,4.181],
                   [1.131,4.105],[1.29,4.045],[1.417,3.952],[1.501,3.837],
                   [1.542,3.704],[1.55,3.57]])
 def crown(x):
  return float(np.interp(abs(x),profile[:,0],profile[:,1]))
 def arc(z,r=0):
  end=max(0,(abs(z)-11.63)/.12)
  pts=[]
  for sign in (1,-1):
   for x,h in (profile[::-1] if sign==1 else profile[1:]):
    pts.append((sign*x*(1+r*.35),h+r-.052*end**2*(h-3.57)/.721,z))
  return pts
 def shell(a,b,m=2):
  for i in range(1,len(a)):face(m,a[i-1],a[i],b[i],b[i-1])
 vents=[(-.915,[-10.25,-7.051,-4.094,-.895,2.349,3.948,7.018,8.619,10.217]),
        (.944,[-10.25,-8.65,-7.051,-4.094,-2.494,.749,3.948,7.018,10.217])]
 stations=sorted(set([-11.75,-11.72,-11.68,-11.63,11.63,11.68,11.72,11.75]+
                     [round(z+u,4) for x,row in vents for z in row for u in ([-.24,0,.24] if not L else [0])]))
 for a,b in zip(stations,stations[1:]):shell(arc(a),arc(b))
 if L<2:
  def lining(z):
   return [(1.46*cos(t),3.56+.55*sin(t),z) for t in np.linspace(0,pi,37)]
  a,b=lining(-10.55),lining(10.55)
  for i in range(1,len(a)):face(10,a[i-1],a[i],b[i],b[i-1])
  for z in np.arange(-9.6,9.7,1.6):
   shell(arc(z-.008,.002),arc(z,.009),16)
   shell(arc(z,.009),arc(z+.008,.002))
  for s in (-1,1):
   tube(16,(s*1.551,3.582,-11.61),(s*1.551,3.582,11.61),.016,10)
 # Rolled access covers, with a raised rim and perimeter cleats.
 for e in (-1,1):
  def strip(z,raise_by):
   return [(x,crown(x)+raise_by,e*z) for x in np.linspace(-1.105,1.105,[31,15,9][L])]
  shell(strip(10.49,.042),strip(11.5,.042))
  for z in (10.49,11.5):
   shell(strip(z,.002),strip(z,.046),16)
   if not L:
    for x in np.linspace(-1.03,1.03,9):
     tube(16,(x,crown(x)+.034,e*z),(x,crown(x)+.067,e*z),.023,8)
  for x in (-1.105,1.105):
   box(16,x,crown(x)+.022,e*10.995,.029,.055,1.03)
   if not L:
    for z in np.linspace(10.62,11.37,4):
     box(16,x,crown(x)+.054,e*z,.078,.027,.044)
  if not L:
   for x in (-.145,.145):tube(4,(x,4.28,e*11.585),(x,4.353,e*11.585),.012,8)
   tube(4,(-.145,4.353,e*11.585),(.145,4.353,e*11.585),.012,8)
 group='Ventilators'
 for x,row in vents:
  for z in row:
   y=crown(x)
   tube(16,(x,y-.057,z),(x,4.356,z),.076,N)
   if L<2:
    tube(16,(x,y-.018,z),(x,y+.033,z),.107,N)
    tube(3,(x,4.307,z),(x,4.348,z),.12,N)
   # Spun cap, thin downturned lip, and shallow domed top.
   rings=[(.154,4.325),(.154,4.408),(.144,4.43),(.107,4.441)] if not L else [(.15,4.325),(.15,4.435)]
   prev=None
   for radius,h in rings:
    rim=[(x+radius*cos(t),h,z+radius*sin(t)) for t in np.arange(N)*2*pi/N]
    if prev is None:
     for i in range(N):face(16,(x,h,z),rim[i-1],rim[i])
    else:bridge(2,prev,rim)
    prev=rim
   for i in range(N):face(2,(x,4.448,z),prev[i],prev[i-1])
 group='Body'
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
 # Underframe: keep the long daylight gap between the bogies.
 group='Underframe'
 for x in (-.82,.82):
  box(6,x,.984,0,.075,.134,20.95)
  if L<2:box(9,x,.921,0,.125,.017,20.95)
 for z in (-5.55,-3.45,-1.38,.93,2.85,5.04):
  box(6,0,.969,z,2.62,.117,.095)
 if L<2:
  for x in (-.24,.33):
   tube(9,(x,.902,-6.48),(x,.902,6.48),.022,10)
   for z in (-5.55,-3.45,-1.38,.93,2.85,5.04):
    box(6,x,.911,z,.068,.071,.027)
 group='EquipmentCase'
 box(6,-1.1095,.666,3.9495,.383,.631,2.413)
 for z in (2.864,5.035):
  box(9,-1.104,.967,z,.413,.145,.091)
  if L<2:
   box(9,-1.109,.356,z,.412,.032,.08)
   box(9,-.914,.663,z,.032,.639,.08)
 if L<2:
  for y in (.397,.91):box(9,-1.309,y,3.9495,.025,.029,2.41)
  for j in range(4):
   z=3.0495+j*.6
   box(17,-1.306,.652,z,.011,.47,.579)
   if not L:
    for k in (-1,1):
     box(9,-1.322,.858,z+k*.205,.026,.081,.03)
     tube(9,(-1.335,.86,z+k*.205-.044),(-1.335,.86,z+k*.205+.044),.014,8)
    box(6,-1.325,.618,z,.035,.071,.175)
    tube(9,(-1.352,.622,z-.058),(-1.352,.622,z+.058),.011,8)
    for y in (.477,.51,.543):box(6,-1.317,y,z,.016,.009,.458)
 group='Reservoir'
 tube(9,(-.69,.709,-.079),(-.69,.709,.897),.194,N)
 for z in (.052,.763):
  box(6,-.69,.95,z,.31,.146,.058)
  if L<2:tube(6,(-.69,.709,z-.027),(-.69,.709,z+.027),.201,N)
 if not L:
  for z,u in ((-.079,-1),(.897,1)):
   tube(6,(-.69,.709,z),(-.69,.709,z+.064*u),.047,12)
   tube(9,(-.69,.709,z+.064*u),(-.69,.916,z+.064*u),.018,10)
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
   if name in ('Body','Roof'):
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
   if name=='Roof':
    for vx,row in vents:
     for vz in row:
      mask+=age*.59*np.exp(-((x-vx)**2+(z-vz)**2)/.057)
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
