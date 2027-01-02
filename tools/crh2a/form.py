"""Build 2455 and 2032 vehicles in drawing stations (stern=0, nose=6000).
Usage: python form.py <scratch directory> <2455|2032> <1..8>; run bake.gd to pack the mesh.
Only numpy is needed to rebuild from the checked-in artwork.
"""
from collections import defaultdict
from functools import lru_cache
from math import sin, cos, pi, sqrt, atan2, exp
from pathlib import Path
import sys, struct
import numpy as np

L = 25.7
SZ, SY = L/6000, 3.7/854
Y = lambda v: (854-v)*SY
Z = lambda u: (3000-u)*SZ
dst = Path(sys.argv[1])
series,car = map(int,sys.argv[2:4])
head = car in (1,8)
tail = car==8
std = series==2455
motor = car in (2,3,6,7)
first = car==(1 if std else 7)
capacity = ([51,90,90,75,63,90,90,64] if std else [64,100,85,100,55,100,51,55])[car-1]
if not head:
    L,SZ=25.,25./6000
key = f'{series}0{car}'
arrays = defaultdict(list)
group = 'Shell'
X, U, F = (1,0,0),(0,1,0),(0,0,1)

def unit(v):
    return v / np.maximum(1e-13,np.linalg.norm(v,axis=-1,keepdims=True))

# Emit clockwise faces, winding checked in object space even on mirrored sides.
def triangles(mat, p, n, uv=None):
    p = np.array(p,dtype=float).reshape(-1,3,3)
    n = np.broadcast_to(n,p.shape).copy()
    uv = np.zeros(p.shape[:2]+(2,)) if uv is None else np.asarray(uv).reshape(-1,3,2)
    cross = np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])
    dot = (cross*n.sum(1)).sum(1)
    rows = np.concatenate((p,n,uv),axis=-1)
    rows[dot>0] = rows[dot>0,::-1]
    if tail and group not in ('bogey_A','bogey_B','wheel_A','wheel_B'):
        rows[:,:,[0,2,3,5]] *= -1
    if mat=='belt' and not (head and std):
        mat = 'early' if head else 'middle'
    arrays[level,group,mat].append(rows[abs(dot)>1e-11])

def grid(mat, p, n, uv=None):
    p = np.asarray(p)
    a = np.arange(p.shape[0]*p.shape[1]).reshape(p.shape[:2])[:-1,:-1].ravel()
    b = a+p.shape[1]
    idx = np.stack([a,b,b+1,a,b+1,a+1],1).reshape(-1,3)
    triangles(mat,p.reshape(-1,3)[idx],np.broadcast_to(n,p.shape).reshape(-1,3)[idx],
              None if uv is None else np.asarray(uv).reshape(-1,2)[idx])

def box(mat, ctr, size, tilt=0):
    x,y,z = np.eye(3)
    axes = np.array([x, y*cos(tilt)+z*sin(tilt), z*cos(tilt)-y*sin(tilt)])
    p, ns = [], []
    for i in range(3):
        h = axes[i]*size[i]*.5
        a,b = axes[i-1]*size[i-1]*.5, axes[i-2]*size[i-2]*.5
        for s in (1,-1):
            c = ctr+s*h
            p.extend([c-a-b,c+a-b,c+a+b,c-a-b,c+a+b,c-a+b])
            ns.extend([axes[i]*s]*6)
    uv=None
    if mat in ('seat','velvet','net'):
        uv=np.tile([(0,0),(1,0),(1,1),(0,0),(1,1),(0,1)],(6,1))
    triangles(mat,p,np.array(ns).reshape(-1,3,3),uv)

def tube(mat, path, r, k=8, caps=True):
    path = np.array(path,float)
    axis = unit(np.gradient(path,axis=0))
    ref = np.eye(3)[np.argmin(np.max(abs(axis),axis=0))]
    a = unit(np.cross(axis,ref))
    b = np.cross(axis,a)
    t = np.linspace(0,2*pi,k+1)[None,:,None]
    normal = a[:,None]*np.cos(t)+b[:,None]*np.sin(t)
    pts = path[:,None]+normal*r
    grid(mat,pts,normal)
    if caps:
        for j,s in [(0,-1),(-1,1)]:
            triangles(mat,np.stack([np.tile(path[j],(k,1)),pts[j,:-1],pts[j,1:]],1),s*axis[j])

def rod(mat,a,b,r,k=8):
    tube(mat,[a,b],r,k)

# Shape preserving cubic interpolation of a measured silhouette. The root law
# near the pole gives a rounded cap rather than a cone, including in plan.
def fair(knots):
    x,y = np.array(knots,float).T
    m = np.diff(y)/np.diff(x)
    slopes = np.zeros_like(y)
    for i in range(1,len(y)-1):
        a,b = m[i-1:i+1]
        if a*b>0:
            slopes[i] = 2*a*b/(a+b)
    slopes[0],slopes[-1] = m[0],m[-1]
    @lru_cache(None)
    def at(u):
        i = min(len(x)-2,max(0,int(np.searchsorted(x,u)-1)))
        w = x[i+1]-x[i]
        t = (u-x[i])/w
        return y[i]+(y[i+1]-y[i])*t*t*(3-2*t)+w*t*(1-t)*((1-t)*slopes[i]-t*slopes[i+1])
    return at

crown = fair([(0,0),(3800,0),(3950,1),(4100,8),(4300,19),(4600,33),(4800,42),
              (4900,52),(4950,63),(5000,81),(5100,126),(5240,197),
              (5350,250),(5450,290),(5600,343),(5750,402),(5830,441),(5880,474),(5920,508)])
beam = fair([(0,1.69),(3900,1.69),(4200,1.68),(4530,1.625),(4780,1.555),
             (5000,1.493),(5200,1.421),(5420,1.336),(5630,1.236),(5750,1.119),
             (5830,.992),(5880,.876),(5920,.761)])
keel = fair([(0,662),(5100,662),(5300,667),(5500,678),(5700,697),(5810,707),
             (5880,701),(5920,692)])
def smooth(t):
    t = min(1,max(0,t))
    return t*t*(3-2*t)

@lru_cache(None)
def section(u):
    if not head: return 0,370,662,1.69,0.,0.
    # The hatch has an arched crown, nearly upright sides and a short
    # lower return. Shrink this whole section about one pole, including
    # its underside, rather than collapsing two lobes on a flat floor.
    a,b,w = crown(min(u,5880)),keel(min(u,5880)),beam(min(u,5880))
    f = smooth((u-3750)/1370)
    g = smooth((u-5510)/370)
    mid = a+(b-a)*(.56+.104*f-.033*g)
    if u>5880:
        r=(u-5880)/120
        k=sqrt(max(0,1-r))
        def dome(y,slope):
            return 618+k*((y-618)*(1+.5*r)+120*slope*r)
        a,mid,b=dome(a,.74),dome(mid,.207),dome(b,-.128)
        w=k*(w*(1+.5*r)-.318*r)
    return a,mid,b,w,f,g

