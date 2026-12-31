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
 ('Cast iron','57504a',.56,.62),('Interior','d6ccb1',0,.65),('Linoleum','733f36',0,.48),('Bronze','a58a63',.55,.39),('Wood','69432a',0,.44),('Privacy glass','c8cabb',.01,.68),('Door paint','204e37',0,.39),('Roof joint','837f75',.23,.69),('Case panel','494542',.24,.67),
 ('Bottle green cloth','16352b',0,.94),('Turned hem','102a21',0,.9),
 ('Worn bridge steel','69594c',.4,.69),('Opal light','ffe9c4',0,.31),
 ('Partition','869b90',0,.62),('Oxide','824d30',0,.96),('Oak','b99769',0,.57),('Vent enamel','c9c7b9',.06,.54),('Fan blue','203959',.34,.38),('Generator red','943a31',.4,.5),('A/C shell','acaead',.45,.45),('Belt','181818',0,.92)]
serial=int(sys.argv[3]) if len(sys.argv)>3 else 471025
assert 300000<=serial<=499999
def build_underbody(level, box, tube, bridge, face, select):
 """YZ22 only. Dynamo on the outer axle of the negative-Z truck.
 Metres, rail top datum. Inner axles (+/-7.358) set the photo scale;
 the obscured rear connections are schematic, not measured fittings.
 """
 L=level
 sides=(12,8,6)[L]
 steel,iron,case=6,9,17
 def pipe(a,b,r=.018,m=iron,n=None):
  tube(m,a,b,r,n or sides)
 def elbow(points,r=.018,m=iron):
  # Continuous tube with tangent radii and closed ends. Parallel transport
  # the section so the outside of each turn has no wedges or open joints.
  pts=np.asarray(points,dtype=float)
  path=[pts[0]]
  for a,b,c in zip(pts,pts[1:],pts[2:]):
   u,v=a-b,c-b
   length=min(.092,np.linalg.norm(u)*.38,np.linalg.norm(v)*.38)
   u=u/np.linalg.norm(u)*length
   v=v/np.linalg.norm(v)*length
   for t in np.linspace(0.,1.,(6,3,2)[L]):
    path.append(b+(1.-t)**2*u+t*t*v)
  path.append(pts[-1])
  rings=[]
  for i,p in enumerate(path):
   axis=path[min(i+1,len(path)-1)]-path[max(0,i-1)]
   axis/=np.linalg.norm(axis)
   if i==0: radial=np.eye(3)[np.argmin(abs(axis))]
   radial=radial-np.dot(axis,radial)*axis
   radial/=np.linalg.norm(radial)
   t=np.arange((8,6,5)[L])*2*pi/(8,6,5)[L]
   ring=p+r*(np.outer(np.cos(t),radial)+np.outer(np.sin(t),np.cross(axis,radial)))
   if rings:bridge(m,rings[-1],ring)
   rings.append(ring)
  for j in range(len(rings[0])):
   face(m,path[0],rings[0][j],rings[0][j-1])
   face(m,path[-1],rings[-1][j-1],rings[-1][j])
 def tank(x,y,z,length,r,m):
  # Spun end caps, seam collars and saddle straps.
  half=length/2
  t=np.arange((20,12,8)[L])*2*pi/(20,12,8)[L]
  sections=[]
  for end in (-1,1):
   arc=np.linspace(0,pi/2,(6,3,2)[L])
   for a in (arc[::-1] if end<0 else arc):
    rr=r*(.20+.80*cos(a))
    ring=np.array([(x+rr*cos(u),y+rr*sin(u),z+end*(half+.38*r*sin(a))) for u in t])
    if sections:bridge(m,sections[-1],ring)
    sections.append(ring)
  for j in range(len(t)):
   face(m,(x,y,sections[0][0,2]),sections[0][j],sections[0][j-1])
   face(m,(x,y,sections[-1][0,2]),sections[-1][j-1],sections[-1][j])
  for e in (-1,1):
   at=z+e*half*.73
   box(steel,x,(y+r*.7+1.111)/2,at,r*1.25,1.111-y-r*.7,.074)
   if L<2:
    pipe((x,y,at-.024),(x,y,at+.024),r+.012,steel)
    if not L:
     for s in (-1,1):
      box(iron,x+s*r,y+.109,at,.023,.224,.045)
      pipe((x+s*r,y+.2,at),(x+s*r,1.11,at),.014)
     at=z+e*half
     pipe((x,y,at-.012),(x,y,at+.012),r+.005,iron,20)
 select('Body')
 # Local bolster pads bridge the removed floor thickness above each pivot.
 for end in (-1,1):
  # Hollow stationary socket: 4 mm radial clearance, 100 mm engagement.
  # Axial stop is the annular shoulder, not the tip of the moving pin.
  station=end*8.5
  angle=np.arange((32,24,16)[L])*2*pi/(32,24,16)[L]
  rings=[]
  for r,y in ((.235,.983),(.235,1.111),(.104,1.111),(.104,.983)):
   rings.append([(r*cos(a),y,station-r*sin(a)) for a in angle])
  for k in range(4):bridge(steel,rings[k-1],rings[k])
 select('Underframe')
 # Only the centre sills run lengthwise. Keep the outer floor edge clear
 # above the access doors on both sides; no drop rail or one-sided skirt.
 for s in (-1,1):
  # Shallow the two centre webs over the trucks, keeping both sockets free.
  # The end cap meets the back of the apron at 11.666 m on either end.
  box(steel,s*.204,1.046,0,.065,.130,12.68)
  if L<2:box(iron,s*.204,.975,0,.121,.016,12.68)
  for e in (-1,1):
   stations=[(6.34,.204,.981),(6.57,.204,1.013),(7.78,.204,1.013),
             (8.16,.316,1.013),(8.84,.316,1.013),(9.22,.204,1.013),
             (10.49,.204,1.013),(10.77,.204,.923),(11.666,.204,.923)]
   for m,b in ((steel,.0325),(iron,.059)) if L<2 else ((steel,.0325),):
    sections=[]
    for z,x,y in stations:
     low,high=(y,1.111) if m==steel else (y-.014,y+.001)
     ring=[(s*x+dx,h,e*z) for dx,h in [(-b,low),(b,low),(b,high),(-b,high)]]
     if e<0:ring.reverse()
     if sections:bridge(m,sections[-1],ring)
     sections.append(ring)
    face(m,*sections[0][::-1])
    face(m,*sections[-1])
 # Shallow cross ribs, including a paired pressing near the cylinder end.
 for z in (-6.43,-5.42,-1.62,-1.41,.23,1.38,3.51,4.12,6.43):
  if L==2 and abs(z)<6:continue
  for s in (-1,1):
   box(steel,s*.806,1.083,z,1.154,.056,.038)
   if not L:
    box(iron,s*.806,1.051,z,1.154,.011,.052)
    box(iron,s*.284,1.017,z,.084,.076,.055)
 # Brake pipe joins the two existing hose ferrules. Over the moving trucks
 # run it high in the floor chase; only the end cocks descend outside them.
 elbow([(-.47,.938,-11.71),(-.47,.938,-11.604),(-.47,1.155,-11.604),
        (-.47,1.155,-6.46),(-.07,.938,-6.02),(-.07,.938,6.02),
        (.47,1.155,6.46),(.47,1.155,11.604),(.47,.938,11.604),
        (.47,.938,11.71)],.026,iron)
 if L<2:
  pipe((.09,.951,-6.4),(.09,.951,6.4),.016)
  for z in (-5.95,-4.7,-3.15,-1.32,.23,1.38,3.51,5.26,5.95):
   box(steel,0,.897,z,.452,.034,.049)
   for x in (-.204,.204):box(steel,x,.941,z,.028,.081,.049)
   if not L:
    for x,r,y in ((-.07,.036,.938),(.09,.026,.951)):
     pipe((x,y,z-.028),(x,y,z+.028),r,steel,10)
 select('EquipmentCase')
 # Rectified 338122 elevation: ~102 px across the case at ~32 px/m.
 # Set the two shells outboard independently of the recessed deck mounts.
 top=1.04
 bottom=.29
 h=top-bottom
 y=bottom
 for s,z,length,width in ((-1,3.94,3.24,.621),(1,3.94,3.24,.545)):
  x=s*(1.435-width*.5)
  wall=s*1.438
  box(steel,x,(top+y)*.5,z,width,h,length)
  select('EquipmentCaseMounts')
  for k in (-1,1):
   az=z+k*(length*.5-.236)
   # All brackets sit behind the lid, inside both ends and above the sole.
   # No strap across the visible face, no bar underneath the box.
   box(iron,x-s*.069,1.072,az,width-.259,.078,.085)
   if L<2:
    box(steel,x-s*(width*.5+.009),(top+y)*.5,az,.020,h-.078,.054)
    box(iron,x-s*(width*.5-.044),top-.027,az,.109,.05,.067)
  select('EquipmentCase')
  if L<2:
   for j in (-1,1):
    box(iron,wall,y+h*.5+j*(h*.5-.028),z,.018,.025,length-.046)
  pitch=(length-.172)/4
  for k in (-1,1):
   at=z+k*pitch
   box(case,wall,y+h*.5,at,.014,h-.079,pitch*2-.024)
   for dy in (.105,.222):
    box(steel,wall+s*.012,y+dy,at,.019,.022,pitch*2-.033)
   if L<2:
    tube(steel,(wall,y+.381,at),(wall+s*.022,y+.381,at),.072,(16,10)[L])
    for offset in (-.69,.69):
     box(iron,wall+s*.022,y+h-.094,at+offset*pitch,.024,.078,.026)
  box(steel,wall+s*.018,y+h*.5,z,.034,h-.024,.048)
  if L<2:
   box(iron,wall+s*.036,y+.299,z,.037,.061,.124)
   box(iron,wall+s*.024,y+.322,z+s*pitch*.82,.018,.073,.123)
  for j in range(4):
   at=z+pitch*(j-1.5)
   if not L:
    for k in (-1,1):
     hinge=at+k*pitch*.33
     pipe((wall+s*.022,.980,hinge-.052),(wall+s*.022,.980,hinge+.052),.017,iron,8)
     box(steel,wall+s*.013,.956,hinge,.026,.065,.054)
     box(iron,wall+s*.025,y+.054,at+k*.25,.033,.052,.041)
   # Return both ends into the lid; retain the four grips even at distance.
   height=y+.453
   if L==2:
    box(iron,wall+s*.074,height,at,.024,.024,.206)
    for k in (-1,1):box(iron,wall+s*.037,height,at+k*.091,.074,.024,.024)
   else:
    elbow([(wall,height,at-.103),(wall+s*.079,height,at-.103),
           (wall+s*.079,height,at+.103),(wall,height,at+.103)],.012)
  if L<2:
   elbow([(x,.923,z-length*.5),(x,.923,z-length*.5-.125),
          (s*.36,.923,z-length*.5-.125),(s*.36,1.111,z-length*.5-.125)],.021)
 select('Reservoir')
 tank(-.835,.890,-2.36,.994,.186,steel)
 tank(.905,.894,-2.008,.615,.173,iron)
 # Brake rigging: two offset rocker arms connect the
 # piston to the longitudinal rigging. Keep the train pipe above the rods.
 rod_y=.832
 def pin(x,z,rad=.039):
  pipe((x,rod_y-.046,z),(x,rod_y+.049,z),rad,iron)
  if not L:pipe((x,rod_y-.059,z),(x,rod_y-.045,z),rad+.01,steel,8)
 def rocker(x0,x1,z):
  box(iron,(x0+x1)*.5,rod_y,z,x1-x0+.073,.052,.076)
  for x in (x0,x1):pin(x,z)
 def adjuster(x,z):
  if L==2:return
  for e in (-1,1):
   pipe((x,rod_y,z+e*.165),(x,rod_y,z+e*.238),.033,steel)
   box(iron,x,rod_y,z+e*.168,.097,.036,.028)
   box(iron,x+e*.043,rod_y,z,.016,.031,.336)
 # Large reservoir and small cylinder stay on opposite sides. The piston
 # clevis drops to the lever plane, not into the longitudinal air line.
 pipe((.905,.894,-2.32),(.905,.894,-3.20),.033,iron)
 box(steel,.905,.858,-3.2,.076,.135,.086)
 rocker(-.18,.905,-3.2)
 rocker(.145,.905,-1.39)
 pipe((.905,rod_y,-1.39),(.905,rod_y,-1.69),.03,iron)
 box(steel,.905,.860,-1.69,.062,.122,.08)
 pipe((.59,rod_y,-3.2),(.59,rod_y,-1.39),.018,iron)
 for z in (-3.2,-1.39):pin(.59,z,.027)
 for e in (-1,1):
  x=e*(.145 if e>0 else .18)
  start=-1.39 if e>0 else -3.2
  cross=e*5.97
  if L==2:
   pipe((x,rod_y,start),(x,rod_y,cross),.021,iron)
  else:
   pipe((x,rod_y,start),(x,rod_y,start+e*.62),.021,iron)
   pipe((x,rod_y,start+e*.96),(x,rod_y,cross),.021,iron)
  adjuster(x,start+e*.79)
  rocker(-.719,.719,cross)
  pin(x,cross,.031)
  for side in (-1,1):
   sx=side*.719
   pipe((sx,rod_y,cross),(sx,rod_y,e*6.39),.019,iron)
   box(steel,sx,.961,e*6.39,.068,.303,.079)
  if L<2:
   hanger=e*4.27
   box(steel,0,.776,hanger,.565,.026,.044)
   for side in (-1,1):
    box(iron,side*.267,.886,hanger,.026,.238,.044)
 # Small suspended case beside the end bearer, clear of the bogie sweep.
 box(steel,-1.08,.822,-5.02,.348,.206,.56)
 box(iron,-1.08,1.013,-5.02,.173,.2,.279)
 if not L:
  box(iron,-1.08,.721,-5.02,.366,.024,.578)
  for z in (-5.21,-4.83):
   box(steel,-1.08,1.005,z,.37,.216,.036)
 if L==2:return
 box(iron,.65,.942,-.362,.238,.27,.418)
 box(steel,.65,1.072,-.362,.19,.08,.138)
 pipe((.65,.899,-.565),(.65,.899,-.91),.111,steel)
 elbow([(-.835,.890,-1.802),(-.835,.890,-1.09),(.65,.890,-1.09),(.65,.890,-.91)],.021)
 elbow([(.975,.894,-1.79),(.975,.894,-.36),(.758,.894,-.36)],.023)
 elbow([(.65,.965,-.16),(.65,.965,.033),(-.07,.965,.033),(-.07,.938,.033)],.015)
 elbow([(-.835,.890,-2.918),(-.835,.890,-3.152),(-.07,.890,-3.152),(-.07,.938,-3.152)],.018)
 # Include the pivot bracket where the lateral link turns into the line.
 box(steel,-.55,.965,-1.09,.102,.293,.082)
 pipe((-.55,.890,-1.09),(-.55,.890,-1.58),.022,iron)
 box(iron,-.55,.969,-1.58,.12,.286,.092)
 if L:return
 for z in (-1.09,-1.58):
  pipe((-.55,.858,z),(-.55,.929,z),.045,iron,10)
 for x in (.574,.719):
  pipe((x,.767,-.285),(x,.824,-.285),.034,steel,6)
 for z in (-1.09,-3.152):
  box(steel,-.418,.975,z,.038,.276,.045)
  pipe((-.454,.890,z),(-.382,.890,z),.029,steel,8)

