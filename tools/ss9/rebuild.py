"""SS9-0006 offline LOD0 loft. Metres, Y up. Requires numpy and shapely >= 2.1.
py -3 tools/ss9/rebuild.py <scratch>
godot --headless --script res://tools/ss9/pack.gd -- <scratch> <original-0006.scn> <output.scn>
Only the original running gear, auxiliaries and animated collector are donors.
"""
import sys
from pathlib import Path
from collections import defaultdict
import numpy as np
from shapely import Polygon, box as rect, constrained_delaunay_triangles, get_coordinates, union_all

D = Path(sys.argv[1])
X,Y,Z = np.eye(3)
PI = np.pi
lin = np.linspace
batches = defaultdict(list)
# (x,z) sign pairs: one quadrant, two sides at one end, or all.
ALL = [(1,1),(-1,1),(1,-1),(-1,-1)]
ENDS = [(1,1),(-1,-1)]
ONE = [(1,1)]
group, copies = "Shell", ALL


def unit(v):
    return v / np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)


def faces(mat, p, facing, normals=None):
    """Clockwise in Godot. Invert winding, not lighting, at each mirror."""
    p = np.asarray(p).reshape(-1,3,3)
    cross = np.cross(p[:,2]-p[:,0],p[:,1]-p[:,0])
    ok = np.linalg.norm(cross,axis=1)>1e-10
    n = np.broadcast_to(facing,cross.shape)
    flip = ((cross*n).sum(axis=1)<0)
    nn = unit(cross)[:,None,:]*np.where(flip,-1.,1.)[:,None,None] if normals is None else np.asarray(normals).reshape(-1,3,3)
    a = np.concatenate((p,np.broadcast_to(nn,p.shape)),axis=2)
    a[flip] = a[flip,::-1]
    a=a[ok]
    if not len(a): return
    for sx,sz in copies:
        m=np.array([sx,1,sz]*2)
        batches[group,mat].append(a[:,::sx*sz]*m)


def grid(mat, rows, facing=None, normals=None):
    p=np.asarray(rows)
    ix=np.arange(p.shape[0]*p.shape[1]).reshape(p.shape[:2])[:-1,:-1].ravel()
    w=p.shape[1]
    idx=(ix[:,None]+np.array([0,1,w,w,1,w+1])).reshape(-1,3)
    nn=None if normals is None else np.broadcast_to(normals,p.shape).reshape(-1,3)[idx]
    faces(mat,p.reshape(-1,3)[idx],nn.mean(1) if facing is None else facing,nn)


def block(mat, c, dims, axes=(X,Y,Z)):
    h=np.asarray(axes)*np.array(dims)[:,None]/2
    for a,b,d in [(h[0],h[1],h[2]),(h[2],h[0],h[1]),(h[1],h[2],h[0])]:
        for s in [-1,1]:
            grid(mat,[[c+s*a+i*b+j*d for i in (-1,1)] for j in (-1,1)],s*a)


def sweep(mat, pts, radius, ref, count=10, cap=True):
    pts=np.asarray(pts)
    t=unit(np.gradient(pts,axis=0))
    u=unit(np.cross(t,ref))
    v=np.cross(t,u)
    a=lin(0,2*PI,count+1)[:,None]
    n=u[:,None,:]*np.cos(a)+v[:,None,:]*np.sin(a)
    shell=pts[:,None,:]+n*radius
    grid(mat,shell,normals=n)
    if cap:
        for j,s in [(0,-1),(-1,1)]:
            grid(mat,[shell[j],np.broadcast_to(pts[j],shell[j].shape)],t[j]*s)


def rod(mat,a,b,r,k=12):
    d=b-a
    sweep(mat,[a,b],r,X if abs(unit(d)[0])<.9 else Z,k)


def lathe(mat,c,axis,rings,k=32):
    """Axial profile travels from outer skirt to lip, then into the bowl."""
    u=unit(np.cross(axis,X if abs(axis[0])<.9 else Z))
    a=lin(0,2*PI,k+1)[:,None]
    radial=u*np.cos(a)+np.cross(axis,u)*np.sin(a)
    for (r,d),(r1,d1) in zip(rings,rings[1:]):
        n=unit(radial*(d1-d)+axis*(r-r1))
        grid(mat,[c+axis*d+radial*r,c+axis*d1+radial*r1],normals=np.stack([n,n]))


def rr(u,y,w,h,r=.01,k=6):
    r=min(r,h*.4999,w*.4999)
    a=lin(0,PI/2,k+1)
    return np.array([(u+sx*(w/2-r)+r*np.cos(t),y+sy*(h/2-r)+r*np.sin(t))
                     for j,(sx,sy) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]) for t in a+j*PI/2])


def coords(shape):
    return get_coordinates(constrained_delaunay_triangles(shape)).reshape(-1,4,2)[:,:3]


def patch(mat,poly,mapper,normal,depth=0):
    uv=coords(poly)
    if len(uv):
        n=normal(uv) if callable(normal) else np.broadcast_to(normal,uv.shape[:-1]+(3,))
        faces(mat,mapper(uv,depth),n.mean(1),n)