def point(u,t,side):
    a,m,b,w,f,g = section(u)
    if t<=1:
        q = sin(pi*t*.5)**2
        v = a+(m-a)*q
        n = 5.4-2.84*f+.18*g
        x = w*sqrt(max(0,1-(1-q)**n))
        # Windscreen shoulders roll inward, then flare out above the
        # bogie. The cheek ridge dies out ahead of the hatch perimeter.
        x -= f*(1-g)*(.104+.055*smooth((u-4950)/380))*exp(-((q-.59)/.235)**2)*sin(q*pi)**2
    else:
        q = sin(pi*(t-1)*.5)**2
        v = m+(b-m)*q
        turn=smooth((u-5760)/120)
        x = w*(1-(.046+.035*f+.919*turn)*(1-sqrt(max(0,1-q**(2+1.45*turn)))))
    return np.array([x*side,Y(v),Z(u)])

def angle(u,v):
    a,m,b,*_ = section(u)
    lo,hi,i = (a,m,0) if v<=m else (m,b,1)
    k = max(0,min(1,(v-lo)/max(1e-9,hi-lo)))
    return i+2/pi*atan2(sqrt(k),sqrt(1-k))

@lru_cache(160000)
def sample(u,t,s):
    # Differentiate on the continuous surface, not across a panel boundary.
    d = min(u,5999.998)
    v = max(.0001,min(1.9999,t))
    a = point(d+.001,v,s)-point(d-.001,v,s)
    b = point(d,v+.00008,s)-point(d,v-.00008,s)
    n = unit(np.cross(b,a))*s
    if t<1e-6 or (head and u>=5880 and t>=2-1e-6): n[0]=0; n=unit(n)
    if head and u>=6000: n=np.array([0.,0.,-1.])
    return point(u,t,s),n

def skin(mat,us,lo,hi,count,s,depth=0,reverse=False,uv=None):
    data=[]
    for u in us:
        row=[]
        for j in range(count+1):
            t = j/count
            pos,n = sample(u,lo(u)*(1-t)+hi(u)*t,s)
            tex = (u/6000,(854-pos[1]/SY)/875) if uv is None else uv(u,t)
            row.append([*(pos+n*depth),*(-n if reverse else n),*tex])
        data.append(row)
    a = np.array(data)
    grid(mat,a[:,:,:3],a[:,:,3:6],a[:,:,6:])

def fixed(t):
    return lambda u:t

def outline(a,b,r):
    return sqrt(max(0,r*r-max(0,a-b)**2))