def build_22_suspension(L,center,box,tube,face,bridge):
 """YZ22 side elevation; local Z runs between axles. Dimensions inferred
 from the side view using 2.284366 m axle spacing, not a works drawing."""
 steel,cast,rod=6,9,20
 def coil(x,z,lo,hi,r,wire):
  # A closed helical sweep. Retain a real air gap between adjacent turns.
  turns=5.5
  rise=(hi-lo-2*wire)/turns
  assert rise>2*wire
  if L==2:
   tube(cast,(x,lo,z),(x,hi,z),r+wire,8)
   return
  n=(8,6)[L]
  angles=np.arange(n)*2*pi/n
  rings=[]
  for t in np.linspace(0,2*pi*turns,(89,45)[L]):
   radial=np.array([cos(t),0,sin(t)])
   tangent=np.array([-r*sin(t),rise/(2*pi),r*cos(t)])
   tangent/=np.linalg.norm(tangent)
   origin=np.array([x,lo+wire+rise*t/(2*pi),z])+r*radial
   cross_ring=origin+wire*(np.outer(np.cos(angles),radial)+np.outer(np.sin(angles),np.cross(tangent,radial)))
   if rings:bridge(cast,rings[-1],cross_ring)
   rings.append(cross_ring)
  for i in range(1,n-1):
   face(cast,rings[0][0],rings[0][i+1],rings[0][i])
   face(cast,rings[-1][0],rings[-1][i],rings[-1][i+1])
 def beam(x,stations,width):
  # Rectangular stations normal to Z, with opposite end-cap windings.
  strips=[]
  for dz,lo,hi in stations:
   cross_ring=[(x+dx,y,center+dz) for dx,y in [(-width/2,lo),(width/2,lo),(width/2,hi),(-width/2,hi)]]
   if strips:bridge(steel,strips[-1],cross_ring)
   strips.append(cross_ring)
  face(steel,*strips[0][::-1])
  face(steel,*strips[-1])
 for side in (-1,1):
  x=side*1.115
  # Shallow tips and a raised crown over the centre spring cradle.
  half=[(0,.754,.909),(.38,.754,.909),(.55,.695,.886),(.85,.694,.856),
        (1.34,.694,.827),(1.55,.698,.789),(1.685,.708,.775)]
  profile=[(-z,a,b) for z,a,b in half[:0:-1]]+half
  beam(x,profile,.221)
  if L<2:beam(x,[(z,b-.024,b+.009) for z,a,b in profile],.271)
  box(steel,x,.259,center,.354,.078,.829)
  box(cast,x,.732,center,.341,.053,.797)
  for sign in (-1,1):
   post=center+sign*.425
   box(steel,x,.482,post,.194,.467,.071)
   coil(x,center+sign*.193,.296,.707,.111,.029)
   # Axle box flanked by two independent primary coils on one common shoe.
   z=center+sign*1.142183
   box(steel,x,.296,z,.279,.061,.826)
   box(cast,x,.463,z,.251,.273,.229)
   tube(cast,(side*1.187,.457,z),(side*1.305,.457,z),.139,(16,12,8)[L])
   tube(cast,(side*1.303,.457,z),(side*1.338,.457,z),.11,(16,12,8)[L])
   for k in (-1,1):
    q=z+k*.266
    box(steel,x,.681,q,.264,.043,.246)
    coil(x,q,.325,.661,.094,.0245)
    dz=z+k*.413
    tube(steel,(x,.294,dz),(x,.705,dz+k*.034),.033,(10,8,6)[L])
    if L<2:
     for y in (.326,.66):
      tube(steel,(x,y-.009,q),(x,y+.009,q),.122,12)
   # Pinned longitudinal tie in front of the centre springs, independent
   # of the deeper load-bearing frame. Its pins tie into the two hangers.
   tube(steel,(side*1.17,.618,post),(side*1.361,.618,post),.061,(12,10,8)[L])
   if L<2:
    tube(rod,(side*1.357,.618,post),(side*1.383,.618,post),.031,8)
    tube(cast,(side*1.187,.266,post),(side*1.282,.266,post),.048,10)
   if not L:
    tube(steel,(side*1.173,.781,center+sign*.55),(side*1.254,.781,center+sign*.55),.056,10)
  tube(cast,(side*1.327,.618,center-.454),(side*1.327,.618,center+.454),.022,(12,8,6)[L])
  tube(cast,(side*1.278,.304,center),(side*1.278,.737,center),.034,(12,8,6)[L])
  for y in (.311,.721):
   box(steel,side*1.232,y,center,.188,.043,.121)
   if not L:tube(rod,(side*1.278,y-.019,center),(side*1.278,y+.019,center),.052,10)
 # The transverse bolster bears against the floor at the central pivot.
 tube(steel,(0,.909,center),(0,.983,center),.238,(24,14,8)[L])
 # Spigot is concentric with the yaw pivot and enters the socket by 100 mm.
 tube(steel,(0,.978,center),(0,1.083,center),.100,(32,24,16)[L])