def rim(mat,uv,mapper,normal,profile):
    """Positive inset goes toward aperture centre. Optional 3rd value:
    normal tilt across a weld. Its height is unchanged (no raised bead)."""
    uv=np.vstack([uv,uv[0]])
    tangent=unit(np.roll(uv[:-1],-1,axis=0)-np.roll(uv[:-1],1,axis=0))
    inside=np.column_stack([-tangent[:,1],tangent[:,0]])
    # Ensure straight edges offset exactly, including small corner radii.
    inside=np.vstack([inside,inside[0]])
    outward=unit(normal(uv)) if callable(normal) else normal
    inward=unit(mapper(uv+inside*.001,0)-mapper(uv,0))
    for a,b in zip(profile,profile[1:]):
        rows=[mapper(uv+inside*t[0],t[1]) for t in (a,b)]
        nn=[unit(outward*(b[0]-a[0])+inward*((a[1]-b[1])+(b[0]-a[0])*(t[2] if len(t)>2 else 0))) for t in (a,b)]
        grid(mat,rows,normals=np.stack(nn))


# Profile fitted through the original atlas/mesh stations. Cubic nose rounding
# from the skirt through the rubbing band to the 1:2 inclined windscreen.
ys=np.array([.716,1.207,1.48,1.52,1.574,1.617,1.67,1.714,1.766,1.807,3.70,3.89,3.965,4.02,4.063,4.084])
zs=np.array([10.446,10.446,10.571,10.584,10.595,10.599,10.598,10.592,10.579,10.564,9.616,9.521,9.461,9.388,9.281,9.15])
def nose(y):
    return np.interp(y,ys,zs)


def front(uv,d=0):
    x,y=uv[...,0],uv[...,1]
    return x[...,None]*X+y[...,None]*Y+(nose(y)+d)[...,None]*Z


def fn(uv):
    y=uv[...,1]
    return unit(Z+((nose(y-.035)-nose(y+.035))/.07)[...,None]*Y)


def width(z):
    return 1.55-np.maximum(z-7.80,0)*.024


def side(uv,d=0):
    z,y=uv[...,0],uv[...,1]
    return (width(z)+d)[...,None]*X+y[...,None]*Y+z[...,None]*Z


def sn(uv):
    return unit(X+.024*(uv[...,0]>7.8)[...,None]*Z)


def skin(poly, paint, mapper, n, cuts, axis, inner):
    # Partition at changes of slope so triangulation cannot bridge a bend.
    for lo,hi in zip(cuts,cuts[1:]):
        panel=poly.intersection(rect(-1,lo,12,hi) if axis else rect(lo,0,hi,5))
        if panel.area<1e-9: continue
        for mat,zone in paint:
            patch(mat,panel.intersection(zone),mapper,n)
        patch(inner,panel,mapper,lambda uv:-n(uv),-.038)


def bands(a,b,c):
    def strip(l,h):
        return Polygon(l+h[::-1])
    return [('Blue',strip([(0,0),(12,0)],a)),('Orange',strip(a,b)),
            ('Ice',strip(b,c)),('Sky',strip(c,[(0,5),(12,5)]))]


def aperture(uv,mapper,n,pane,depth):
    rim('Seal',uv,mapper,n,[(0,-.041),(0,.002),(.006,.008),(.022,.009),(.030,.003),(.031,-depth),(.031,-.041),(0,-.041)])
    patch(pane,Polygon(uv).buffer(-.028),mapper,n,-depth)
    patch(pane,Polygon(uv).buffer(-.028),mapper,lambda t:-n(t),-depth-.004)