def band(s,us,lower,upper,n,inner=True,mat='belt',inset=0):
    skin(mat,us,lower,upper,n,s,inset)
    if inner and level!=2:
        skin('liner',us,lower,upper,max(4,n//2),s,inset-.068,True)

def rim(s,us,ts,depth,mat):
    q = np.array([sample(u,t,s) for u,t in zip(us,ts)])
    p = q[:,0]; n=q[:,1]
    wall = unit(np.cross(np.gradient(p,axis=0),n))
    inward = p.mean(0)-p
    wall *= np.sign((wall*inward).sum(1))[:,None]
    grid(mat,np.stack((p,p-n*depth),axis=1),wall[:,None,:])

def flank(s):
    global group
    # Explicitly cut the full size openings only. Doorlight and rubber seals
    # follow the inset leaf. All coordinates from 245501, not the 2001 cab.
    if head:
        if std:
            ports=[(875+i*499.7,1258+i*499.7,225,377,25,0) for i in range(6)]
            ports += [(3983,4073,159,296,19,0),(4677,4863,265,397,22,52)]
        else:
            ports=[(858,948,159,296,19,0),(1076,1258,225,377,24,0)]
            ports += [(1375+i*499.7,1758+i*499.7,225,377,25,0) for i in range(5)]
            ports += [(3887,3977,159,296,19,0),(4233,4309,164,283,13,0)]
    else:
        # Distinct short toilet window, dining room, blank kitchen wall and
        # accessible bay. Middle car coordinates are normalized separately.
        # Read in forward travel order (drawing at left = -Z); reverse to the
        # internal station convention only once. ZE windows are not generic bays.
        ports=[(416,506,159,296,19,0),(5474,5564,159,296,19,0)]
        if car==5:
            ports=[(800,890,159,296,19,0),(5100,5190,159,296,19,0)]
            bays=[(1290,179),(1533,179),(1776,179),(2019,179),(2262,179),
                  (2505,179),(2748,179),(2991,179),(3234,179),(3477,179),(3720,179),
                  (4060,188),(4584,188)]
            if s<0: bays=bays[:-2]+[(4540,188)]
        elif first:
            bays=[(1032+i*539,411) for i in range(8)] + [(5251,133)]
        elif (std and car==4) or (not std and car==3):
            bays=[(1000,196)]+[(1440+i*468,382) for i in range(9)]
        else:
            bays=[(975+i*467,393) for i in range(10)]
        ports += [(u-w*.5,u+w*.5,225,377,22,0) for u,w in bays]
        ports.sort()
    last=62
    start=fixed(0); end=fixed(2)
    for u0,u1,v0,v1,r,slant in ports:
        door = v0 in (159,164)
        center = (u1+u0)/2
        half = (65 if v0==164 else 98) if door else 0
        left,right=(center-half,center+half) if door else (u0,u1)
        def jamb(sign):
            if not door: return fixed(0 if sign<0 else 2)
            return lambda u: angle(u, (111 if v0==164 else 101) if sign<0 else (531 if v0==164 else 546))
        us=sorted(set([*np.linspace(last,left,max(2,int((left-last)/[36,72,180][level])+1)),
                       *[i for i in (3800,3900,3950,4126,4400,4550) if last<i<left]]))
        band(s,us,start,end,2*D)
        if door:
            ring=np.linspace(left,right,12)
            band(s,ring,start,jamb(-1),D//2)
            band(s,ring,jamb(1),end,D//2)
            coords=[(u,jamb(-1)(u)) for u in ring]+[(right,t) for t in np.linspace(jamb(-1)(right),jamb(1)(right),18)[1:-1]]
            coords+=[(u,jamb(1)(u)) for u in ring[::-1]]+[(left,t) for t in np.linspace(jamb(1)(left),jamb(-1)(left),18)[1:]]
            rim(s,*zip(*coords),.09,'metal')
            tube('seam',[sample(u,t,s)[0] for u,t in coords],.012,6,False)
            if level<2:
                tube('metal',[sample(u,angle(u,v0-70),s)[0] for u in np.linspace(left-13,right+13,15)],.014)
            if v0==159:
                group='DoorL' if (s<0)!=tail else 'DoorR'
                if not head and center<3000: group+='Rear'
            for a,b in [(left,u0),(u1,right)]:
                band(s,np.linspace(a,b,4),jamb(-1),jamb(1),D)
            if level<2:
                u=left+21
                x=point(u,angle(u,317),s)[0]
                box('metal',(x,Y(319),Z(u)),(.012,.088,.029))
                box('frame',(x+s*.007,Y(319),Z(u)),(.006,.064,.015))
        k=[5,3,1][level]
        us=np.unique([*(u0+r*(1-np.cos(np.linspace(0,pi/2,k+1)))),*np.linspace(u0+r,u1-r,6),
                       *(u1-r*(1-np.sin(np.linspace(0,pi/2,k+1))))]).tolist()
        def low(u):
            return angle(u,v0+r-outline(abs(u-(u0+u1)/2),(u1-u0)/2-r,r)+slant*(u-u0)/(u1-u0))
        def high(u):
            return angle(u,v1-r+outline(abs(u-(u0+u1)/2),(u1-u0)/2-r,r))
        band(s,us,jamb(-1),low,D)
        band(s,us,high,jamb(1),D)
        # Join straight jambs to the perimeter, with a continuous black gasket.
        contour=[(u,low(u)) for u in us]+[(u1,t) for t in np.linspace(low(u1),high(u1),6)[1:-1]]
        contour+=[(u,high(u)) for u in us[::-1]]+[(u0,t) for t in np.linspace(high(u0),low(u0),6)[1:]]
        if level<2:
            rim(s,*zip(*contour),.07,'seal')
            tube('seal',[sample(u,t,s)[0] for u,t in contour],.011,6,False)
        skin('glass',us,low,high,5,s,-.013)
        skin('glass_in',us,low,high,5,s,-.017,True)
        group="Shell"
        last=right
    band(s,np.linspace(last,4892 if head else 5938,8),start,end,D*2)

# One conforming skin. Longitudinal rows travel around the corners of the
# windscreen instead of running its top/bottom seals down the centreline.
brow=fair([(0,5022),(.08,5011),(.15,4982),(.19,4955),(.23,4927),(.28,4904),(.36,4892)])
divider=fair([(0,5155),(.08,5148),(.15,5127),(.19,5110),(.23,5079),(.28,5005),(.36,4892)])
sill_line=fair([(0,5360),(.1,5348),(.19,5318),(.24,5283),(.29,5221),(.33,5124),(.352,5010),(.36,4892)])
bib=fair([(0,5452),(.1,5444),(.19,5420),(.24,5388),(.29,5326),(.33,5212),(.352,5064),(.36,4892)])

def nose_stations():
    return np.unique([*np.linspace(5460,5880,[49,28,14][level]),5855,
                      *(5880+120*np.sin(np.linspace(0,pi/2,[25,15,9][level])))])

def hood(s):
    k=[4,2,1][level]
    ts=np.unique([*np.linspace(0,.19,4*k+1),*np.linspace(.19,.36,4*k+1),
                  .28,.33,.352,.358,*np.linspace(.36,1,4*k+1),*np.linspace(1,2,3*k+1)])
    def at(u,t,depth=0):
        p,n=sample(u,t,s)
        return p+n*depth
    def strip(mat,rows,lo,hi,count,lining=None):
        q=np.array([[sample(u,t,s) for u in np.linspace(lo(t),hi(t),count+1)] for t in rows])
        p,n=q[:,:,0],q[:,:,1]
        uv=np.stack(((3000-p[:,:,2]/SZ)/6000,(854-p[:,:,1]/SY)/875),axis=-1)
        grid(mat,p,n,uv)
        if lining and level<2:
            grid(lining,p-n*(.009 if lining=='glass_in' else .058),-n)
    glass=ts[ts<=.36]
    front_glass=glass[glass<=.225]
    side_glass=glass[glass>=.225]
    strip('belt',glass,fixed(4892),brow,2*k,'liner')
    strip('lampglass',glass[glass<=.19],brow,divider,3*k)
    strip('mask',glass[glass>=.19],brow,divider,3*k,'mask')
    # Keep the central windscreen and the wraparound side panes as distinct
    # pieces of glazing, with their posts following the curved shell at a
    # constant lateral position instead of leaning across the front glass.
    strip('windscreen',front_glass,divider,sill_line,5*k,'glass_in')
    strip('glass',side_glass,divider,sill_line,4*k,'glass_in')
    strip('blue',glass,sill_line,bib,2*k,'liner')
    # Follow the same boundary mesh on the painted cheek, even at LOD2.
    strip('belt',ts,lambda t:bib(min(t,.36)),fixed(5460),10*k,'liner')
    for fn,r in [(brow,.014),(divider,.019),(sill_line,.016)]:
        tube('seal',[at(fn(t),t) for t in glass],r,4+k,False)
    # Keep one center divider on the main pane. The outer gaskets already
    # follow the curved glass edge; extra interior posts are not present on
    # the reference vehicle and create false diagonal bars in front view.
    if s==1:
        tube('seal',[at(u,0,.003) for u in np.linspace(divider(0),sill_line(0),5*k+1)],.014,4+k,False)
    if level<2:
        # Upright paired blades park at the outer edges of the front pane.
        def blade(f,offset=0,height=.021):
            t=.169-.019*f+offset
            return at(sill_line(t)+34-f*197,t,height)
        tube('seal',[blade(f) for f in np.linspace(.21,1,4*k)],.011,8)
        tube('mask',[blade(f,-.008*f,.039) for f in np.linspace(0,.73,4*k)],.012,8)
        rod('seal',blade(0,height=-.008),blade(0,height=.055),.024,10)
        rod('mask',blade(.73,-.008*.73,.039),blade(.73),.011,6)
    us=nose_stations()
    samples=np.array([[sample(u,t,s) for t in ts] for u in us])
    p,n=samples[:,:,0],samples[:,:,1]
    grid('belt',p,n,np.stack(((3000-p[:,:,2]/SZ)/6000,(854-p[:,:,1]/SY)/875),axis=-1))
    tube('seam',[at(5880,t,.002) for t in ts],.006,5+k,False)
    if level<2 and s==1:
        tube('joint',[at(u,0,.001) for u in us[us>=5880]],.0025,5,False)
        tube('joint',[at(u,2,.001) for u in us[us>=5880]],.0025,5,False)


def baseplate():
    # Undertray blends away under the nose. Use actual edges of both flanks.
    us=np.unique([*np.linspace(62,5460,145//(level+1)),*nose_stations()]) if head else np.linspace(62,5938,20)
    p=np.array([[point(u,2,s) for s in (-1,1)] for u in us])
    if head:
        j=us.searchsorted(5855)
        grid('under',p[:j+1],(0,-1,0))
        grid('white',p[j:],(0,-1,0))
    else:
        grid('under',p,(0,-1,0))
    for sign in ([1] if head else [-1,1]):
        z=(L*.5-.257)*sign
        p=[point(62,t,1) for t in np.linspace(0,2,2*D+1)]
        q=[point(62,t,-1) for t in np.linspace(0,2,2*D+1)]
        ends=np.stack((p,q),axis=1)
        ends[:,:,2]*=sign
        grid('white',ends,(0,0,sign))
        grid('liner',ends-[0,0,sign*.01],(0,0,-sign))
        for j in range([7,4,2][level]):
            width=.255/[7,4,2][level]
            box('rubber' if j%2==0 else 'frame',(0,2.135,z+sign*(j+.5)*width*.97),
                (2.69+.03*(j%2),2.56,width))
        for side in (-1,1):
            box('liner',(side*1.462,1.974,sign*(L*.5-.133)),(.07,2.407,.266))
            box('metal',(side*1.496,1.974,sign*(L*.5-.237)),(.012,2.407,.045))
        box('frame',(0,2.13,sign*(L*.5-.02)),(2.26,2.4,.03))
        box('metal',(0,2.18,sign*(L*.5-.005)),(.96,2.03,.009))
        for side in (-1,1):
            box('silver',(side*.484,2.18,sign*(L*.5-.004)),(.025,2.076,.007))
            for j in range(9 if level==0 else 2):
                y=1.008+(2.061*j/(8 if level==0 else 1))
                rod('frame',(side*1.5,y,sign*(L*.5-.228)),(side*1.508,y,sign*(L*.5-.228)),.009,6)

def sill(s):
    rail = fair([(62,803),(476,803),(531,739),(580,724),(1245,724),(1300,736),(1356,803),
                 (4595,803),(4655,734),(4700,724),(5295,724),(5355,741),(5425,822),(5855,822)])
    if head:
        # The lead-car skirt drops in one continuous arc over the bogie
        # opening and rises into the nose return. Avoid the former flat
        # middle and the abrupt step at the rear of the panel.
        rail=fair([(62,803),(476,803),(531,739),(580,724),(1245,724),(1300,736),(1356,803),
                   (4595,803),(4655,770),(4700,742),(4900,706),(5100,698),
                   (5295,720),(5355,756),(5425,800),(5520,830),(5650,842),(5855,822)])
    if not head:
        rail=fair([(62,803),(398,803),(473,724),(1300,724),(1360,803),(4640,803),
                   (4700,724),(5527,724),(5602,803),(5938,803)])
    def bottom(u):
        return keel(u) if head else 662
    def lower(u,v,off=0):
        x=abs(point(min(u,5760),2,s)[0]) if head else abs(point(u,2,s)[0])
        t=(v-bottom(u))/(rail(u)-bottom(u))
        x-=t*(.115+.095*t)*smooth((rail(u)-710)/92)
        if head:
            x-=smooth((u-5430)/400)*sin(pi*t)*.115
            x+=smooth((u-5430)/400)*(.29*t-.117*smooth((u-5740)/115))
        return [s*(x+off),Y(v),Z(u+head*smooth((u-5560)/295)*(-50*sin(t*pi)+t*7))]
    vents=[(1435,1741),(1801,2107),(2708,2911),(3446,3752),(3794,4100),(4233,4539)]
    def patch(a,b,top,bot,mat='white',off=0):
        us=np.linspace(a,b,max(2,int((b-a)/[15,30,70][level])+1))
        pts=[]; tex=[]
        for u in us:
            row=[]; uv=[]
            for f in np.linspace(0,1,[8,5,3][level]):
                row.append(lower(u,top(u)*(1-f)+bot(u)*f,off))
                uv.append([(u-a)/(b-a),f])
            pts.append(row);tex.append(uv)
        n=unit(np.cross(np.gradient(pts,axis=1),np.gradient(pts,axis=0)))*s
        grid(mat,pts,n,tex)
        return np.array(pts)
    if s<0:
        vents=[(1450,1780),(2725,2925),(4200,4510)]
    if not head:
        vents=([(1460,1760),(1830,2130),(3770,4070),(4140,4440)] if motor else [(2090,2360),(3340,3640)])
        if car==5: vents=[(1530,1880),(2530,2880),(3580,3930)]
        if s<0 and car in (3,4,7): vents=[(2180,2380),(3710,4490)]
        if s<0 and motor and car in (2,6): vents=[(1560,1810),(2640,2860),(4150,4500)]
    last=62
    for a,b in vents:
        fairing_inset=-.018 if head else 0
        patch(last,a,bottom,rail,'white',fairing_inset)
        patch(a,b,bottom,fixed(693),'white',fairing_inset)
        patch(a,b,fixed(781),rail,'white',fairing_inset)
        # The oblique cooling bank has actual blades; flat punched covers use alpha.
        fins = s<0 and b>4400 and level<2
        panel=patch(a,b,fixed(693),fixed(781),'slots' if not fins else 'under',
                   (-.083 if fins else fairing_inset))
        if fins:
            panel[:,:,0]+=s*.083
            for v in np.linspace(696,778,13):
                lip=np.array([lower(a,v),lower(b,v)])
                inside=lip-[s*.052,.023,0]
                grid('white',np.stack((lip,inside)),(s*.4,-1,0)/np.linalg.norm([.4,1,0]))
                grid('metal',np.stack((lip,inside))-[s*.001,0,0],(-s*.4,1,0)/np.linalg.norm([.4,1,0]))
        wall=patch(a,b,fixed(693),fixed(781),'under',-.105 if head else -.085)
        for edge,back,n in [(panel[0],wall[0],(0,0,-1)),(panel[-1],wall[-1],F),
                            (panel[:,0],wall[:,0],(0,-1,0)),(panel[:,-1],wall[:,-1],U)]:
            grid('frame',np.stack((edge,back),axis=1),n)
        last=b
    # Lead-car skirt sits just outside the shell as a visible continuous
    # fairing; the old zero-offset patch was coplanar and disappeared.
    patch(last,5855 if head else 5938,bottom,rail,'white',-.018 if head else 0)
    if head and level<2:
        for edge in (rail,bottom):
            tube('seam',[lower(u,edge(u),.037) for u in np.linspace(62,5855,48)],.005,6,False)
    if level==0:
        if not head:
            for a,b in [(351,416),(2945,3020),(3130,3186),(4565,4623),(5650,5720)]:
                if any(max(a,start)<min(b,stop) for start,stop in vents): continue
                loop=[lower(a,v,.004) for v in np.linspace(698,758,7)]
                loop.extend(lower(b,v,.004) for v in np.linspace(758,698,7))
                tube('seam',loop+loop[:1],.004,5,False)
                rod('frame',lower(a+18,707,.006),lower(b-18,707,.006),.009,7)
        for u in (412,1398,1778,2130,2610,3082,3429,3771,4195,4566,5117):
            if any(a<u<b for a,b in vents): continue
            tube('seam',[lower(u,v,.001) for v in np.linspace(662,rail(u),10)],.004,5)
        for u in range(95,5110,104):
            a=np.array(lower(u,669))
            rod('frame',a,a+[s*.006,0,0],.014)
        for aa,bb in [(62,460),(1364,4590)]:
            tube('seam',[lower(u,790) for u in np.linspace(aa,bb,32)],.004,6)
    if head:
        # Swept snowplough with a recessed waist, flared toe and two
        # inspection plates. Both sides share one smooth centre tangent.
        def pilot(f,t):
            x,y,z=lower(5855,keel(5855)*(1-t)+822*t)
            return np.array([x*f,y,z-(.072+.118*t)*(1-f*f)])
        fs=np.linspace(0,1,[19,11,6][level])
        p=np.array([[pilot(f,t) for t in np.linspace(0,1,[8,5,3][level])] for f in fs])
        normals=unit(np.cross(np.gradient(p,axis=0),np.gradient(p,axis=1)))*s
        normals[0,:,0]=0
        grid('white',p,unit(normals))
        grid('under',np.stack((p[:,-1],p[:,-1]+[0,0,.25]),axis=1),(0,-1,0))
        if level<2:
            # Small paired inspection plates at the nose, not a long side
            # cooling bank. They sit on the skirt with a shallow frame.
            plate=patch(5710,5815,fixed(704),fixed(758),'slots',.045)
            back=patch(5710,5815,fixed(704),fixed(758),'under',.030)
            for edge,inside,n in [(plate[0],back[0],(0,0,-1)),
                                  (plate[-1],back[-1],F),
                                  (plate[:,0],back[:,0],(0,-1,0)),
                                  (plate[:,-1],back[:,-1],U)]:
                grid('frame',np.stack((edge,inside),axis=1),n)
            path=[pilot(f,t) for f in (.39,.65) for t in (np.linspace(1,.74,6) if f==.39 else np.linspace(.74,1,6))]
            tube('joint',path,.004,5,False)
            for f in np.linspace(.435,.615,4):
                bolt=pilot(f,.91)
                rod('frame',bolt+[0,0,.006],bolt-[0,0,.005],.013,8)
    us=np.linspace(62,5855 if head else 5938,300//(level+1))
    p=np.array([lower(u,rail(u)) for u in us])
    grid('under',np.stack((p,p-[s*.134,0,0]),axis=1),(0,-1,0))
    grid('under',np.stack((p-[s*.134,0,0],[point(u,2,s)-[s*.134,0,0] for u in us]),axis=1),(-s,0,0))

def gear():
    global group
    for label,center in [('A',5000),('B',931)]:
        group='bogey_'+label
        box('frame',(0,.568,0),(2.29,.245,.42))
        for s in [-1,1]:
            x=s*.995
            box('frame',(x,.569,0),(.215,.24,2.56))
            for y in (.628,.687,.747):
                rod('rubber',(s*.87,y,0),(s*.87,y+.045,0),.218,[24,12,8][level])
            for j in [-1,1]:
                z=j*1.25
                box('frame',(x,.442,z),(.228,.238,.312))
                rod('metal',(x,.43,z),(1.174*s,.43,z),.142,[24,16,8][level])
                rod('frame',(1.17*s,.43,z),(1.2*s,.43,z),.102,12)
                if level==0:
                    for t in np.arange(6)*pi/3:
                        v=.43+.106*sin(t); w=z+.106*cos(t)
                        rod('silver',(1.17*s,v,w),(1.19*s,v,w),.016,6)
                    rod('metal',(x,.41,z),(x,.54,z*.55),.057)
                    for i in range(6):
                        v=.47+i*.036
                        rod('rubber',(x,v,z-j*.224),(x,v+.025,z-j*.224),.091,14)
                    rod('silver',(x,.405,z*.69),(x,.7,z*.53),.026)
                    for i in range(2):
                        box('frame',(s*(.52+i*.126),.492,z+j*.26),(.115,.24,.205))
        # Parent rotates local Z onto world X. The game derives the radius
        # from local XY bounds, independent of axle length along local Z.
        if motor:
            for sign in (-1,1):
                rod('frame',(-.51,.48,sign*.831),(.51,.48,sign*.831),.192,16)
                box('metal',(.535*sign,.46,sign*1.075),(.195,.285,.59))
        group='wheel_'+label
        k=[52,28,16][level]
        rod('metal',(0,0,-1.07),(0,0,1.07),.088,k)
        for s in (-1,1):
            for a,b,r,mat in ((.705,.838,.43,'silver'),(.838,.851,.407,'frame'),(.851,.881,.216,'metal')):
                rod(mat,(0,0,s*a),(0,0,s*b),r,k)
            if level<2:
                rod('metal',(0,0,s*.412),(0,0,s*.508),.277,k)
                rod('silver',(0,0,s*.508),(0,0,s*.526),.262,k)
                for i in range(8):
                    a=pi*i/4
                    x,y=.275*sin(a),.275*cos(a)
                    rod('under',(x,y,s*.85),(x,y,s*.854),.033,8)
    group='Shell'

def save():
    counts=[0,0,0]
    with (dst/(key+'.bin')).open('wb') as out:
        for (lod,node,mat),parts in arrays.items():
            tri=np.concatenate(parts).astype('<f4')
            assert np.isfinite(tri).all(),(node,mat)
            counts[lod]+=len(tri)
            raw=tri.reshape(-1,8)
            vertices,indices=np.unique(raw.view('V32').ravel(),return_inverse=True)
            verts=vertices.view('<f4').reshape(-1,8)
            tag=f'{lod}/{node}/{mat}'.encode()
            out.write(struct.pack('<III',len(tag),len(verts),len(raw)))
            out.write(tag)
            for chunk in (verts[:,:3],verts[:,3:6],verts[:,6:],indices.astype('<i4')):
                out.write(chunk.tobytes())
    print('LOD triangles before wheel instancing:',counts)


def markings(s):
    # UV paths in the side-elevation frame. Reverse reading direction on
    # the opposite side, not the wing. Decals conform to the actual loft.
    def decal(u,v,w,h,x,y,tw,th,mat='insignia',read=True):
        texw,texh=(768,256) if mat=='insignia' else (512,512)
        def uv(a,t):
            f=(a-u)/w
            if read and s<0: f=1-f
            return [(x+tw*f)/texw,(y+th*t)/texh]
        lo=lambda a:angle(a,v)
        hi=lambda a:angle(a,v+h)
        skin(mat,np.linspace(u,u+w,14 if level==0 else 6),lo,hi,12 if level==0 else 6,s,.004,uv=uv)
    if head:
        dx=0 if std else 212
        decal(4170+dx,263 if std else 250,276,95,5,5,276,95)
        decal(4452+dx,250 if std else 237,158,126,290,5,158,126,read=False)
        decal(4395,501,177,42,574,5,177,42) if std else decal(4395,503,177,35,256,402,250,62,'numbers')
    decal(2815,101,488,87,5,150,488,87)
    decal(3317,100,82,93,465,5,82,93)
    if level<2:
        decal(2850,587,191,35,510,207,191,35)
        if first and std:
            decal(1192,496,232,45,510,155,232,45)
        else:
            decal(1192 if head else 856,496,232,45,0 if std else 256,(car-1)*49+2,248,47,'numbers')
    if head and not std:
        for u,w in [(1130,23),(1231,122),(3741,23)]:
            v=136
            skin('seal',np.linspace(u-w/2,u+w/2,4),lambda a:angle(a,v-14),lambda a:angle(a,v+14),4,s,.004)
    if not head:
        for u in ([1090,4910] if car==5 else [727,5258]):
            skin('mask',np.linspace(u-67,u+67,7),lambda a:angle(a,117),lambda a:angle(a,153),4,s,.004)
            skin('seal',[u+88,u+108],lambda a:angle(a,123),lambda a:angle(a,148),4,s,.004)
        if not level:
            # Sill, door gutter, an equipment hatch and inset release handle.
            for u in ([845,5145] if car==5 else [461,5519]):
                box('metal',(s*1.59,Y(551),Z(u)),(.075,.03,.65))
                for v in (106,510):
                    box('metal',(s*1.679,Y(v),Z(u-76)),(.012,.062,.022))
            for u in [161,5860]:
                for v in [122,264,404,531,618]:
                    x=point(u,angle(u,v),s)[0]
                    rod('metal',(x,v*-SY+3.7,Z(u)),(x+s*.004,v*-SY+3.7,Z(u)),.01,6)
    if head and not std and level<2:
        for u in (4193,4349):
            line=[]
            for v in np.linspace(500,231,18):
                x=point(u,angle(u,v),s)[0]
                line.append([x+.036*s,Y(v),Z(u)])
            for j,sign in [(0,-1),(-1,1)]:
                x,y,z=line[j]
                arc=[[x-s*.036*(1-cos(t)),y+sign*.036*sin(t),z] for t in np.linspace(0,pi/2,8)[1:]]
                line=arc[::-1]+line if j==0 else line+arc
            tube('silver',line,.011)

def nose_equipment():
    # A vertical lighting rack behind the raked common cover. The upper
    # lip, sill and side returns meet the lens boundary, never its centre.
    rear=Z(4920)
    top_y,low_y=Y(89),Y(150)
    box('mask',(0,(top_y+low_y)/2,rear), (1.19,top_y-low_y,.026))
    for side in (-1,1):
        def uv(u,f):
            return [(5+244*(1-side*f))/768,(150+87*(u-5480)/95)/256]
        skin('insignia',np.linspace(5480,5575,12),fixed(0),fixed(.151),12,side,.005,uv=uv)
        for fn,y,sign in [(brow,top_y,-1),(divider,low_y,1)]:
            edge=np.array([point(fn(t),t,side) for t in np.linspace(0,.19,[17,9,5][level])])
            back=np.array([[side*.595*f,y,rear] for f in np.linspace(0,1,len(edge))])
            panel=np.stack((edge,back),axis=1)
            grid('mask',panel,(0,sign,0))
            grid('seal',panel-[0,sign*.006,0],(0,-sign,0))
        edge=[point(u,.19,side) for u in np.linspace(brow(.19),divider(.19),10)]
        back=[[side*.595,y,rear] for y in np.linspace(top_y,low_y,10)]
        grid('mask',np.stack((edge,back),axis=1),(-side,0,0))
        # All six optical axes are horizontal. The rim is ahead of the
        # bulb and the spun metal reflector flares out towards the glass.
        k=[24,12,6][level]
        for x in (.082,.246,.448):
            c=np.array([x*side,3.174,Z(4942)])
            ring=np.linspace(0,2*pi,k+1)
            radial=np.stack((np.cos(ring),np.sin(ring),np.zeros_like(ring)),axis=-1)
            bowl=np.array([c+r*radial+[0,0,z] for r,z in [(.04,.041),(.062,.021),(.076,0)]])
            grid('silver',bowl,unit(-radial+[0,0,-1]))
            grid('frame',np.stack((bowl[-1],c+.084*radial)),(0,0,-1))
            rod('redlamp' if x>.3 else 'headlamp',c+[0,0,.049],c+[0,0,.017],.058,k)
    box('under',(0,1.78,-9.2),(1.68,.29,1.2))
    box('console',(0,2.31,-9.25),(1.42,.15,.52),.13)
    box('console',(0,2.12,-9.17),(1.37,.44,.42))
    for x in [-.4,0,.4]:
        box('seal',(x,2.445,-9.3),(.328,.17,.075),-.28)
        box('led',(x,2.45,-9.255),(.298,.128,.011),-.28)
        if level==0:
            for t in range(7):
                box('metal',(x+.037*(t-3),2.398,-9.108),(.022,.014,.022))
    box('seat',(0,1.96,-8.336),(.52,.124,.5))
    box('seat',(0,2.268,-8.08),(.52,.711,.105),.103)
    box('floor',(0,1.501,-7.737),(2.43,.14,3.55))
    box('liner',(0,2.22,-6.612),(2.48,1.89,.065))

def top():
    if head and not std:
        # Nine trapezoidal raised caps and a tapered leading ramp.
        box('metal',(0,3.695,Z(2073)),(1.56,.046,4014*SZ))
        for u in [162,711,1260,1809,2358,2907,3456,3613,3921]:
            z=Z(u)
            box('white',(0,3.808,z),(1.334,.201,.427))
            box('metal',(0,3.91,z),(1.304,.014,.417))
            for j in range(4):
                box('liner',(0,3.92+.021*j,z),(1.13-.022*j,.022,.398-.019*j))
            if level<2:
                box('frame',(0,4.01,z),(.217,.04,.094))
        for a,b in zip([66,472,1020,1570,2118,2666,3214,3554,3705,3847,3995],
                       [472,1020,1570,2118,2666,3214,3554,3705,3847,3995,4080]):
            box('white',(0,3.805,Z((a+b)/2)),(1.284,.201,(b-a)*SZ-.007))
        for s in (1,-1):
            grid('white',[[[s*.64,3.70,Z(4080)],[s*.64,3.904,Z(4080)]],
                          [[s*.64,3.57,Z(4350)],[s*.64,3.618,Z(4350)]]],(s,0,0))
        box('white',(0,3.75,Z(4215)),(1.279,.022,1.193),-.24)
    elif head:
        # 2309 / 2455: flush dark gasket surrounding a recessed centre panel.
        # Paint is applied over the section instead of importing the old roof run.
        for s in (-1,1):
            for a,b,t,mat,off in [(83,3920,.214,'seam',.002),(120,3875,.178,'liner',.004),
                                   (3968,3983,.141,'orange',.004)]:
                skin(mat,np.linspace(a,b,34),fixed(0),fixed(t),10,s,off)
            if level<2:
                tube('seam',[point(u,.43,s) for u in np.linspace(84,4897,120)],.004,6)
            for u in range(286,3871,447):
                box('metal',(s*.41,3.676,Z(u)),(.094,.043,.125))
    else:
        if car not in (4,6):
            for sign in ([-1,1] if car==3 else ([-1] if car==7 else [1])):
                for s in (1,-1):
                    points=[]
                    for z in np.linspace(0,2.33,20):
                        offset=.148*smooth(z/.48)*smooth((2.33-z)/.48)
                        points.append([[s*x,3.675+offset-.06*x*x,sign*(9.72+z)] for x in np.linspace(0,.651,14)])
                    grid('white',points,(0,1,0))
                    a=np.array(points)[:,-1]
                    grid('white',np.stack([a,a-[0,.172,0]],axis=1),(s,0,0))
        if car in (4,6):
            sign = -1 if car==4 else 1
            # Insulated mounting pads and a correctly terminated HV feeder.
            z=sign*9.4
            box('white',(0,3.722,z),(1.149,.082,2.1))
            for j in [-1,1]:
                box('metal',(j*.389,3.797,z),(.069,.086,1.78))
            pole=sign*7.831
            for x in (-.215,.215):
                rod('oxide',(x,3.69,pole),(x,4.183,pole),.042,12)
                for h in range([10,6,3][level]):
                    y=3.721+h*.416/[9,5,2][level]
                    rod('oxide',(x,y,pole),(x,y+.021,pole),.103,14)
            rod('frame',(-.226,4.18,pole),(.226,4.18,pole),.018)
            tube('frame',[(0,4.18,pole),(0,4.205,sign*8.31),(0,4.152,sign*8.813)],.018)
            for x in (-.135,.135):
                tube('silver',[(x,3.723+.426*sin(t),sign*(10.561-.527*(1-cos(t)))) for t in np.linspace(0,pi/2,15)],.014)
            for s in (-1,1):
                # Fairings taper into the roof rather than ending as vertical walls.
                for a,b,flip in [(6.42,7.02,1),(10.76,11.79,-1)]:
                    pp=[]
                    for t in np.linspace(0,1,14):
                        height=.189*(t if flip==1 else 1-t)
                        pp.append([[s*.61*f,3.679+(height+.03)*(1-f**4),sign*(a+(b-a)*t)]
                                   for f in np.linspace(0,1,11)])
                    grid('white',pp,unit(np.cross(np.gradient(pp,axis=0),np.gradient(pp,axis=1)))*s*sign)
                    edge=np.array(pp)[-1 if flip==1 else 0]
                    grid('liner',np.stack([edge,edge-[0,.245,0]]),[0,0,sign*flip])
        if car in (4,5):
            sign=1 if car==4 else -1
            # Opposed inter-car cable boots on the 04/05 junction.
            for x in [-.26,.26]:
                z=sign*11.925
                rod('oxide',(x,3.69,z),(x,4.01,z),.045,10)
                for j in range(8):
                    y=3.714+j*.038
                    rod('oxide',(x,y,z),(x,y+.015,z),.091,12)
                rod('frame',(x,4.011,z),(x,4.011,z+sign*.183),.027)
                tube('rubber',[(x+.054*sin(t*6*pi),4.011+.054*cos(t*6*pi)-.054,
                                sign*(12.108+t*.392)) for t in np.linspace(0,1,42 if level==0 else 17)],.016,8)
            for s in (-1,1):
                shell=[]
                for t in np.linspace(0,1,18):
                    shell.append([[s*x,3.675+.312*smooth(t)*(1-(x/.493)**4),sign*(9.32+2.41*t)] for x in np.linspace(0,.493,10)])
                grid('white',shell,unit(np.cross(np.gradient(shell,axis=0),np.gradient(shell,axis=1)))*s*sign)
                edge=np.array(shell)[-1]
                grid('liner',np.stack([edge,edge-[0,.32,0]]),[0,0,sign])

def collector():
    global group
    # The knee and the two collector forks rotate independently; horn ends
    # are swept, both carbon shoes ride on a level articulated head.
    group='Base'
    k=[16,10,6][level]
    for x,z in ((-.38,-.57),(.38,-.57),(0,.65)):
        box('metal',(x,-.407,z),(.286,.224,.302))
        rod('oxide',(x,-.312,z),(x,-.035,z),.062,k)
        for h in range([6,4,2][level]):
            y=-.30+.241*h/[5,3,1][level]
            rod('oxide',(x,y,z),(x,y+.023,z),.126,k)
    for s in [-1,1]:
        box('frame',(s*.299,0,0),(.058,.072,1.362))
        box('frame',(0,0,.602*s),(.819,.072,.069))
    rod('metal',(0,.042,-.618),(0,.042,.522),.064,k)
    rod('frame',(-.345,0,0),(.345,0,0),.089,k)
    if level==0:
        for j in range(11):
            rod('rubber',(0,.043,-.58+j*.033),(0,.043,-.564+j*.033),.079,k)
    rod('metal',(-.303,0,.532),(.299,0,.532),.028,k)
    group='Lower'
    box('frame',(0,0,.765),(.13,.114,1.53))
    rod('metal',(-.159,0,1.53),(.159,0,1.53),.072,k)

    rod('metal',(.068,.011,0),(.068,.011,1.53),.022,k)
    group='Joint'
    rod('metal',(-.139,0,0),(-.139,-.165,0),.026,k)
    rod('frame',(-.158,-.165,0),(-.113,-.165,0),.041,k)
    group='Link'
    rod('frame',(0,0,0),(0,0,1.53),.016,k)
    group='Fork'
    for s in (-1,1):
        rod('frame',(s*.109,0,0),(s*.55,0,-1.66),.029,k)
        if level<2:
            rod('silver',(s*.109,0,0),(s*.34,0,-.85),.035,k)
            rod('rubber',(s*.144,0,-.14),(-s*.5,0,-1.60),.006,5)
    rod('metal',(-.16,0,-.178),(.16,0,-.178),.024,k)
    group='Shoe'
    rod('frame',(-.62,0,0),(.62,0,0),.03,k)
    for s in (-1,1):
        rod('metal',(s*.54,.071,-.22),(s*.54,.071,.22),.025,k)
        box('rubber',(0,.105,s*.17),(1.498,.03,.061))
        for sign in (1,-1):
            tube('frame',[(sign*(.74+.25*sin(t)),.09-.196*(1-cos(t)),s*.17) for t in np.linspace(0,1.47,k)],.019,k)
            rod('metal',(s*.54,0,0),(s*.54,.084,.169*sign),.016,k)
    group='Shell'

def pipes():
    # Keep the nose-end coupling stowed inside the fairing.
    rod('metal',(.47,.743,Z(75)),(.47,.743,Z(5640 if head else 5925)),.031,10)
    for e in ([1] if head else [-1,1]):
        z=e*(L/2-.316)
        box('frame',(0,.812,z),(.342,.201,.593))
        box('metal',(0,.839,e*(L/2-.058)),(.416,.27,.112))
        tube('metal',[(.47,.743,z),(.47,.777,z+e*.063),(.47,.843,z+e*.157)],.031)
        group_z=z+e*.157
        rod('orange',(.47,.843,group_z),(.47,.843,group_z+e*.043),.047)
    if head:
        tube('rubber',[(.47,.743,Z(5640)),(.42,.63,Z(5590)),(.25,.51,Z(5590)),(.19,.6,Z(5610))],.027)
        rod('metal',(.19,.6,Z(5610)),(.19,.69,Z(5610)),.054)
        box('frame',(0,.796,Z(5660)),(.415,.25,.732))
        box('under',(0,.285,Z(5580)),(.98,.189,.635))
    for z in [-5.42,-2.4,.652,3.61,5.87]:
        box('frame',(0,.54,z),(2.49,.56,2.817 if z!=5.87 else 1.56))


def furnishings():
    global group
    group='Interior'
    start,end=(-5.70 if head else -11.95),11.95
    length=end-start
    mid=(start+end)*.5
    box('floor',(0,1.312,mid),(3.225,.101,length))
    if not head:
        for e in (-1,1):
            z=e*(8.975 if car==5 else 10.573)
            box('metal',(0,1.326,z),(3.316,.076,.918))
            for x in (-1.055,1.055):
                box('wood',(x,2.269,z-e*.703),(1.081,1.836,.062))
                box('silver',(x,2.419,z-e*.661),(.066,.35,.043))
    for s in (-1,1):
        box('liner',(s*1.19,2.983,mid),(.503,.056,length))
        box('metal',(s*.996,3.053,mid),(.033,.056,length))
        box('linen',(s*.799,3.261,mid),(.388,.075,length))
        box('led',(s*.603,3.337,mid),(.208,.05,length))
        if level==0:
            for z in np.arange(start+.685,end,.928):
                rod('silver',(s*1.014,3.061,z),(s*1.105,3.271,z),.013,6)
    box('rest',(0,3.396,mid),(1.43,.08,length))
    for z,direction in [(start,1),(end,-1)]:
        box('wood',(0,2.302,z),(2.29 if head and direction==1 else 2.668,1.882,.065))
        box('liner',(0,2.199,z+direction*.058),(.792,1.67,.043))
        box('silver',(0,2.327,z+direction*.085),(.017,1.36,.025))
        box('seal',(0,3.141,z+direction*.081),(1.36,.159,.051))
        box('orange',(0,3.148,z+direction*.11),(.971,.049,.009))
        box('frame',(.943,2.618,z+direction*.08),(.451,.261,.028))
        box('monitor',(.943,2.618,z+direction*.098),(.401,.211,.013))
    if level==2:
        group='Shell'
        return
    if car==5:
        # Galley at the front, with a separate service counter and food lockers.
        for s in (-1,1):
            box('wood',(s*1.12,1.871,-6.849),(.685,1.,2.68))
            box('rest',(s*1.12,2.386,-6.849),(.745,.048,2.75))
            box('silver',(s*1.19,2.853,-6.849),(.388,.341,2.734))
            for z in np.arange(-8.10,-5.64,.46):
                box('liner',(s*.774,1.856,z),(.026,.73,.428))
                box('metal',(s*.751,2.155,z),(.025,.017,.144))
            if not std:
                for z in (-4.573,-2.577):
                    box('rest',(s*.975,2.076,z),(1.03,.056,.614))
                    box('metal',(s*.975,1.716,z),(.084,.728,.086))
                    for side in [-1,1]:
                        box('velvet',(s*.975,1.798,z+side*.578),(1.041,.166,.399))
                        box('velvet',(s*.975,2.079,z+side*.784),(1.041,.727,.132))
    if level==0:
        for z in np.arange(start+4.1,end-1,5.14):
            box('liner',(0,3.169,z),(.584,.338,.104))
            box('seal',(0,3.159,z+.053),(.534,.291,.009))
            box('monitor',(0,3.159,z+.06),(.484,.263,.007))
            box('seal',(0,3.159,z-.053),(.534,.291,.009))
            box('monitor',(0,3.159,z-.06),(.484,.263,.007))
            for face in [-1,1]:
                box('led',(0,3.154,z+face*.064),(.431,.005,.001))
                for station in range(6):
                    x=(station-2.5)*.076
                    rod('orange' if station==2 else 'rest',(x,3.154,z+face*.064),(x,3.154,z+face*.066),.012,10)
                for w,y in [(.191,3.235),(.117,3.209),(.345,3.071)]:
                    box('linen',(0,y,z+face*.065),(w,.009,.002))
    # The exact row omissions at service partitions are provisional.
    seats=[-1.181,-.617,.617,1.181] if first else [-1.267,-.801,-.335,.618,1.105]
    count=(capacity+len(seats)-1)//len(seats)
    a,b = start+1.386,end-1.385
    if not head: a,b=-9.311,9.311
    if car==5: a,b=(-4.93 if std else -1.317),7.875
    for row,z in enumerate(np.linspace(a,b,count)):
        for index,x in enumerate(seats):
            if row*len(seats)+index>=capacity: break
            w=.499 if first else .433
            fabric='velvet' if first else 'seat'
            if level==0:
                # Rounded shoulder roll and a narrower separate headrest.
                box(fabric,(x,2.064,z-.006),(w,.679,.126),.104)
                box(fabric,(x,2.461,z+.034),(w*.866,.169,.127),.104)
                rod(fabric,(x-w*.433,2.532,z+.044),(x+w*.433,2.532,z+.044),.058,10)
                for sign in [-1,1]:
                    rod(fabric,(x+sign*w*.43,2.114,z),(x+sign*w*.43,2.391,z+.039),.052,8)
            else:
                box(fabric,(x,2.137,z),(w,.829,.126),.104)
            box(fabric,(x,1.786,z-.189),(w,.122,.481))
            if first:
                box('rest',(x,2.484,z+.043),(.32,.141,.136),.104)
            else:
                for d in (-1,1):
                    triangles('rest',[(x-.172,2.558,z+.042+d*.07),(x+.172,2.558,z+.042+d*.07),
                                      (x,2.299,z+.017+d*.07)],(0,-.104*d,.995*d))
                box('rest',(x,2.545,z+.045),(.344,.027,.146))
            if level==0:
                box('frame',(x,1.563,z-.12),(.171,.36,.194))
                box('metal',(x+w*.51,1.915,z-.175),(.038,.063,.386))
                box('floor',(x,2.137,z+.071),(w*.862,.279,.021),.104)
                box('silver',(x,2.28,z+.098),(.056,.028,.021))
                box('net',(x,1.858,z+.071),(w*.794,.147,.011))
                box('frame',(x,1.931,z+.075),(w*.794,.012,.014))
                box('rest',(x,1.862,z+.053),(w*.48,.119,.014))
                if first:
                    for side in (-1,1):
                        box('velvet',(x+side*.199,2.413,z-.031),(.066,.24,.146))
                    box('rest',(x,2.517,z+.049),(.297,.124,.157))
                    box('orange',(x-.072,2.522,z+.129),(.056,.013,.004))
                    box('frame',(x+.019,2.52,z+.129),(.109,.008,.004))
                else:
                    box('blue',(x,2.466,z+.106),(.048,.012,.004))
    group='Shell'

for level,D in enumerate((19,10,6)):
    for side in (1,-1):
        flank(side)
        if head: hood(side)
        sill(side)
        markings(side)
    baseplate()
    if head: nose_equipment()
    top()
    if car in (4,6): collector()
    gear()
    pipes()
    furnishings()
save()