def build(L,ac):
 # Keep the source high-detail recipe available; never overwrite shipped LODs with it.
 lite=ac and '--master' not in sys.argv
 uv_map={}
 def patch(m,verts,uv):
  face(m,*verts)
  uv_map.setdefault((group,m),[]).extend(uv[j] for j in (0,1,2,0,2,3))
 rng=np.random.default_rng(serial)
 carno=int(rng.integers(1,11))
 openings_mm=[]
 parts={}
 N=([18,10,8] if lite else [24,12,8])[L]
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
   for t in np.linspace(k*pi/2,(k+1)*pi/2,([5,3,2] if lite else [8,4,2])[L])]
 def pad(m,x,y,z,w,h,l,r):
  if lite and L==1:
   box(m,x,y,z,w,h,l)
   return
  # Rounded rectangular cross sections swept over both rolled edges.
  sections=[]
  for side in (-1,1):
   for t in np.linspace(0,pi/2,2 if lite or L else 4):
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
  # In YZ the same loop runs clockwise as viewed from +X. Mirror
  # the winding, not just the normal. Keep the opening and its return.
  def out(m,a,b,c):
   if s>0:face(m,a,c,b)
   else:face(m,a,b,c)
  def surround(m,outer,inner):
   for j in range(len(outer)):
    a,b,c,d=outer[j-1],outer[j],inner[j],inner[j-1]
    out(m,a,b,c)
    out(m,a,c,d)
  edge=loop(x,0)
  for i,(a,b,c) in enumerate(edge):
   if (edge[i-1][1]-y)*(b-y)>0 and (edge[i-1][2]-z)*(c-z)>0:
    corner=(a,y+np.sign(b-y)*h/2,z+np.sign(c-z)*w/2)
    out(15 if kind=='door' else 0,corner,edge[i],edge[i-1])
  # Rolled steel lip, dark gasket, inset channels, stepped sash.
  if kind=='door':
   profile=[(15,.005,.009),(3,.008,.019),(4,.001,.026),(3,-.012,.035)]
  else:
   profile=[(0,.004,.004),(3,.005,.009),(4,.009,.015),(4,.008,.035),(4,-.008,.042),(3,-.015,.047)]
  if L==2:profile=[(3,.001,.008),(4,.005,.037 if kind!='door' else .027),profile[-1]]
  prev=edge
  for m,dx,d in profile:
   nxt=loop(x+dx,d)
   surround(m,prev,nxt)
   prev=nxt
  inset=profile[-1][2]
  depth=x+profile[-1][1]
  surround(4,prev,loop(1.463,inset))
  def fill(poly,m):
   for i in range(1,len(poly)-1):out(m,poly[0],poly[i],poly[i+1])
  # A formed sill raises the clear opening to the datum of the reference pane.
  if kind!='door':
   box(4,s*1.507,y-h/2+.068,z,.075,.048,w-.094)
   if L<2:
    box(3,s*1.543,y-h/2+.092,z,.012,.009,w-.127)
    box(4,s*1.551,y-h/2+.014,z,.016,.027,w-.049)
  if kind!='saloon':
   if kind=='washroom':
    inner=loop(depth-.006,inset)
    fill(inner[::-1],14)
    # The existing reveal forms the edge of the frosted pane.
   fill(prev,14 if kind=='washroom' else 5)
   return
  if ac:
   fill(prev,5)
   return
  # YZ22: the top light is fixed and OUTBOARD. The lifting glass passes
  # behind it. Its only broad moving horizontal is the bottom hand rail.
  nonlocal group
  lift=int(rng.choice([0,0,0,104,195,280,370]))
  openings_mm.append(lift)
  sill=y-h/2+.092
  split=sill+.370
  top=y+h/2-inset
  span=w-2*inset
  # Continuous framed upper light, with rolled inside corners and a deep
  # opaque meeting rail that masks the lift handle at maximum travel.
  fixed=ring(s*1.537,(top+split)/2,z,span,top-split,.055)
  lower=split+.075
  upper=top-.024
  rebate=ring(s*1.541,(lower+upper)/2,z,span-.053,upper-lower,.042)
  glass=ring(s*1.524,(lower+upper)/2,z,span-.068,upper-lower-.015,.035)
  surround(4,fixed,rebate)
  surround(3,rebate,glass)
  fill(glass,30)
  box(4,s*1.527,split+.032,z,.025,.064,span)
  if L<2:
   box(3,s*1.528,split-.002,z,.023,.005,span-.015)
   box(4,s*1.54,split+.008,z,.009,.012,span-.01)
  for side in (-1,1):
   box(4,s*1.504,(top+sill)/2,z+side*(span/2-.012),.04,top-sill,.024)
   if not L:
    box(3,s*1.503,(top+sill)/2,z+side*(span/2-.027),.015,top-sill,.006)
  # Unframed top edge: avoid a second opaque bar across the fixed light.
  # At full lift the pane stops below the header and its rail is fully nested.
  group='Sash'+str(len(openings_mm))+'_'+str(lift)
  foot=sill+lift*.001
  pane_top=foot+.382
  rail_height=.046
  assert pane_top<top-.024
  half=span/2-.022
  fill([(s*1.497,foot+rail_height,z-half),(s*1.497,foot+rail_height,z+half),
        (s*1.497,pane_top,z+half),(s*1.497,pane_top,z-half)],5)
  box(4,s*1.495,foot+rail_height*.5,z,.026,rail_height,2*half)
  if L<2:
   box(3,s*1.499,foot+.045,z,.018,.006,2*half-.008)
   box(4,s*1.482,foot+.019,z,.007,.013,2*half-.012)
  if not L:
   box(4,s*1.466,foot+.025,z,.03,.022,.116)
   for k in (-1,1):
    tube(7,(s*1.508,foot+.023,z+k*(half-.04)),(s*1.51,foot+.023,z+k*(half-.04)),.006,8)
  group='Body'
 if ac:
  box(6,0,1.11,0,3.04,.18,23.332)
 else:
  # Only the upper deck remains. No second full-length slab or skirt.
  box(6,0,1.155,0,3.04,.09,23.332)
 box(11,0,1.22,0,2.99,.05,23.42)
 for s in (-1,1):
  centres=[(i-5.5)*1.594-.008-.020*s for i in range(12)]
  openings=[(-10.055,.526)]+[(z,.998) for z in centres]+[(10.04,.526)]
  assert len(openings)==14 and all(b-u/2>a+w/2 for (a,w),(b,u) in zip(openings,openings[1:]))
  lower=[(1.11,1.947,0),(1.947,2.074,1)]
  if ac:
   lower=[(1.11,1.318,32),(1.318,1.512,0),(1.512,1.91,32),(1.91,1.947,0),(1.947,2.074,33)]
  for low,hi,m in lower+[(3.01,3.048,0),(3.048,3.158,1),(3.158,3.57,0)]:
   if ac or low!=1.11:
    box(m,s*1.514,(low+hi)/2,0,.072,hi-low,21.56)
   else:
    # A 26 mm pressed return, tangent to the side and the underside.
    # Cross section is CCW viewed from +Z. Keep the end closures hard.
    radius=.026
    corner=[(1.55-radius+radius*cos(a),low+radius+radius*sin(a))
            for a in np.linspace(-pi/2,0,(9,5,3)[L])]
    outline=[(1.478,low)]+corner+[(1.55,hi),(1.478,hi)]
    if s<0:outline.reverse()
    back=[(s*u,h,-10.78) for u,h in outline]
    front=[(s*u,h,10.78) for u,h in outline]
    bridge(m,back,front)
    for k in range(1,len(front)-1):
     face(m,front[0],front[k],front[k+1])
     face(m,back[0],back[k+1],back[k])
  # Form the two narrow longitudinal beads in the painted bands.
  # Leave the green/red panels of the fixed-window variant alone.
  if not ac:
   # Broad pressed crowns. The band stays 110/127 mm wide; vary the
   # height of the stamping independently of its 15 mm outward relief.
   for y0,half in ((2.0105,.049),(3.103,.044)):
    count=(16,12,8)[L]
    # Roll off into the skin before the jamb without exposing a cut end.
    ends=[(10.718,1.),(10.738,.89),(10.751,.61),(10.758,.30),(10.76,.08)] if not L else [(10.718,1.),(10.75,.60),(10.76,.08)]
    sections=[]
    for z,f in [(-z,f) for z,f in ends[::-1]]+ends:
     section=[(s*1.548+.017*f*cos(a),y0+half*f*sin(a),z) for a in np.arange(count)*2*pi/count]
     if sections:bridge(1,sections[-1],section)
     sections.append(section)
    for k in range(1,count-1):
     face(1,sections[0][0],sections[0][k+1],sections[0][k])
     face(1,sections[-1][0],sections[-1][k],sections[-1][k+1])
  else:
   for y0 in (1.985,3.090):
    bead=33 if ac and y0<2. else 1
    nodes=[(-.015,0.),(-.009,.007),(0.,.011),(.009,.007),(.015,0.)] if not L else [(-.015,0.),(0.,.011),(.015,0.)]
    for (dy,offset),(dy2,offset2) in zip(nodes,nodes[1:]):
     edge=[(s*(1.550+off),y0+h,z0) for h,off,z0 in [(dy,offset,-10.78),(dy2,offset2,-10.78),(dy2,offset2,10.78),(dy,offset,10.78)]]
     face(bead,*(edge if s>0 else edge[::-1]))
    for e in (-1,1):
     ends=[(s*(1.550+off),y0+h,e*10.78) for h,off in nodes]
     if s!=e:ends.reverse()
     for k in range(1,len(ends)-1):face(bead,ends[0],ends[k],ends[k+1])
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
   door='Leaf'+('R' if s>0 else 'L')+('A' if e>0 else 'B')
   for k in (-1,1):
    box(3,s*1.504,2.293,z+k*.433,.074,2.126,.024)
   group=door
   for k in (-1,1):
    box(15,s*1.493,2.653,z+k*.374,.072,.966,.094)
   box(15,s*1.493,1.707,z,.072,.926,.842)
   box(15,s*1.493,3.239,z,.072,.206,.842)
   for y in (1.237,3.349):box(3,s*1.503,y,z,.068,.014,.842)
   pane(s,z,.654,2.653,.966,1.529,'door')
   box(10,s*1.452,1.708,z,.011,.919,.829)
   if L<2:
    for k in (-1,1):
     box(16,s*1.444,1.51,z+k*.192,.009,.23,.292)
     for v in range(6):box(10,s*1.435,1.415+v*.037,z+k*.192,.018,.014,.291)
   group='Body'
   box(9,s*1.538,1.236,z,.076,.021,.849)
   if L<2:
    box(0,s*1.58,3.354,z,.11,.035,.955)
    for k in (-1,1):
     a=z+k*.456
     tube(9,(s*1.61,1.275,a),(s*1.61,2.477,a),.016,12)
     for y in (1.275,2.477):
      tube(4,(s*1.523,y,a),(s*1.61,y,a),.021,10)
      tube(9,(s*1.538,y,a),(s*1.566,y,a),.032,10)
    group=door
    a=z-e*.373
    box(9,s*1.537,2.073,a,.019,.139,.045)
    tube(4,(s*1.541,2.104,a),(s*1.598,2.104,a),.019,10)
    tube(4,(s*1.598,2.104,a),(s*1.598,2.104,a+e*.136),.014,10)
    group='Body'
    if not L:
     for y in (1.44,2.34,3.185):
      tube(9,(s*1.544,y-.052,z+e*.421),(s*1.544,y+.052,z+e*.421),.015,10)
     for k in (-1,1):
      box(9,s*1.539,3.283,z+k*.247,.025,.023,.019)
  if L<2:
   group='Cabin'+str(s)
   box(24,s*1.468,1.657,0,.019,.834,21.56)
   box(10,s*1.468,3.29,0,.019,.56,21.56)
   box(24,s*1.447,3.112,0,.023,.167,20.29)
   box(4,s*1.438,2.064,0,.074,.025,21.56)
   for j,(z,w) in enumerate(openings):
    box(13,s*1.46,2.99,z,.034,.04,w)
    for k in (-1,1):
     box(4,s*1.465,2.542,z+k*(w/2-.022),.026,.936,.044)
    if j==13:continue
    a=z+w/2
    b=openings[j+1][0]-openings[j+1][1]/2
    mid=(a+b)/2
    box(24,s*1.468,2.542,mid,.019,.936,b-a)
    if not L:
     for k in (-1,1):
      q=mid+k*.068
      box(12,s*1.45,2.885,q,.018,.122,.026)
      for height,reach,rise in [(2.91,.103,.078),(2.868,.065,.018)]:
       path=[(s*(1.45-reach*sin(t)),height+rise*(1-cos(t))-.021*sin(2*t),q) for t in np.linspace(0,pi/2,3 if lite else 8)]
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
    pad(4,s*1.164,2.031,z,.534,.031,.397,.008)
    pad(24,s*1.164,2.049,z,.52,.013,.386,.005)
    tube(4,(s*1.049,1.25,z),(s*1.049,2.026,z),.017,9)
    box(4,s*1.049,1.256,z,.087,.014,.074)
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
  # Fluted cloth, independent of the window glazing. The lower hem clears the table.
  group='Curtains'+str(s)
  for i,z in enumerate(centres):
   if L<2:
    tube(4,(s*1.401,3.021,z-.504),(s*1.401,3.021,z+.504),.009,8)
    for side in (-1,1):box(4,s*1.43,3.021,z+side*.489,.066,.033,.024)
   for side in (-1,1):
    phase=seed*.57+i*3.13+s*1.14+side*.6
    spread=.178+.025*sin(phase)
    rows=[]
    levels=([0,.026,.29,.74,.975,1] if not L else [0,.55,1] if L==1 else [0,1])
    columns=([7,4,3] if lite else [25,10,3])[L]
    for v in levels:
     row=[]
     for u in np.linspace(0,1,columns):
      wave=sin(2*pi*4*u+.27*sin(phase+3*v)+.25*v)
      width=spread*(.84+.23*v+.036*sin(phase+5*v))
      px=1.398+(.005*sin(2*pi*u+phase) if lite else (.014+.007*v)*wave)-.008*sin(pi*v)
      py=3.012-v*.921+.006*v*wave
      pz=z+side*(.485-width*u+.006*v*sin(phase+u*3))
      row.append((s*px,py,pz))
     rows.append(row)
    for j,(u,v) in enumerate(zip(rows,rows[1:])):
     for k in range(1,len(u)):
      m=19 if not L and j in (0,len(rows)-2) else 18
      if lite:
       lo,hi=(k-1)/(columns-1),k/(columns-1)
       patch(m,[u[k-1],u[k],v[k],v[k-1]],[(lo,levels[j]),(hi,levels[j]),(hi,levels[j+1]),(lo,levels[j+1])])
      else:face(m,u[k-1],u[k],v[k],v[k-1])
    if not L:
     for k in (range(0,columns,3) if lite else range(0,25,6)):
      px,py,pz=rows[0][k]
      tube(12,(px,py-.007,pz),(s*1.401,3.029,pz),.005,6)
  group='Body'
 # Cross-section stations trace the reference crown, shoulders and rolled eaves.
 group='Roof'
 profile=np.array([[0,4.291],[.192,4.286],[.578,4.237],[.865,4.181],
                   [1.131,4.105],[1.29,4.045],[1.417,3.952],[1.501,3.837],
                   [1.542,3.704],[1.55,3.57]])
 # Cubic interpolation by arc length: preserve crest and vertical eave tangents.
 distance=np.r_[0,np.cumsum(np.linalg.norm(np.diff(profile,axis=0),axis=1))]
 slopes=np.gradient(profile,distance,axis=0)
 slopes[0]=[1,0]
 slopes[-1]=[0,-1]
 samples=[]
 for j in range(len(profile)-1):
  ds=distance[j+1]-distance[j]
  for t in np.arange([4,2,1][L])/[4,2,1][L]:
   samples.append((1-t)**2*((1+2*t)*profile[j]+ds*t*slopes[j])+
                  t*t*((3-2*t)*profile[j+1]+ds*(t-1)*slopes[j+1]))
 profile=np.vstack([samples,profile[-1]])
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
 if ac:vents=[(0,[-7.16,-5.17,-3.07,-1.08,1.08,3.07,5.17,7.16])]
 if L==0 and "--master" not in sys.argv:
  import roof_weather
  roof_weather.bake(root/('ac_grime.png' if ac else 'roof_grime.png'),vents,ac,seed)
 stations=sorted(set([-11.75,-11.72,-11.68,-11.63,11.63,11.68,11.72,11.75]+
                     [round(z+u,4) for x,row in vents for z in row for u in ([-.24,0,.24] if not L else [0])]))
 group='RoofSkin'
 for a,b in zip(stations,stations[1:]):shell(arc(a),arc(b))
 group='Roof'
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
 for e in (() if ac else (-1,1)):
  def strip(z,raise_by):
   return [(x,crown(x)+raise_by,e*z) for x in np.linspace(-1.105,1.105,[31,15,9][L])]
  group='RoofHatches'
  # The strip runs from -X to +X. Always sweep in -Z so both covers face up.
  outer,inner=strip(11.5,.042),strip(10.49,.042)
  shell(outer,inner) if e>0 else shell(inner,outer)
  group='Roof'
  for z in (10.49,11.5):
   low,high=strip(z,.002),strip(z,.042)
   shell(low,high,16) if (z==11.5)==(e>0) else shell(high,low,16)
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
   group='VentHoods'
   # Spun cap, thin downturned lip, and shallow domed top.
   rings=[(.154,4.325),(.154,4.408),(.144,4.43),(.107,4.441)] if not L else [(.15,4.325),(.15,4.435)]
   prev=None
   for radius,h in rings:
    rim=[(x+radius*cos(t),h,z+radius*sin(t)) for t in np.arange(N)*2*pi/N]
    if prev is None:
     for i in range(N):face(16,(x,h,z),rim[i-1],rim[i])
    else:bridge(25,rim,prev)
    prev=rim
   for i in range(N):face(25,(x,4.448,z),prev[i],prev[i-1])
   group='Ventilators'
 group='Body'
 for e in (-1,1):
  group='Body'
  z=11.75*e
  a=arc(z)
  # Split the cap vertically: do not run a fan from centre across the rolled edge.
  # End-cap winding follows the outward end normal. The +Z cap keeps the
  # existing order; the -Z cap must reverse it, otherwise its whole cap reads
  # as back-facing and creates the dark broken band at the roof return.
  def end_face(a0,b0,c0):
   face(0,a0,b0,c0) if e>0 else face(0,a0,c0,b0)
  for p,q in zip(a,a[1:]):
   b1,b2=(p[0],3.57,z),(q[0],3.57,z)
   if p[1]>3.57:end_face(b1,p,q)
   if q[1]>3.57:end_face(b1,q,b2)
  # Looking at the end, three distinct planes: sloping end sheet,
  # recessed step cheek, then the open stair well between two cheeks.
  group='Apron'+str(e)
  def plate(material,outline,station,thick):
   front=[(side*xx,yy,e*station) for xx,yy in outline]
   if side*e<0:front.reverse()
   back=[(xx,yy,zz-e*thick) for xx,yy,zz in front]
   bridge(material,back,front)
   for i in range(1,len(front)-1):
    face(material,front[0],front[i],front[i+1])
    face(material,back[0],back[i+1],back[i])
  if not ac:
   # Close the centre of the end sheet below the gangway threshold.
   # Leave the drawbar slot and the air cock clear on both ends.
   box(0,0,1.0915,e*11.7125,.55,.213,.093)
  for side in (-1,1):
   plate(0,[(.275,.712),(.552,.712),(1.524,1.083),(1.524,1.198),(.275,1.198)],11.759,.082)
   box(6,side*.463,.922,e*11.596,.365,.391,.173)
   if ac:box(15,side*1.265,.993,e*11.59,.335,.209,.128)
   # Flared steel cheek with a straight toe, and folded riser at its upper edge.
   for station in (11.647,10.827):
    plate(6 if ac else 20,[(1.279,.332),(1.616,.332),(1.481,.686),(1.481,1.082),(.986,1.082),(.986,.781)],station,.024)
    if L<2:
     if ac:plate(20,[(1.279,.332),(1.616,.332),(1.481,.686),(1.047,.686)],station+.005,.006)
     plate(9,[(1.279,.327),(1.616,.327),(1.616,.348),(1.279,.348)],station+.009,.012)
     if ac:box(9,side*1.261,.698,e*(station+.004),.446,.027,.02)
     if not L:
      for xx in ((1.107,1.207,1.307,1.407) if ac else ()):
       tube(20,(side*xx,.729,e*station),(side*xx,.729,e*(station+.011)),.012,8)
      for xx in (1.312,1.442,1.572):
       tube(9,(side*xx,.365,e*station),(side*xx,.365,e*(station+.012)),.011,8)
   for j,(inner,outer,level) in enumerate([(1.008,1.463,.925),(1.089,1.484,.645),(1.284,1.61,.356)]):
    box(9,side*(inner+outer)*.5,level,e*11.225,outer-inner,.041,.799)
    box(15,side*(outer+.006),level,e*11.225,.015,.05,.799)
    if not L:
     for step in range(4):
      x=side*(outer-.031-.047*step)
      box(6,x,level+.022,e*11.225,.018,.005,.751)
   if ac and L<2:
    tube(9,(side*1.448,.736,e*11.67),(side*1.448,.945,e*11.67),.017,8)
    for y in (.78,.917):
     tube(9,(side*1.448,y,e*11.62),(side*1.448,y,e*11.68),.023,8)
  group='Body'
  for s in (-1,1):
   box(0,s*1.05,2.385,z-e*.038,1,2.37,.076)
  box(0,0,3.435,z-e*.038,1.1,.27,.076)
  # Separate exterior end door, inboard of the bellows. The saloon
  # partition at 10.25 m remains parked and the boarding leaves are independent.
  group='EndDoor'+('A' if e>0 else 'B')
  def portal(x,y,d):
   return (e*x,y,e*(11.708+d))
  def door_tri(m,a,b,c,n):
   if np.dot(np.cross(np.subtract(b,a),np.subtract(c,a)),n)<0:b,c=c,b
   face(m,a,b,c)
  def door_quad(m,a,b,c,d,n):
   door_tri(m,a,b,c,n)
   door_tri(m,a,c,d,n)
  def surround_end(w,h,r,d):
   return [portal(x,y,d) for _,y,x in ring(0,2.663,0,w,h,r)]
  # Inner and outer faces return into a rubber-lined through opening.
  for sign in (-1,1):
   zf=sign*.032
   n=(0,0,e*sign)
   skin=15 if sign>0 else 22
   outer=surround_end(.644,.880,.076,zf)
   lip=surround_end(.602,.838,.055,sign*.036)
   glass=surround_end(.602,.838,.055, .004)
   corners=[portal(.523 if a[0]*e>0 else -.523,3.273 if a[1]>2.663 else 1.262,zf) for a in outer]
   for j,b in enumerate(outer):
    a=outer[j-1]
    # Fan across rounded corners, quads across the four straight portions.
    u,v=corners[j-1],corners[j]
    if u==v:door_tri(skin,u,a,b,n)
    else:door_quad(skin,u,a,b,v,n)
    door_quad(3,a,b,lip[j],lip[j-1],n)
    mid=(np.array(lip[j])+np.array(lip[j-1]))*.5
    door_quad(3,lip[j-1],lip[j],glass[j],glass[j-1],(-mid[0],2.663-mid[1],0))
    if sign>0:
     door_tri(5,portal(0,2.663,.004),glass[j-1],glass[j],n)
   # A separate handle on each face, on the same physical latch stile.
   if L<2:
    tube(4,portal(.403,2.055,sign*.032),portal(.403,2.055,sign*.089),.032,12 if not L else 8)
    tube(4,portal(.403,2.055,sign*.088),portal(.252,2.055,sign*.088),.014,12 if not L else 8)
  for k in (-1,1):
   box(3,e*k*.536,2.275,e*11.708,.028,2.05,.072)
   box(3,0,3.286 if k>0 else 1.256,e*11.708,1.046,.028 if k>0 else .012,.072)
   a=portal(k*.523,1.262,-.032)
   b=portal(k*.523,3.273,-.032)
   door_quad(15,a,b,portal(k*.523,3.273,.032),portal(k*.523,1.262,.032),(k*e,0,0))
   y=3.273 if k>0 else 1.262
   door_quad(15,portal(-.523,y,-.032),portal(.523,y,-.032),portal(.523,y,.032),portal(-.523,y,.032),(0,k,0))
   if L<2:
    # Low twin louvres as on the end-door reference, backed by a solid leaf.
    box(3,k*.201,1.511,e*11.743,.322,.168,.006)
    for j in range(5 if not L else 3):
     box(15,k*.201,1.443+j*(.034 if not L else .068),e*11.75,.33,.014,.016)
  if L<2:
   for y in (1.51,2.214,3.054):
    tube(9,portal(-.522,y-.05,.04),portal(-.522,y+.05,.04),.014,10 if not L else 6)
  group='Vestibule'+str(e)
  # Open vestibule and the sliding partition at the passenger saloon.
  box(9,0,1.221,e*11.978,1.102,.054,.577)
  box(20,0,1.197,e*12.218,1.375,.121,.103)
  box(20,0,3.415,e*12.21,1.373,.175,.083)
  for side in (-1,1):
   box(20,side*.604,2.304,e*12.209,.155,2.144,.081)
   box(4,side*.521,2.292,e*12.171,.018,2.093,.075)
   box(0,side*1.028,2.278,e*11.888,.432,1.956,.294)
   box(15,side*1.028,3.264,e*11.888,.449,.025,.313)
   if L<2:
    box(20,side*1.028,1.315,e*11.893,.439,.042,.301)
    box(0,side*1.028,2.281,e*12.041,.403,1.88,.017)
    for y in (1.49,2.27,3.078):
     tube(9,(side*1.239,y-.04,e*12.046),(side*1.239,y+.04,e*12.046),.014,8)
    for y in (1.433,1.632):
     tube(4,(side*.742,y,e*11.742),(side*.742,y,e*11.836),.04,10)
    for y in (1.184,1.315,2.377,3.31):
     tube(9,(side*.61,y,e*12.228),(side*.61,y,e*12.263),.016,6)
    box(22,side*.979,2.398,e*10.25,.985,2.312,.071)
    box(4,side*.48,2.314,e*10.25,.032,2.136,.088)
    box(13,side*.459,2.3,e*10.253,.014,2.115,.102)
    box(10,side*1.026,3.473,e*10.93,.901,.124,1.393)
    box(9,side*.453,1.257,e*11.99,.024,.021,.509)
  if L<2:
   box(22,0,3.438,e*10.25,1.016,.223,.076)
   box(10,0,3.522,e*10.97,1.31,.082,1.48)
   box(4,0,3.35,e*10.303,1.011,.045,.04)
   box(4,0,1.251,e*10.25,.99,.012,.125)
   # Door parked to the side; the line of sight along the aisle remains open.
   box(10,-e*.907,1.716,e*10.326,.912,.924,.064)
   box(10,-e*.907,3.208,e*10.326,.912,.21,.064)
   for k in (-1,1):box(10,e*(-.907+k*.402),2.64,e*10.326,.108,.926,.064)
   box(5,-e*.907,2.64,e*10.326,.697,.926,.008)
   box(4,-e*.907,1.369,e*10.366,.903,.223,.019)
   box(4,-e*.523,2.282,e*10.366,.092,.243,.019)
   tube(9,(-e*.523,2.302,e*10.376),(-e*.523,2.302,e*10.433),.024,10)
   tube(4,(-e*.523,2.302,e*10.433),(-e*.454,2.413,e*10.433),.016,10)
   for y in (1.46,1.877,2.294,2.711,3.128,3.732):
    a,b=((-1.109,-.87) if y>3.4 else (-1.478,-1.273))
    for px in (a,b):tube(9,(e*px,y,e*11.74),(e*px,y,e*11.93),.012,8)
    tube(9,(e*a,y,e*11.93),(e*b,y,e*11.93),.014,8)

   for side in (-1,1):
    tube(9,(side*.962,1.097,e*11.735),(side*.962,1.097,e*11.858),.049,10)
    tube(3,(side*.962,1.097,e*11.856),(side*.962,1.097,e*11.861),.032,10)
  if not L:
   for x in np.linspace(-.422,.422,31):
    tube(4,(x-.01,1.25,e*11.802),(x+.01,1.25,e*11.841),.003,5)
  group='Body'
  for j in range([7,3,1][L]):
   depth=.44/[7,3,1][L]
   p=z+e*(j+.5)*depth
   w=.13 if j%2==0 else .085
   for s in (-1,1):box(3,s*.605,2.31,p,w,2.31,depth)
   for y in (1.22,3.4):box(3,0,y,p,1.1,w,depth)
  box(9,0,.87,e*12,.22,.21,.8)
  box(20,.065*e,.87,e*12.269,.213,.275,.203)
  tube(9,(-.089*e,.722,e*12.319),(-.089*e,1.028,e*12.319),.085,12)
  box(20,-.035*e,.864,e*12.366,.141,.246,.069)
  if L<2:
   tube(6,(-.093*e,.687,e*12.319),(-.093*e,.731,e*12.319),.046,10)
   # Uncoupling lever runs out to a bracket on the right-hand stair cheek.
   lever=[(.097,.751,12.279),(.097,.524,12.244),(.164,.502,12.151),
          (.237,.563,11.947),(1.173,.603,11.713),(1.265,.604,11.69),
          (1.307,.574,11.69),(1.307,.457,11.69)]
   for (u,y,t),(v,h,r) in zip(lever,lever[1:]):
    tube(20,(e*u,y,e*t),(e*v,h,e*r),.014,10)
   box(9,e*1.233,.636,e*11.672,.055,.098,.056)
   tube(9,(e*1.307,.465,e*11.69),(e*1.307,.407,e*11.69),.021,10)
  # Hose ferrule and end cock, terminating at the dynamic hose anchor.
  tube(9,(e*.47,.938,e*11.71),(e*.47,.938,e*11.823),.048,10)
  tube(20,(e*.47,.938,e*11.792),(e*.47,.938,e*11.811),.062,8)
  group='HangingPipe'
  if L<2:
   for s in (e,):
    path=[(s*(.47-.25*t),.92-.43*sin(pi*t),z+e*(.04+.44*t)) for t in np.linspace(0,1,18)]
    for a,b in zip(path,path[1:]):tube(3,a,b,.028,10)
 group='SaloonLights'
 if L<2:
  box(10,0,4.055,0,.52,.065,20.49)
  for k in range(-6,7):
   z=k*1.594
   box(9,0,3.991,z,.311,.074,.483)
   box(4,0,3.955,z,.268,.04,.433)
   box(21,0,3.925,z,.221,.065,.381)
   if not L:
    tube(4,(0,3.971,z+.722),(0,4.04,z+.722),.096,16)
    tube(10,(0,3.96,z+.722),(0,3.973,z+.722),.072,16)
    for side in (-1,1):
     box(4,side*.246,4.019,z,.016,.018,1.594)
     box(10,side*.862,3.978,z,.24,.044,.322)
     for j in range(-3,4):box(6,side*.862,3.953,z+.037*j,.159,.01,.014)
  if not L:
   for end in (-1,1):
    box(10,0,3.477,10.953*end,.29,.036,.327)
    box(21,0,3.44,10.953*end,.199,.05,.255)
 # Do not transfer the AC-specific equipment layout to a dynamo coach.
 if not ac:
  def select(name):
   nonlocal group
   group=name
  build_underbody(L,box,tube,bridge,face,select)
 else:
  # Underframe: keep the long daylight gap between the bogies.
  group='Underframe'
  # Twin centre sills, stringers and asymmetric transverse carriers.
  for x in (-1.35,-.55,.55,1.35):
   box(6,x,.973,0,.062,.105,13.4)
   if L<2:box(9,x,.919,0,.104,.016,13.4)
  carriers=(-6.55,-5.75,-3.93,-1.54,-.35,1.17,2.85,5.04,6.53)
  for z in carriers:
   box(6,0,.963,z,2.78,.116,.085)
   if not L:box(9,0,.905,z,2.79,.019,.123)
  for x,r in ((-.327,.023),(-.143,.019),(.082,.029),(.267,.017)):
   tube(9,(x,.837,-6.91),(x,.837,6.91),r,[10,7,5][L])
   if L<2:
    for z in (-6.55,-3.93,-.35,1.17,5.04,6.53):
     box(6,x,.88,z,.058,.068,.036)
     tube(9,(x,.837,z-.022),(x,.837,z+.022),r+.009,8)
  # Mounting rails on both sides of the transverse equipment bay.
  for z in (2.845,5.055):
   box(9,0,.757,z,1.793,.08,.063)
   for x in (-.846,.846):box(6,x,.831,z,.075,.187,.091)
  box(6,.987,.752,3.951,.397,.314,2.274)
  if L<2:
   for x in (.799,1.178):box(9,x,.581,3.951,.03,.044,2.295)
   for z in (2.843,3.414,3.977,4.542,5.064):
    box(9,.987,.591,z,.395,.035,.038)
   # Side valve block, branch lines and crank links beside the air reservoir.
   box(9,.677,.731,.421,.285,.262,.67)
   tube(6,(.684,.661,-1.392),(.684,.661,-.579),.129,N)
   for z in (-1.28,-.698):
    box(6,.684,.827,z,.187,.211,.054)
    tube(9,(.684,.661,z-.026),(.684,.661,z+.026),.137,10)
   for path in [[(-.69,.71,-.106),(-.69,.71,-.389),(-.328,.71,-.389),(-.328,.837,-.389)],
                [(-.69,.71,.929),(-.69,.71,1.17),(.676,.71,1.17),(.676,.71,.733)],
                [(.684,.661,-.58),(.684,.661,.176)],
                [(.806,.732,.451),(1.122,.732,.451),(1.122,.732,1.83),(.267,.732,1.83),(.267,.837,1.83)]]:
    for a,b in zip(path,path[1:]):tube(9,a,b,.023,8)
   for z in (-5.196,-2.14,1.955):
    box(9,0,.787,z,.79,.044,.05)
    for x in (-.377,.377):box(6,x,.849,z,.046,.179,.045)
   if not L:
    for j in range(3):
     x=.599+j*.078
     tube(7,(x,.569,.514),(x,.623,.514),.029,6)
    for z in (-4.571,-2.941,2.253):
     tube(9,(.082,.837,z-.094),(.082,.837,z+.094),.041,12)
     tube(20,(.082,.837,z-.031),(.082,.837,z+.031),.055,6)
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
  if not ac:
   build_22_suspension(L,center,box,tube,face,bridge)
   for s in (-1,1):
    for k in (-1,1):
     z=center+k*1.142183
     if L<2:
      # Separate the projecting speed drive from the closed four-lug axle cover.
      if k==e and s==e:
       tube(6,(s*1.33,.457,z),(s*1.396,.457,z),.162,N)
       tube(4,(s*1.394,.457,z),(s*1.417,.457,z),.137,N)
       tube(9,(s*1.415,.457,z),(s*1.46,.457,z),.094,N)
       tube(7,(s*1.458,.457,z),(s*1.476,.457,z),.05,8)
      else:
       for dy in (-.106,.106):
        for dz in (-.105,.105):
         tube(9,(s*1.276,.457+dy,z+dz),(s*1.339,.457+dy,z+dz),.036,10)
         tube(20,(s*1.337,.457+dy,z+dz),(s*1.351,.457+dy,z+dz),.019,6)
      for sign in (-1,1):
       p=z+sign*.482
       tube(6,(s*.946,.71,p),(s*.946,.281,p-sign*.037),.03,9)
       box(9,s*.808,.432,p-sign*.018,.147,.225,.053)
       tube(9,(s*.793,.69,p),(s*1.057,.69,p),.05,10)
       if not L:
        tube(20,(s*.91,.29,p),(s*.997,.29,p),.051,12)
        tube(7,(s*.995,.29,p),(s*1.023,.29,p),.021,6)
  else:
   def spring(x,z,bottom,top,r,wire):
    if L:
     tube(9,(x,bottom,z),(x,top,z),r+wire,10)
     return
    prev=None
    for t in np.linspace(0,12*pi,61 if lite else 97):
     radial=np.array([cos(t),0,sin(t)])
     c=np.array([x,bottom+wire+(top-bottom-2*wire)*t/(12*pi),z])+r*radial
     section=[c+wire*(radial*cos(u)+np.array([0,sin(u),0])) for u in np.arange(5 if lite else 8)*2*pi/(5 if lite else 8)]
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
     if L<2:
      # Separate the projecting speed drive from the closed four-lug axle cover.
      if k==e and s==e:
       tube(6,(s*1.33,.457,z),(s*1.396,.457,z),.162,N)
       tube(4,(s*1.394,.457,z),(s*1.417,.457,z),.137,N)
       tube(9,(s*1.415,.457,z),(s*1.46,.457,z),.094,N)
       tube(7,(s*1.458,.457,z),(s*1.476,.457,z),.05,8)
      else:
       for dy in (-.106,.106):
        for dz in (-.105,.105):
         tube(9,(s*1.276,.457+dy,z+dz),(s*1.339,.457+dy,z+dz),.036,10)
         tube(20,(s*1.337,.457+dy,z+dz),(s*1.351,.457+dy,z+dz),.019,6)
      for sign in (-1,1):
       p=z+sign*.482
       tube(6,(s*.946,.71,p),(s*.946,.281,p-sign*.037),.03,9)
       box(9,s*.808,.432,p-sign*.018,.147,.225,.053)
       tube(9,(s*.793,.69,p),(s*1.057,.69,p),.05,10)
       if not L:
        tube(20,(s*.91,.29,p),(s*.997,.29,p),.051,12)
        tube(7,(s*.995,.29,p),(s*1.023,.29,p),.021,6)
     if not L:
      for dz in (k*.405,):
       tube(9,(s*1.227,.236,center+dz),(s*1.307,.236,center+dz),.059,12)
       tube(7,(s*1.302,.236,center+dz),(s*1.321,.236,center+dz),.029,8)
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
   if ac:tube(6,(-1.06,.92,z),(1.06,.92,z),.053,10)
   group='Axle'+str(e)+'_'+str(j)
   tube(6,(-1.11,.456823,z),(1.11,.456823,z),.094)
   for s in (-1,1):
    for m,x1,x2,r in [(9,.69,.72,.445),(7,.72,.85,.41367),(6,.85,.867,.369),(9,.865,.96,.153)]:
     tube(m,(s*x1,.456823,z),(s*x2,.456823,z),r,N*2)
   # Rotating wheel-web witness marks. Axle boxes remain on the bogie.
   if L<2:
    for side in (-1,1):
     for k in range(5):
      t=k*2*pi/5
      yy=.456823+.293*sin(t)
      zz=z+.293*cos(t)
      tube(3,(side*.865,yy,zz),(side*.871,yy,zz),.036,10)
      tube(20,(side*.869,yy,zz),(side*.874,yy,zz),.022,8)
     box(4,side*.871,.778,z,.006,.079,.023)
 if ac:
  group='Coolers'
  for end in (-1,1):
   z=end*9.952
   # 25K-derived machine only: a short roof foot, rounded condenser shell,
   # recessed side grilles and two fan guards.  Deliberately omit the 25K
   # roof_fairing/wind-reduction skirts; YZ22B keeps its own exposed roof.
   box(6,0,4.289,z,2.064,.166,3.152)
   pad(28,0,4.505,z,2.138,.382,3.142,.105)
   for sign in (-1,1):
    x=sign*1.035
    box(6,x,4.505,z,.028,.245,2.28)
    if L<2:
     for y in np.linspace(4.405,4.605,7):
      box(28,x*1.014,y,z,.031,.012,2.20)
    for shift in (-.496,.496):
     x0=sign*.49
     tube(6,(x0,4.707,z+shift),(x0,4.731,z+shift),.405,N)
     if L<2:
      for angle in np.arange(6)*pi/3:
       tube(9,(x0,4.743,z+shift),(x0+.389*cos(angle),4.743,z+shift+.389*sin(angle)),.012,6)
      tube(28,(x0,4.728,z+shift),(x0,4.767,z+shift),.079,12)
   if not L:
    for j in range(10):
     box(6,0,4.724,z+(-1 if j%2 else 1)*(1.013+(j//2)*.102),1.83,.022,.027)
 if not ac:
  # The dynamo is on the +X flank of Bogie-1, driven by its end axle.
  # Keep every bracket under the optional Dynamo node, not the fixed floor.
  group='Dynamo'
  drive_y,drive_z=.456823,-8.5-1.142183
  gen_y,gen_z=.523,-10.416
  large,small=.229,.088
  belt_x=1.411
  segments=(32,20,12)[L]
  def shaft(m,x0,x1,y,z,r,n=segments):
   tube(m,(x0,y,z),(x1,y,z),r,n)
  def rim(m,x0,x1,y,z,ri,ro):
   # Annular section, including the bore. No solid disc behind the spokes.
   t=np.arange(segments)*2*pi/segments
   rings=[[(x,y+r*cos(u),z+r*sin(u)) for u in t]
          for x,r in ((x0,ro),(x1,ro),(x1,ri),(x0,ri))]
   for k in range(4):bridge(m,rings[k-1],rings[k])
  # Cantilever from the truck side member, not the floor. Two arms
  # reach back into the end of the side frame; a crosspin supports the case.
  root_z=-10.005
  box(6,1.115,.744,root_z,.289,.096,.165)
  for x in (1.003,1.227):
   box(6,x,.744,(root_z+gen_z)*.5,.063,.079,root_z-gen_z+.102)
   box(9,x,.683,gen_z,.074,.15,.128)
   if L<2:
    tube(6,(x,.711,root_z),(x,.622,gen_z),.027,(10,7)[L])
  shaft(6,.959,1.276,.741,gen_z,.052)
  if not L:
   for at in (root_z,gen_z):
    shaft(9,1.245,1.293,.741,at,.034,8)
    shaft(4,1.29,1.306,.741,at,.019,6)
  shaft(9,.873,1.311,gen_y,gen_z,.15)
  shaft(6,.851,.885,gen_y,gen_z,.127)
  shaft(6,1.302,1.338,gen_y,gen_z,.138)
  shaft(9,1.328,1.384,gen_y,gen_z,.053)
  shaft(6,1.373,1.449,gen_y,gen_z,small)
  shaft(27,1.448,1.465,gen_y,gen_z,.053)
  shaft(9,1.462,1.476,gen_y,gen_z,.019,6)
  if L<2:
   for x in (.962,1.266):
    rim(6,x-.018,x+.018,gen_y,gen_z,.146,.159)
   for x in (1.373,1.441):
    rim(9,x,x+.009,gen_y,gen_z,small-.008,small+.008)
  # The two straight belt runs share exact external tangents in YZ.
  # Wraps are modelled too, so no floating ends at either pulley.
  delta=np.array([gen_y-drive_y,gen_z-drive_z])
  dist=np.linalg.norm(delta)
  direction=delta/dist
  normal=np.array([direction[1],-direction[0]])
  ratio=(large-small)/dist
  theta=np.arccos(ratio)
  path=[]
  for y,z,r,a,b in ((drive_y,drive_z,large,theta,2*pi-theta),
                    (gen_y,gen_z,small,-theta,theta)):
   for angle in np.linspace(a,b,(19,11,7)[L]):
    v=direction*cos(angle)+normal*sin(angle)
    # section runs across the belt and then out along the radius
    path.append([(belt_x+dx,y+v[0]*(r+dr),z+v[1]*(r+dr))
                 for dx,dr in ((-.026,-.001),(.026,-.001),(.026,.017),(-.026,.017))])
  for k in range(len(path)):bridge(29,path[k],path[k-1])
  group='DynamoWheel'
  # Four open quadrants; red hub and spokes, turned metal flanges.
  shaft(9,1.328,1.466,drive_y,drive_z,.071)
  shaft(27,1.446,1.478,drive_y,drive_z,.078)
  shaft(4,1.477,1.493,drive_y,drive_z,.044)
  shaft(6,1.491,1.505,drive_y,drive_z,.024,6)
  rim(27,1.374,1.45,drive_y,drive_z,.197,large)
  rim(4,1.444,1.459,drive_y,drive_z,.201,large+.009)
  for sign in (-1,1):
   box(27,1.417,drive_y+sign*.13,drive_z,.058,.152,.046)
   box(27,1.417,drive_y,drive_z+sign*.13,.058,.046,.152)
  if L<2:
   rim(4,1.366,1.379,drive_y,drive_z,.202,large+.009)
   if not L:
    for a in np.arange(4)*pi/2:
     shaft(6,1.473,1.487,drive_y+.059*cos(a),drive_z+.059*sin(a),.009,6)
 group='Fans'
 # Tilt the entire guard and rotor about the same spindle.
 for index,z in enumerate([] if lite and L==2 else np.arange(-8,9,2)*.797+.382):
  group='Fans'
  origin=np.array([.047,3.722,z])
  axis=np.array([-.304,.95267,0.])
  radial=np.array([.95267,.304,0.])
  def point(r,t,h):
   return origin+axis*h+r*(cos(t)*radial+np.array([0,0,sin(t)]))
  tube(10,(0,3.995,z),(0,4.036,z),.114,N)
  tube(9,(0,3.905,z),(0,4.001,z),.063,N)
  tube(26,point(0,0,.052),point(0,0,.207),.076,N)
  tube(9,point(0,0,.119),point(0,0,.141),.082,N)
  if lite:
   # Two offset perforated guards, clear of the swept volume of the rotor.
   for h in (-.069,.069):
    patch(30,[origin+axis*h+.25*(u*radial+np.array([0,0,v])) for u,v in [(-1,-1),(1,-1),(1,1),(-1,1)]],[(0,0),(1,0),(1,1),(0,1)])
   for j in range(N):
    a,b=2*pi*j/N,2*pi*(j+1)/N
    face(9,point(.244,a,-.006),point(.244,b,-.006),point(.244,b,.006),point(.244,a,.006))
   for t in np.arange(4)*pi/2:
    for side in (-1,1):tube(9,point(.244,t,0),point(.23,t,.069*side),.004,4)
  else:
   loops=[(.245,0.),(.061,-.098)]
   if L<2:loops.extend([(.236,.041),(.236,-.041),(.147,-.083)])
   if not L:loops.extend([(.191,-.067),(.218,-.058),(.103,-.092),(.202,.064),(.138,.082)])
   for r,h in loops:
    points=[point(r,t,h) for t in np.arange(N)*2*pi/N]
    for j in range(N):tube(9,points[j-1],points[j],.007 if r<.07 else .0031,5)
   tube(9,point(.061,0,-.098),point(.061,pi,-.098),.006,6)
   for t in np.arange(4)*pi/2:
    seq=[(.058,-.098),(.186,-.072),(.245,-.024),(.245,.023),(.19,.069),(.068,.096)]
    for p,q in zip(seq,seq[1:]):tube(9,point(p[0],t,p[1]),point(q[0],t,q[1]),.0038,5)
  group='Rotor'+str(index)
  tube(10,point(0,0,-.041),point(0,0,.062),.043,N)
  for t in np.arange(3)*2*pi/3:
   blade=[(.025,.01,0),(.151,-.04,-.013),(.205,.01,-.011),(.219,.168,0),(.201,.426,.009),(.125,.636,.015),(.026,.9,.006)]
   pts=[point(r,t+u,h) for r,u,h in blade]
   for k in range(1,len(pts)-1):face(10,pts[0],pts[k],pts[k+1])
 # Vertex colours: stable spatial masks independent of LOD.
 buf=bytearray()
 g=dict(asset=dict(version='2.0'),scene=0,scenes=[dict(nodes=[])],nodes=[],meshes=[],materials=[],accessors=[],bufferViews=[])
 # Keep YZ22B glazing unchanged. The fixed light has a darker reflection
 # than the clear lower pane, so the opposite car side does not read as a sash.
 palette=materials+[('Guard mesh','57504a',.56,.62)] if ac else materials+[('Fixed light','384642',0,.19)]
 palette.append(('Window aluminium','c5c8c6',.22,.46))
 if ac:palette.extend([('Lower panel','861928',0,.42),('Window stripe','e5d6bd',0,.42)])
 door_base=len(palette)
 palette.extend([('End door enamel','204e37',0,.48),('End door lining','869b90',0,.62),('End door seal','242727',0,.82)])
 under_base=len(palette)
 if not ac:
  palette.extend([('Blackened sill','28292b',.19,.81),('Brake iron','39393b',.27,.72),('Case lid','303135',.18,.69),('Frame casting','313232',.26,.73),('Spring steel','41403e',.34,.62),('Keeper','514c45',.32,.64),('Pin','49484a',.4,.52),('Drive cover','646464',.51,.45)])
 if not ac:
  dynamo_materials={}
  for m in (4,6,9,27,29):
   label,color,metal,rough=palette[m]
   dynamo_materials[m]=len(palette)
   palette.append(('Axle drive '+label,color,metal,rough))
 for name,color,metal,rough in palette:
  if ac:color={'Enamel':'e5d6bd','Door paint':'ded2c1','Ivory':'861928','Glass':'313c72'}.get(name,color)
  base=[(v/255)**2.2 for v in bytes.fromhex(color)]+[.74 if name=='Fixed light' else .47 if name=='Glass' else 1]
  g['materials'].append(dict(name=name,doubleSided=not name.startswith("Axle drive ") and name not in ('Window aluminium','Privacy glass','End door enamel','End door lining','End door seal','Blackened sill','Brake iron','Case lid','Frame casting','Spring steel','Keeper','Pin','Drive cover'),alphaMode='BLEND' if name in ('Glass','Fixed light') else 'OPAQUE',pbrMetallicRoughness=dict(baseColorFactor=base,metallicFactor=metal,roughnessFactor=rough)))
  if name=='Opal light':g['materials'][-1]['emissiveFactor']=[.68,.547,.357]
 if lite:
  from relief import bake
  bake(g,buf)
 def attr(a):
  a=np.asarray(a,'<f4')
  assert np.isfinite(a).all()
  i=len(g['accessors'])
  g['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=a.nbytes))
  g['accessors'].append(dict(bufferView=len(g['bufferViews'])-1,componentType=5126,count=len(a),type='VEC'+str(a.shape[1]),min=a.min(0).tolist(),max=a.max(0).tolist()))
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
   if name in ('Body','Roof','RoofSkin'):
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
   normals=np.repeat(normal/length[:,None],3,axis=0)
   if not ac and name=='Body' and m==0:
    radial=pos[:,:2].copy()
    radial[:,0]-=np.sign(radial[:,0])*1.524
    radial[:,1]-=1.136
    arc_mask=(np.abs(normals[:,2])<.001)&(np.abs(pos[:,0])>=1.524-1e-8)&(pos[:,1]<=1.136001)
    arc_mask&=np.isclose(np.linalg.norm(radial,axis=1),.026,atol=1e-7)
    normals[arc_mask,:2]=radial[arc_mask]/.026
    normals[arc_mask,2]=0.
   if not ac and name=='Body' and m==1:
    # Shared normals for the curved bead only, never the painted sheet.
    sel=(np.abs(pos[:,0])>1.55+1e-6) | ((np.abs(pos[:,0])>1.527)&(np.abs(pos[:,0])<1.55-1e-6))
    coords=pos[sel].round(6)
    _,ids=np.unique(coords,axis=0,return_inverse=True)
    ids=ids.ravel()
    accum=np.zeros((len(_),3))
    np.add.at(accum,ids,normals[sel])
    normals[sel]=accum[ids]/np.maximum(np.linalg.norm(accum[ids],axis=1)[:,None],1e-9)
   if not ac and (name in ('Underframe','EquipmentCase','Reservoir','EquipmentCaseMounts') or name.startswith(('Bogie','Dynamo'))):
    # Average around curved fittings only. Keep lid edges and pipe caps sharp.
    _,ids=np.unique(pos.round(6),axis=0,return_inverse=True)
    ids=ids.ravel()
    order=ids.argsort()
    smooth=normals.copy()
    for corners_at_point in np.split(order,np.flatnonzero(np.diff(ids[order]))+1):
     ns=normals[corners_at_point]
     weighted=(ns@ns.T>.55)@ns
     smooth[corners_at_point]=weighted/np.linalg.norm(weighted,axis=1)[:,None]
    normals=smooth
   if name in ('RoofSkin','RoofHatches') or (name=='VentHoods' and m==25):
    # Weld shading only within the outer skin. Keep the lip, underside and seams sharp.
    corners=pos.reshape(-1,3,3)
    v1=np.roll(corners,1,axis=1)-corners
    v2=np.roll(corners,-1,axis=1)-corners
    weights=np.arctan2(np.linalg.norm(np.cross(v1,v2),axis=2),(v1*v2).sum(2))
    keys,shared=np.unique(pos.round(6),axis=0,return_inverse=True)
    shared=shared.ravel()
    sums=np.zeros_like(keys)
    np.add.at(sums,shared,normals*weights.reshape(-1,1))
    norms=np.linalg.norm(sums,axis=1)
    assert np.min(norms)>1e-6
    normals=(sums/norms[:,None])[shared]
    assert (normals[:,1]>=-.001).all(), (name,normals[:,1].min())
   x,y,z=pos.T
   dust=np.clip((2.15-y)*.63,0,1)
   noise=.5+.25*np.sin(z*11+seed+x)+.25*np.sin(z*39+seed)
   mask=age*(.12+.62*dust+.26*noise) if m not in (5,7) else age*.04*noise
   if name in ('Roof','RoofSkin','RoofHatches'):
    for vx,row in vents:
     for vz in row:
      mask+=age*.59*np.exp(-((x-vx)**2+(z-vz)**2)/.057)
   colors=1-np.outer(mask,[.21,.35,.46])
   if m in (18,19):
    colors*=np.clip(.79+.15*np.sin(130*(abs(x)-1.398))+.055*np.sin(57*z+seed),.48,1)[:,None]
   if m==24:
    colors*=np.clip(.9+.06*np.sin(130*y+4*np.sin(7*z))+.035*np.cos(40*z+x),.75,1)[:,None]
   if name.startswith(('Vestibule','Bogie','Apron')) and m in (0,6,9,20):
    grime=np.clip(1.74-y,0,1) * (noise+.35)
    colors*=1-np.outer(age*grime,[.04,.29,.51])
   colors=np.clip(colors,0,1)
   pivot=np.zeros(3)
   if name.startswith('Rotor'):pivot=[.047,3.722,(-8+2*int(name[5:]))*.797+.382]
   if name=='DynamoWheel':pivot=[0,drive_y,drive_z]
   if name.startswith('Leaf'):pivot=[1.493 if name[4]=='R' else -1.493,0,11.646 if name[5]=='A' else -11.646]
   if name.startswith("Sash"):pivot=[float(np.sign(x.mean()))*1.495,2.166+int(name.split("_")[1])*.001,float((z.max()+z.min())*.5)]
   if name.startswith("Bogie"):pivot=[0,.045,int(name[5:])*8.5]
   if name.startswith("Axle"):
    e,j=map(int,name[4:].split("_"))
    pivot=[0,.456823,e*8.5+j*1.142183]
   g['nodes'][idx]['translation']=list(pivot)
   pos=pos-pivot
   attributes=dict(POSITION=attr(pos),NORMAL=attr(normals),COLOR_0=attr(colors))
   if (key,m) in uv_map:
    uv=np.array(uv_map[key,m])
    assert len(uv)==len(pos)
    attributes["TEXCOORD_0"]=attr(uv)
   surface_material=31 if m==4 and (name=='Body' or name.startswith(('Sash','Leaf'))) else m
   if name.startswith('EndDoor') and m in (15,22,3):surface_material=door_base+{15:0,22:1,3:2}[m]
   if not ac and name in ('Underframe','EquipmentCase','Reservoir','EquipmentCaseMounts'):
    surface_material=under_base+{6:0,9:1,17:2}[m]
   if not ac and name.startswith('Bogie'):
    surface_material=under_base+{6:3,9:4,20:5,7:6,4:7}[m]
   if name.startswith('Dynamo'):surface_material=dynamo_materials[m]
   prim.append(dict(material=surface_material,attributes=attributes))
 # Use the plugin's bogey_* convention. Convert the existing world-space
 # rests to pivot-local translations exactly once. Wheel roll stays on X;
 # its animation channels are independent of the parent's curve yaw.
 if not ac:
  ids={node['name']:i for i,node in enumerate(g['nodes'])}
  roots=g['scenes'][0]['nodes']
  for end,label in ((-1,'bogey_A'),(1,'bogey_B')):
   children=[ids['Bogie'+str(end)]]+[ids[f'Axle{end}_{j}'] for j in (-1,1)]
   if end<0:children.extend([ids['Dynamo'],ids['DynamoWheel']])
   origin=np.array([0,.045,end*8.5])
   for idx in children:
    roots.remove(idx)
    node=g['nodes'][idx]
    node['translation']=(np.array(node['translation'])-origin).tolist()
   roots.append(len(g['nodes']))
   g['nodes'].append(dict(name=label,translation=origin.tolist(),children=children))
 # One revolution at 1 rev/s.
 def keydata(values,kind):
  array=np.asarray(values,'<f4')
  idx=len(g['accessors'])
  g['bufferViews'].append(dict(buffer=0,byteOffset=len(buf),byteLength=array.nbytes))
  spec=dict(bufferView=len(g['bufferViews'])-1,componentType=5126,count=len(array),type=kind)
  if kind=='SCALAR':spec.update(min=[0.],max=[1.])
  g['accessors'].append(spec)
  buf.extend(array.tobytes())
  return idx
 times=keydata(np.arange(17)/16,'SCALAR')
 turns=keydata([(sin(pi*t/16),0,0,cos(pi*t/16)) for t in range(17)],'VEC4')
 channels=[dict(sampler=0,target=dict(node=i,path='rotation')) for i,n in enumerate(g['nodes']) if n['name'].startswith('Axle') or n['name']=='DynamoWheel']
 assert len(channels)==(4 if ac else 5)
 g['animations']=[dict(name='WheelRoll_loop',samplers=[dict(input=times,output=turns,interpolation='LINEAR')],channels=channels)]
 g['scenes'][0].update(name=('YZ22B' if ac else 'YZ22')+'_'+str(serial),extras={'serial':serial,'openings_mm':openings_mm,'coach':carno})
 g['buffers']=[dict(byteLength=len(buf))]
 js=json.dumps(g,separators=(',',':')).encode()
 js+=b' '*(-len(js)%4)
 target=(Path(sys.argv[sys.argv.index("--master")+1]) if "--master" in sys.argv else root)/(('AC' if ac else 'Coach')+str(L)+'.glb')
 payload=struct.pack('<4sIIII',b'glTF',2,28+len(js)+len(buf),len(js),0x4e4f534a)+js+struct.pack('<II',len(buf),0x004e4942)+buf
 if not target.exists() or target.read_bytes()!=payload:
  target.write_bytes(payload)
 print(target,total,len(buf))
for ac in ((True,) if '--ac-only' in sys.argv[4:] else (False,) if '--standard-only' in sys.argv[4:] else (False,True)):
 for level in range(3):build(level,ac)