def sides():
    global group
    group='SideShell'
    # Reference image rectified between +/-7.215 m. The centre bay is wider.
    windows=[rr(z,3.589,.606,.274,.084,9) for z in (1.54,3.58,5.64)]
    cab=rr(9.005,3.147,.618,.758,.053,9)
    step=rr(8.25,1.453,.444,.177,.076,10)
    door=rr(8.25,2.787,.560,1.815,.019)
    duct=rect(0,2.268,7.188,3.187)
    outline=Polygon([(0,1.255),(9.02,1.255),(9.58,.716)]+[(nose(y)-.18,y) for y in ys if y<=3.70]+[(nose(3.805)-.18,3.805),(0,3.805)])
    wall=outline.difference(union_all([Polygon(w) for w in windows+[cab,step,door]]+[duct]))
    # UV anchors: 616..1172 px correspond to 5.178..7.803 m.
    a=[(0,1.784),(6.9,1.784),(7.33,1.777),(7.7,1.748),(8.05,1.687),(8.65,1.546),(9.39,1.34),(9.75,1.277),(10.1,1.246),(10.42,1.235)]
    b=[(z,y+h) for (z,y),h in zip(a,[.317,.317,.315,.30,.279,.22,.153,.124,.105,.10])]
    c=[(0,3.805),(5.36,3.805),(5.73,3.762),(6.36,3.62),(7.0,3.442),(7.52,3.25),(8.15,2.96),(8.72,2.67),(9.25,2.454),(9.72,2.326),(10.06,2.25),(10.45,2.217)]
    paint=bands(a,b,c)
    cuts=[0,5.36,7.8,10.6]
    skin(wall,paint,side,sn,cuts,0,'Lining')
    # Recessed door, black jamb behind it. Livery continues across the joint.
    rim('Seal',door,side,sn,[(0,-.04),(0,0),(.008,0),(.008,-.04),(0,-.04)])
    for mat,zone in paint: patch(mat,Polygon(door).buffer(-.007).intersection(zone),side,sn,-.002)
    patch('Lining',Polygon(door),side,lambda uv:-sn(uv),-.039)
    # Curved oblong gasket and recessed glass, not an opaque applique.
    group='Clerestory'
    for w in windows:
        aperture(w,side,sn,'Tint',.022)
        rim('Satin',w,side,sn,[(0,.003),(.004,.008),(.006,.008)])
    group='CabWindows'
    aperture(cab,side,sn,'Glass',.017)
    rim('Nickel',cab,side,sn,[(0,0),(.002,.011),(.017,.013),(.020,.008)])
    block('Blue',[1.537,3.723,8.49],[.098,.031,1.884])
    # Recessed foot pocket, closed back and return, tread and raised grip.
    group='CabSteps'
    rim('Blue',step,side,sn,[(0,0),(.004,.002),(.010,-.004),(.011,-.045)])
    rim('Shadow',step,side,sn,[(.011,-.044),(.011,-.242)])
    patch('Well',Polygon(step),side,sn,-.241)
    block('Iron',[1.408,1.382,8.25],[.222,.039,.333])
    for x in lin(1.32,1.515,8):
        block('Satin',[x,1.405,8.25],[.009,.009,.306])
    for z in (7.877,8.623):
        base=width(z)
        for y in (1.544,3.14):
            c0=base*X+y*Y+z*Z
            rod('Nickel',c0-X*.004,c0+X*.016,.039,20)
            rod('Iron',c0+X*.016,c0+X*.025,.025)
        handle(base,z,1.544,3.14,.106,.015)
    handle(width(10.022),10.022,1.674,2.225,.087,.012)
    rod('Nickel',np.array([1.519,2.871,8.54]),np.array([1.575,2.871,8.54]),.034)
    rod('Nickel',np.array([1.571,2.871,8.54]),np.array([1.574,2.875,8.383]),.014)


def handle(base,z,bot,top,reach,r):
    a=lin(0,PI/2,10)
    rad=reach*.59
    pts=[(base-.005,bot,z)]+[(base+reach-rad+rad*np.sin(t),bot+rad-rad*np.cos(t),z) for t in a]
    pts+=[(x,bot+top-y,z) for x,y,z in pts[::-1]]
    sweep('Nickel',pts,r,Z,12)


def radiator():
    global group
    group='CoolingBank'
    # 348 individual folded blades per wall. Rolled leading edges, 48 mm
    # return at an angle. Half-pitch at the mirror plane.
    count=174
    pitch=7.178/count
    lip=np.array([[1.567,-.012],[1.574,-.009],[1.576,-.005],[1.575,-.002],
                  [1.57,.001],[1.512,.021],[1.510,.017],[1.564,-.006]])
    p=np.empty((count,2,len(lip),3))
    p[:,:,:,0]=lip[:,0]
    p[:,:,:,1]=np.array([2.277,3.177])[None,:,None]
    p[:,:,:,2]=lip[:,1]+(np.arange(count)[:,None,None]+.5)*pitch
    for i in range(len(lip)):
        j=(i+1)%len(lip)
        e=lip[j]-lip[i]
        outward=unit(np.array([e[1],0,-e[0]]))
        faces('Louvre' if i<4 else 'Returns',
              p[:,[0,0,1,1,0,1],[i,j,i,i,j,j]],outward)
    block('Well',[1.398,2.72,3.599],[.025,1.02,7.198])
    for z in lin(.45,6.75,8):
        block('Iron',[1.457,2.728,z],[.096,.92,.032])
    for y,s in [(2.27,1),(3.185,-1)]:
        block('Returns',[1.49,y,3.6],[.19,.026,7.20])
        block('Satin',[1.566,y-.012*s,3.599],[.05,.067,7.198])
        block('Pearl',[1.585,y+.004*s,3.599],[.027,.037,7.198])
        block('Louvre',[1.599,y+.020*s,3.6],[.005,.005,7.2])
        for z in np.arange(.115,7.18,.23):
            rod('Satin',X*1.598+Y*y+Z*z,X*1.604+Y*y+Z*z,.008,6)
    block('Returns',[1.484,2.727,7.201],[.196,.971,.038])
    block('Pearl',[1.575,2.727,7.214],[.063,1.021,.055])
    block('Satin',[1.608,2.727,7.229],[.009,1.018,.012])


def front_shell():
    global group
    group='FrontShell'
    # Front panels stop at the tangent to the 180 mm corner fillet.
    a=[(0,1.276),(.56,1.271),(1.06,1.25),(1.32,1.235)]
    b=[(x,y+.10) for x,y in a]
    c=[(x,1.829+.388*(x/1.32)**1.7) for x in lin(0,1.32,27)]
    glass=rr(.635,3.194,1.12,.749,.018)
    marker=rr(.907,2.027,.447,.202,.031,8)
    # The surrounding weld is formed solely in the normal field.
    weld=rr(.907,2.027,.540,.273,.046,8)
    main=rect(0,.716,1.32,3.805)
    panel=main.difference(union_all([Polygon(glass),Polygon(weld),rect(0,3.735,.209,3.81)]))
    skin(panel,bands(a,b,c),front,fn,[*ys[:11],3.805],1,'Lining')
    group='CabWindows'
    aperture(glass,front,fn,'Glass',.018)
    rim('Iron',glass,front,fn,[(0,.004),(.006,.013),(.013,.013),(.016,.009)])
    # Windshield wiper, hinge boss and narrow rubber blade.
    c0=np.array([.62,3.655,nose(3.655)])
    rod('Iron',c0-Z*.01,c0+Z*.078,.032)
    rod('Iron',c0+Z*.07,np.array([.32,3.17,nose(3.17)+.055]),.013)
    rod('Seal',np.array([.221,2.925,nose(2.925)+.036]),np.array([.422,3.415,nose(3.415)+.036]),.016)

    group='WeldNormals'
    # Partition the actual paint at each edge of a 9 mm pressed groove.
    # Tilt normals into the valley, keep positions exactly on the nose skin.
    from shapely import points, get_x, get_y, shortest_line, get_point
    loop=Polygon(weld)
    for (d0,n0),(d1,n1) in zip([(0,0),(.0022,.85),(.0045,0),(.0068,-.85)],
                               [(.0022,.85),(.0045,0),(.0068,-.85),(.009,0)]):
        strip=loop.buffer(-d0).difference(loop.buffer(-d1))
        for mat,zone in bands(a,b,c)[2:]:
            uv=coords(strip.intersection(zone))
            closest=get_point(shortest_line(points(uv),loop.boundary),1)
            delta=uv-np.stack([get_x(closest),get_y(closest)],-1)
            k=np.clip((np.linalg.norm(delta,axis=-1)-d0)/(d1-d0),0,1)
            inward=unit(delta[...,0,None]*X+delta[...,1,None]*(Y-.501*Z))
            nn=unit(fn(uv)+inward*(n0+(n1-n0)*k)[...,None])
            faces(mat,front(uv),fn(uv).mean(1),nn)
    for mat,zone in bands(a,b,c)[2:]:
        patch(mat,loop.buffer(-.009).difference(Polygon(marker)).intersection(zone),front,fn)
    patch('Lining',Polygon(weld).difference(Polygon(marker)),front,lambda u:-fn(u),-.038)
    group='TwinLamps'
    rim('Satin',marker,front,fn,[(0,0),(.002,.004),(.010,.004),(.013,0),(.014,-.115)])
    rim('Seal',marker,front,fn,[(.011,0),(.016,.0005),(.020,-.005),(.020,-.078)])
    patch('Lens',Polygon(marker).buffer(-.017),front,fn,-.004)
    patch('Iron',Polygon(marker),front,fn,-.143)
    axis=unit(Z+.501*Y)
    for x,kind in [(.801,'Crystal'),(1.011,'Ruby')]:
        center=np.array([x,2.027,nose(2.027)])-.038*axis
        optic(center,axis,.087,.088,kind)
    # Service sockets below the lamps.
    for x in [.767,.895]:
        h=X*x+Y*1.548+Z*10.576
        lathe('Nickel',h,Z,[(.048,-.012),(.048,.027),(.041,.034),(.032,.034),(.032,.009)],16)
        rod('Iron',h,h+Z*.017,.033)


def optic(c,axis,r,depth,kind,reflector='Mirror'):
    # SS9 specific dimensions. Parabolic reflector + socket + pear bulb.
    # The glazing is a shallow pressed crown below the retaining ring.
    lathe('Seal',c,axis,[(r*1.085,-depth),(r*1.085,.002),(r*1.04,.009),(r,.007),(r*.96,-.012),(r*.96,-depth)],40)
    lathe('Nickel',c,axis,[(r*1.018,.006),(r*1.016,.009),(r*.978,.009),(r*.963,.004)],40)
    lathe(reflector,c,axis,[(t*r,depth*(-1+.81*t*t)) for t in lin(1,.16,10)],40)
    lathe('Iron',c,axis,[(.17*r,-depth),(.17*r,-.78*depth),(0,-.78*depth)],20)
    lathe(kind,c,axis,[(.105*r,-.80*depth),(.14*r,-.66*depth),(.12*r,-.58*depth),(.08*r,-.54*depth),(0,-.52*depth)],24)
    if kind=='Ruby':
        lathe('RedLens',c,axis,[(.75*r,-.26*depth),(.68*r,-.209*depth),(0,-.19*depth)],32)
    else:
        for t in [.34,.59,.85]:
            lathe('Ridge',c,axis,[(t*r,-.011),(t*r-.002,-.009)],40)
    lathe('Lens',c,axis,[(t*r,-.002-.008*t*t) for t in lin(.98,0,7)],48)


def roof():
    global group,copies
    group='Canopy'
    # Cylinder at the nose meets the inclined skin at y=3.735. The bezel
    # is on its own flat plane; the reflector can be seen down the barrel.
    copies=ENDS
    c=Z*9.568+Y*3.961
    optic(c,Z,.166,.189,'Crystal')
    lathe('Sky',c,Z,[(.201,-.72),(.201,-.018),(.198,.001),(.178,.002),(.177,-.025)],48)
    rod('Iron',c-Z*.75,c-Z*.207,.19,40)
    copies=ALL
    # Rectangular-to-round surround and fairing, one half per quadrant.
    a=lin(-PI/2,PI/2,49)
    q=np.stack([np.cos(a),np.sin(a)],1)
    outer=q/np.max(np.abs(q),axis=1)[:,None]*.209
    outer[:,1]=np.where(outer[:,1]<0,outer[:,1]*.226/.209,outer[:,1])
    # Intersect each upper ray with the quarter-circle of the casing.
    for i,(dx,dy) in enumerate(q):
        if dy>0 and min(outer[i])>.079:
            b=.079*(dx+dy)
            outer[i]=q[i]*(b+np.sqrt(b*b+.130**2-2*.079**2))
    uv=outer+[0,3.961]
    inner=c+q[:,0,None]*X*.202+q[:,1,None]*Y*.202
    edge=uv[:,0,None]*X+uv[:,1,None]*Y+Z*(9.564+np.maximum(3.805-uv[:,1,None],0)*.5)
    grid('Sky',[edge,inner],Z,normals=np.broadcast_to(Z,(2,len(edge),3)))
    def strip(rows,n): grid('Sky',rows,n)
    # Rounded, receding upper shoulders, not a square box around the optic.
    a=lin(0,PI/2,13)
    def fairing(z):
        return np.vstack([[.209,3.805,z],X*(.079+.130*np.cos(a[:,None]))+Y*(4.04+.13*np.sin(a[:,None]))+Z*z,[0,4.17,z]])
    surf=np.array([fairing(z) for z in (9.564,8.82)])
    ns=np.vstack([X,np.cos(a[:,None])*X+np.sin(a[:,None])*Y,Y])
    grid('Sky',surf,normals=ns)
    grid('Sky',[surf[1],surf[1]*[0,0,1]+Y*3.961],-Z)
    # Side/roof transition, continuously changing from the cab slope to the
    # flatter arc above the equipment room. Fillet follows z(y) on the nose.
    group='Corners'
    theta=lin(0,PI/2,17)
    def corner(y):
        z=nose(y)-.18
        rx=width(z)-1.32
        return X*(1.32+rx*np.sin(theta[:,None]))+Y*y+Z*(z+.18*np.cos(theta[:,None]))
    levels=sorted(set(list(ys[:11])+[1.235,1.335,2.217,3.805]))
    for lo,hi in zip(levels,levels[1:]):
        rows=np.array([corner(lo),corner(hi)])
        normal=unit(np.cross(np.gradient(rows,axis=1),np.gradient(rows,axis=0)))
        mat='Blue' if hi<=1.235 else 'Orange' if hi<=1.335 else 'Ice' if hi<=2.217 else 'Sky'
        grid(mat,rows,normals=normal)
        grid('Lining',rows-.038*normal,normals=-normal)
    group='Roof'
    t=lin(0,PI/2,21)
    # Loft up from the last complete ring to a narrower top perimeter.
    zfront=nose(3.805)
    def arch(k):
        # k: crown angle from horizontal side normal to zenith
        f=1-np.cos(k)
        y=3.805+.279*np.sin(k)
        z=nose(y)
        x0=1.32-.06*f
        middle=np.array([X*x+Z*z+Y*y for x in (.209,x0)])
        rx=width(zfront-.18)-1.32
        cornerp=(X*(x0+(rx*(1-f)+.11*f)*np.sin(theta[:,None]))+Y*y+
                 Z*(z-.18+.18*np.cos(theta[:,None])))
        back=np.array([X*(width(v)-.18*f)+Y*(3.805+.38*np.sin(k))+Z*v for v in (7.8,0)])
        return np.vstack([middle[:1],cornerp,back])
    rows=np.array([arch(k) for k in t])
    n=unit(np.cross(np.gradient(rows,axis=1),np.gradient(rows,axis=0)))
    grid('Sky',rows,normals=n)
    grid('Lining',rows-.038*n,normals=-n)
    # Cap the crown, including the narrow central strip behind the lamp.
    top=rows[-1]
    for a,b in zip(top[1:],top[2:]):
        strip([[a,b],[a-X*a[0],b-X*b[0]]],Y)
    for z in [1.32,3.94,6.56,7.80]:
        p=np.array([X*(width(z)-.18*(1-np.cos(k)))+Y*(3.805+.38*np.sin(k))+Z*z for k in t])
        sweep('Blue',p,.009,Z,8)
        sweep('Sky',p+Z*.015,.012,Z,8)
    for z in (1.31,3.93,6.55):
        block('RoofDeck',[.679,4.189,z],[1.356,.019,2.594])
    block('Sky',[.43,4.239,8.305],[.86,.247,.833])
    for i in range(8):
        block('Blue',[.866,4.228+i*.015,8.305],[.012,.008,.71])
    copies=ENDS
    rod('Sky',Z*9.19+Y*4.137,Z*9.19+Y*4.319,.019)
    rod('Sky',Z*9.19+Y*4.319,Z*9.19+Y*4.357,.037)
    copies=ALL
    for z in [7.9,8.7]:
        block('Satin',[.442,4.367,z],[.884,.021,.042])


def interior():
    global group,copies
    group='CabInterior'
    copies=ENDS
    block('Lining',[0,1.636,8.885],[3.016,.073,2.77])
    block('Lining',[0,2.838,7.777],[3.047,2.423,.055])
    block('Lining',[0,3.805,8.593],[2.884,.026,1.661])
    block('Iron',[0,2.826,7.813],[.74,2.085,.033])
    block('Panel',[0,2.823,7.831],[.683,2.026,.03])
    block('GlassFrame',[0,3.081,7.85],[.46,.57,.03])
    block('Lining',[0,3.745,8.68],[.83,.083,.234])
    block('Diffuser',[0,3.701,8.68],[.71,.016,.173])
    block('Panel',[0,2.096,9.74],[2.81,.928,.477])
    block('Desk',[0,2.586,9.694],[2.817,.117,.637])
    block('Desk',[0,2.71,9.892],[2.779,.16,.256])
    # Dark machinery behind the six upper windows. Light comes through
    # either side, with a gangway and transformer cabinets in the middle.
    block('Well',[0,2.43,3.812],[1.633,2.374,7.619])
    block('Iron',[0,3.802,3.849],[3.048,.025,7.693])
    copies=ALL
    for z in [1.32,2.64,4.52,6.6,7.46]:
        block('Returns',[1.121,3.421,z],[.266,.721,.107])
    for x in [.246,.462,.963,1.154]:
        rod('Satin',X*x+Y*2.706+Z*9.771,X*x+Y*2.706+Z*9.75,.066,24)
        rod('Dial',X*x+Y*2.706+Z*9.749,X*x+Y*2.706+Z*9.747,.054,24)
        rod('Iron',X*x+Y*2.706+Z*9.745,X*(x+.021)+Y*2.742+Z*9.745,.004)
    for x in lin(.436,.69,6):
        block('Seal',[x,2.661,9.48],[.038,.036,.055])
        block('Ruby',[x,2.686,9.48],[.027,.023,.025])
    rod('Iron',Y*2.64+X*1.014+Z*9.475,Y*2.772+X*1.003+Z*9.427,.02)
    block('Seal',[1.003,2.772,9.427],[.124,.043,.041])
    rod('Iron',X*.799+Y*1.644+Z*8.966,X*.799+Y*2.044+Z*8.966,.067)
    block('Seat',[.799,2.061,8.966],[.522,.113,.511])
    block('Seat',[.799,2.358,8.735],[.493,.611,.124])
    block('Seat',[.799,2.725,8.71],[.324,.152,.125])
    for x in [.536,1.062]:
        block('Seal',[x,2.268,8.9],[.071,.058,.406])


def prism(mat, outline, bottom, top, bevel):
    """Cast horizontal polygon; mitred edges and separate bevel normals."""
    poly=Polygon(outline)
    poly=poly.buffer(-.008,join_style='mitre').buffer(.008,quad_segs=3)
    def xz(a,h):
        return a[...,0,None]*X+Y*h+a[...,1,None]*Z
    cap=poly.buffer(-bevel,join_style='mitre')
    for s,h in [(1,top),(-1,bottom)]:
        patch(mat,cap,xz,Y*s,h)
        uv=coords(poly.difference(cap))
        # The inset ring is triangulated in plane, then sloped toward the cap.
        from shapely import points,distance
        lift=np.clip(distance(poly.boundary,points(uv))/bevel,0,1)
        faces(mat,xz(uv,0)+Y*(h-s*bevel*(1-lift[...,None])),Y*s)
    for a,b in zip(poly.exterior.coords,list(poly.exterior.coords)[1:]):
        n=unit(np.array([a[1]-b[1],0,b[0]-a[0]]))
        grid(mat,[xz(np.array([a,b]),h) for h in [bottom+bevel,top-bevel]],n)


def drawgear():
    drawbox()
    knuckle()
    train_pipe()
    skirt()
    wheel_dish()


def drawbox():
    global group,copies
    copies=ENDS
    group='Drawbox'
    block('Blue',[0,.918,10.471],[.776,.435,.169])
    block('Well',[0,.914,10.558],[.541,.276,.021])
    for s in [-1,1]:
        block('Blue',[.281*s,.924,10.583],[.064,.337,.108])
        for h in [.806,1.044]:
            rod('Iron',X*.277*s+Y*h+Z*10.627,X*.277*s+Y*h+Z*10.652,.022,6)
    for y in [.745,1.107]:
        block('Blue',[0,y,10.572],[.634,.064,.136])
        for x in [-.189,0,.189]:
            block('Shadow',[x,y+.033,10.572],[.121,.003,.065])


def knuckle():
    global group,copies
    # Source GROUP12: 200 mm shank, offset 411 mm head, pivot left
    # of centre. Atlas lower row shows two relief pockets and a curved jaw.
    copies=ONE
    group='Knuckle'
    block('Cast',[0,.916,10.436],[.201,.196,.797])
    body=[(-.104,10.712),(.103,10.712),(.185,10.851),(.193,10.977),
          (.158,11.02),(.106,10.995),(.074,10.962),(-.055,10.962),
          (-.089,11.014),(-.17,10.967),(-.189,10.894),(-.159,10.824)]
    prism('Cast',body,.725,1.125,.023)
    jaw=[(-.163,10.916),(-.069,10.921),(-.044,10.994),(-.028,11.055),
         (.018,11.067),(.041,11.103),(.001,11.146),(-.111,11.146),(-.158,11.093),(-.172,11.034)]
    prism('Worn',jaw,.771,1.077,.019)
    guard=[(.116,10.865),(.19,10.86),(.222,10.969),(.199,11.064),
           (.164,11.08),(.127,11.042),(.143,10.968)]
    for y in (.735,.904,1.053):
        prism('Worn',guard,y,y+.056,.009)
    for y in (.79,.96):
        block('Shadow',[.19,y+.052,10.965],[.021,.105,.097])
    prism('Worn',[(.132,11.034),(.188,11.013),(.202,11.056),(.168,11.082),(.132,11.072)],.754,1.091,.011)
    for x,z,h,r in [(-.107,10.933,1.149,.043),(.022,10.839,1.134,.028)]:
        lathe('Worn',X*x+Y*h+Z*z,Y,[(r,-.454),(r,0),(r*.89,.006),(0,.006)],20)
    rod('Iron',X*.025+Y*.721+Z*10.852,X*.025+Y*.621+Z*10.852,.026)


def train_pipe():
    global group,copies
    copies=ENDS
    group='TrainPipe'
    rod('Iron',X*.47+Y*.938,X*.47+Y*.938+Z*10.57,.033)
    rod('Iron',X*.47+Y*.938-Z*.03,-X*.47+Y*.938+Z*.03,.033)
    for x,y,z in [(.47,.938,10.8),(-.514,.822,10.675),(-.504,1.053,10.663)]:
        c=X*x+Y*y+Z*z
        rod('Iron',c-Z*.412,c-Z*.043,.042)
        lathe('Nickel',c,Z,[(.044,-.15),(.063,-.118),(.055,-.052),(.043,-.043),(.045,0),(.026,0)],12)
        rod('Cast',c-Z*.089,c-Z*.089+Y*.092,.022)
        rod('Red',c-Z*.089+Y*.092,c-Z*.11+Y*.113-X*.118,.012)
        if x<0:
            t=lin(0,1,25)[:,None]
            end=X*(-.21 if y<.9 else -.609)+Y*.269+Z*10.633
            pts=c+(end-c)*t+np.sin(t*PI)*(.082*Z+.041*X)
            sweep('Seal',pts,.031,X)
            rod('Cast',end,end+.094*Y,.049)
    # Cut lever, supports, downward bent handle and safety chain.
    pts=[X*x+Y*y+Z*z for x,y,z in [(-.045,.649,10.758),(-.64,.693,10.71),(-1.192,.692,10.675),(-1.268,.658,10.673),(-1.326,.46,10.672)]]
    sweep('Cast',pts,.017,Z)
    rod('Red',pts[-1],pts[-2],.021)
    for x in [-1.17,-.71]:
        block('Blue',[x,.716,10.55],[.044,.095,.284])
    for i in range(10):
        a=lin(0,2*PI,13)[:,None]
        sweep('Worn',X*.058+Y*(.633-i*.043)+Z*10.68+Y*.029*np.cos(a)+(X if i%2 else Z)*.015*np.sin(a),.004,Z if i%2 else X,6,False)


def skirt():
    global group,copies
    copies=ENDS
    group='Skirt'
    # Tapered pilot and the underfloor return below the sloped cab skirt.
    block('Iron',[0,1.295,4.515],[3.06,.08,9.03])
    block('Blue',[0,.972,9.967],[2.973,.511,.728])
    block('Blue',[0,.487,10.175],[2.951,.475,.653])
    block('Blue',[0,.417,9.785],[2.89,.35,.291])
    copies=ALL
    grid('Blue',[[[0,.168,10.437],[1.358,.168,10.437]],[[0,.25,10.502],[1.475,.25,10.502]]],Z)
    grid('Blue',[[[0,.168,10.437],[1.358,.168,10.437]],[[0,.242,9.64],[1.448,.242,9.64]]],-Y)
    grid('Blue',[[[1.358,.168,10.437],[1.475,.25,10.502]],[[1.448,.242,9.64],[1.474,.25,9.84]]],X)
    grid('Blue',[[[0,1.255,9.02],[width(9.02),1.255,9.02]],[[0,.716,9.58],[width(9.58),.716,9.58]]],-Y)
    grid('Blue',[[[0,.716,9.58],[width(9.58),.716,9.58]],[[0,.716,10.446],[1.32,.716,10.446]]],-Y)
    block('Iron',[.682,.888,.869],[1.211,.756,1.731])
    block('Cast',[1.279,.892,.894],[.081,.73,1.62])
    for z in [.21,.74,1.27]:
        block('Iron',[1.33,.89,z],[.035,.681,.484])
        block('Satin',[1.355,.94,z],[.023,.036,.102])


def wheel_dish():
    global group,copies
    # Flange/tyre geometry is retained on each original spinning axle.
    # Raised wheel dish, hub and pin circle replace the lost atlas shading.
    group='WheelDish'
    copies=[(1,1),(-1,1)]
    lathe('Iron',np.zeros(3),X,[(.596,.823),(.596,.847),(.55,.855),(.506,.834),(.224,.844),(.175,.893),(0,.893)],36)
    lathe('Satin',np.zeros(3),X,[(.613,.825),(.613,.838),(.593,.842),(.593,.83)],36)
    for a in lin(0,2*PI,13)[:-1]:
        v=.224*(Y*np.cos(a)+Z*np.sin(a))
        rod('Worn',v+.842*X,v+.865*X,.018,6)
    rod('Iron',np.zeros(3),X*.756,.107,16)
    copies=ALL


def strokes_from_svg(filename):
    import xml.etree.ElementTree as ET
    from shapely import LineString
    svg=ET.parse(Path(__file__).with_name(filename)).getroot()
    marks={}
    for g in svg:
        strokes=[]
        for path in g:
            w=float(path.get('stroke-width',g.get('stroke-width',svg.get('stroke-width'))))
            for s in path.get('d').split('M')[1:]:
                v=np.fromstring(s,sep=' ').reshape(-1,2)
                strokes.append(LineString(v).buffer(w/2,quad_segs=5))
        marks[g.get('id')]=union_all(strokes)
    return marks


def artwork():
    global group,copies
    from shapely import transform
    marks=strokes_from_svg('insignia.svg')

    def label(key,u,y,w,h,mirror=1,face=False):
        art=marks[key]
        a,b,c,d=art.bounds
        art=transform(art,lambda v:(v-[(a+c)/2,(b+d)/2])*[w*mirror/(c-a),-h/(d-b)]+[u,y])
        patch('White',art,front if face else side,fn if face else sn,.002)

    group='Enamel'
    copies=ENDS
    label('emblem',0,2.351,.378,.359,face=True)
    label('depot',0,1.94,.793,.186,-1)
    block('Nickel',[1.556,1.478,.208],[.015,.196,.544])
    block('Red',[1.566,1.478,.208],[.006,.173,.518])
    for z in [-.028,.444]:
        for y in [1.414,1.542]:
            rod('Worn',X*1.567+Y*y+Z*z,X*1.574+Y*y+Z*z,.008,8)
    for sx,sz in ALL:
        copies=[(sx,sz)]
        label('number',9.181,2.427,.832,.189,-sx*sz)
        label('end1' if sz<0 else 'end2',9.185,2.075,.071 if sz<0 else .089,.121,-sx*sz)
    copies=ALL


def export():
    items=[]
    total=0
    for (name,mat),blocks in batches.items():
        a=np.concatenate(blocks).astype('f')
        assert np.isfinite(a).all() and np.min(np.linalg.norm(a[:,:,3:],axis=-1))>.995,(name,mat)
        xyz=a[:,:,:3].astype(float)
        cross=np.cross(xyz[:,2]-xyz[:,0],xyz[:,1]-xyz[:,0])
        ok=np.linalg.norm(cross,axis=1)>1.e-10
        a=a[ok]
        dots=(unit(cross[ok])*a[:,:,3:].mean(1)).sum(1)
        assert np.min(dots)>0,(name,mat,np.min(dots),a[dots.argmin()])
        total+=len(a)
        if mat in ['Crystal','Ruby','RedLens','Reflector'] and name in ['Canopy','TwinLamps']:
            # Only front whites and rear markers receive switched emission.
            lit_end=1 if mat in ['Ruby','RedLens'] else -1
            mask=lit_end*a[:,:,2].mean(1)>0
            data_sets=[(mat,a[~mask]),('Lit'+mat,a[mask])]
        else:
            data_sets=[(mat,a)]
        for label,triangles in data_sets:
            write_surface(name,label,triangles,items)
    (D/'parts.txt').write_text('\n'.join(items),encoding='utf-8')
    print(len(items),'surfaces,',total,'triangles before fitting auxiliaries and second knuckle')


def write_surface(name,mat,a,items):
    verts,index=np.unique(a.reshape(-1,6),axis=0,return_inverse=True)
    items.append(f'{name} {mat} {len(verts)} {len(a)*3}')
    with open(D/f'{name}_{mat}.bin','wb') as out:
        for data in (verts[:,:3],verts[:,3:],index.astype('i')):
            data.tofile(out)


if __name__=='__main__':
    sides()
    radiator()
    front_shell()
    roof()
    interior()
    drawgear()
    artwork()
    export()
