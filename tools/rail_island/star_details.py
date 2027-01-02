"""DJJ2 LOD0: cab-side details and the fixed roof circuit. +X forward, Y up."""
import numpy as np
import shapely as sh


def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)


def mirror(data):
    tris = np.asarray(data).reshape(-1,3,6)
    return np.vstack((tris,tris[:,::-1]*[1,1,-1,1,1,-1])).reshape(-1,6)


def paint_joint(f):
    # The original white wall tipped two normals up by 38 and 21 degrees
    # at the belt. Match the actual section, including the paint split.
    body = f.geometry('body')
    teal = f.geometry('teal').reshape(-1,3,6)
    x,y,z = teal[:,:,:3].mean(1).T
    replace = (x>4.18)&(x<4.93)&(y>1.3001)&(y<1.38)&(abs(z)>1.59)
    assert replace.sum()==10
    points = teal[replace].reshape(-1,6)
    base = np.unique(points[(points[:,2]>0)&np.isclose(points[:,1],1.30)],axis=0)
    assert len(base)==2
    for sign in (-1,1):
        i = np.flatnonzero((body[:,0]>=4.18)&(body[:,0]<=4.93)&
                           (body[:,1]>1.372)&(body[:,1]<=1.38)&(body[:,2]*sign>1.59))
        edge = body[i]
        t = (edge[:,0]-4.18)/.75
        body[i,3:] = unit(np.column_stack((.0013-.0005*t,.0048+.0117*t,sign*np.ones(len(i)))))
        if sign==1:
            top = np.unique(body[i],axis=0)
    assert len(top)==4
    band = [[base[0],base[1],top[-1]]]+[[base[0],b,a] for a,b in zip(top,top[1:])]
    f.mesh(f.root,'teal',np.vstack((teal[~replace].reshape(-1,6),mirror(band))))
    f.mesh(f.root,'body',body)



def surface_patch(data, shape, depth):
    skin=np.asarray(data).reshape(-1,3,6)
    projected=skin[:,:,:2]
    e1=projected[:,1]-projected[:,0]
    e2=projected[:,2]-projected[:,0]
    det=e1[:,0]*e2[:,1]-e1[:,1]*e2[:,0]
    valid=abs(det)>1e-10
    pieces=[]
    for polygon in sh.get_parts(shape):
        if polygon.is_empty or polygon.area<1e-10:continue
        faces=sh.get_parts(sh.constrained_delaunay_triangles(polygon))
        xy=sh.get_coordinates(faces).reshape(-1,4,2)[:,:3]
        mapped=np.empty((len(xy),3,6))
        flat=mapped.reshape(-1,6)
        for j,q in enumerate(xy.reshape(-1,2)):
            v=q-projected[:,0]
            w1=np.zeros(len(skin));w2=np.zeros(len(skin))
            w1[valid]=(v[valid,0]*e2[valid,1]-v[valid,1]*e2[valid,0])/det[valid]
            w2[valid]=(e1[valid,0]*v[valid,1]-e1[valid,1]*v[valid,0])/det[valid]
            w0=1-w1-w2
            inside=valid&(w0>=-1e-5)&(w1>=-1e-5)&(w2>=-1e-5)&(skin[:,:,2].mean(1)>1.2)
            ids=np.flatnonzero(inside)
            if ids.size:
                i=ids[np.argmax(skin[ids,:,2].mean(1))]
                w=np.array([w0[i],w1[i],w2[i]])
            else:
                weights=np.column_stack((w0,w1,w2))
                weights=np.clip(weights,0,1)
                weights/=np.maximum(weights.sum(1,keepdims=True),1e-12)
                foot=np.einsum('ij,ijk->ik',weights,projected)
                distance=np.linalg.norm(foot-q,axis=1)
                distance[(skin[:,:,2].mean(1)<1.2)|~valid]=np.inf
                i=int(distance.argmin())
                assert distance[i]<.04,(q,distance[i])
                w=weights[i]
            flat[j]=w@skin[i]
        mapped[:,:,0:3]+=depth*mapped[:,:,3:6]
        mapped[:,:,3:6]=unit(mapped[:,:,3:6])
        cross=np.cross(mapped[:,1,:3]-mapped[:,0,:3],mapped[:,2,:3]-mapped[:,0,:3])
        flip=(cross*mapped[:,:,3:6].mean(1)).sum(1)<0
        mapped[flip]=mapped[flip,::-1]
        pieces.append(mapped.reshape(-1,6))
    return np.vstack(pieces)


def side_window(f):
    """True rounded rectangular aperture with a deep black return."""
    outer = sh.Polygon([(5.34,2.45),(5.34,3.17),(6.04,3.17),(6.04,2.45)]).buffer(-.045).buffer(.045)
    opening = outer.buffer(-.045)
    glass = opening.buffer(-.010)

    def cut_surface(name):
        data=f.geometry(name).reshape(-1,3,6).astype(float)
        x,y,z=data[:,:,:3].transpose(2,0,1)
        l,b,r,t=opening.bounds
        region=(x.max(1)>l)&(x.min(1)<r)&(y.max(1)>b)&(y.min(1)<t)
        front=region&(z.min(1)>1.2)
        back=region&(z.max(1)<-1.2)
        pieces=[data[~(front|back)]]
        for tri in data[front]:
            poly=sh.Polygon(tri[:,:2])
            diff=poly.difference(opening) if poly.intersects(opening) else poly
            if diff.area>1e-11:
                pieces.extend(transfer(tri,p,0) for p in sh.get_parts(diff) if p.area>1e-11)
        positive=np.concatenate([p.reshape(-1,6) for p in pieces if p.size])
        f.mesh(f.root,name,np.vstack((positive,mirror(positive))))

    skin=np.vstack((f.geometry('body'),f.geometry('blue'))).reshape(-1,3,6)
    skin=skin[skin[:,:,2].min(1)>1.2].reshape(-1,6)
    cut_surface('body')
    cut_surface('blue')
    for name in ('CabSeal','CabPillar','cabGlass','CabInnerGlass'):
        data=f.geometry(name).reshape(-1,3,6)
        x,y,z=data[:,:,:3].mean(1).T
        keep=~((x>5.18)&(x<6.20)&(y>2.30)&(y<3.30)&(abs(z)>1.30))
        if not np.all(keep): f.mesh(f.root,name,data[keep].reshape(-1,6))

    f.mesh(f.root,'SideWindowSeal',mirror(surface_patch(skin,outer.difference(opening),.002)),'CabSeal')
    f.mesh(f.root,'SideWindowPane',mirror(surface_patch(skin,glass,-.046)),'cabGlass')
    f.mesh(f.root,'SideWindowInnerPane',mirror(surface_patch(skin,glass,-.054)),'CabInnerGlass')

    # Sample the outer gasket edge on the curved body to form a real tunnel.
    count=120
    line=sh.LineString(outer.exterior.coords)
    xy=np.asarray([line.interpolate(i/float(count),normalized=True).coords[0] for i in range(count)])
    tri=skin.reshape(-1,3,6)
    pts,normals=[],[]
    d=tri[:,1,:2]-tri[:,0,:2]; e=tri[:,2,:2]-tri[:,0,:2]
    det=d[:,0]*e[:,1]-d[:,1]*e[:,0]
    valid=abs(det)>1e-10
    for q in xy:
        v=q-tri[:,0,:2]
        w1=np.zeros(len(tri));w2=np.zeros(len(tri))
        w1[valid]=(v[valid,0]*e[valid,1]-v[valid,1]*e[valid,0])/det[valid]
        w2[valid]=(d[valid,0]*v[valid,1]-d[valid,1]*v[valid,0])/det[valid]
        w0=1-w1-w2
        ok=valid&(w0>=-1e-5)&(w1>=-1e-5)&(w2>=-1e-5)&(tri[:,:,2].mean(1)>1.2)
        ids=np.flatnonzero(ok)
        if ids.size:
            i=ids[np.argmax(tri[ids,:,2].mean(1))]
            w=np.array([w0[i],w1[i],w2[i]])
        else:
            weights=np.clip(np.column_stack((w0,w1,w2)),0,1)
            weights/=np.maximum(weights.sum(1,keepdims=True),1e-12)
            foot=np.einsum('ij,ijk->ik',weights,tri[:,:,:2])
            distance=np.linalg.norm(foot-q,axis=1)
            distance[(tri[:,:,2].mean(1)<1.2)|~valid]=np.inf
            i=int(distance.argmin())
            assert distance[i]<.04,(q,distance[i])
            w=weights[i]
        pts.append(w@tri[i,:,:3]);normals.append(unit(w@tri[i,:,3:]))
    pts=np.asarray(pts);normals=np.asarray(normals)
    inner=pts-.048*normals
    j=np.roll(np.arange(count),-1)
    triangles=np.stack((pts,pts[j],inner[j],pts,inner[j],inner),axis=1).reshape(-1,3,3)
    normal=unit(np.cross(triangles[:,1]-triangles[:,0],triangles[:,2]-triangles[:,0]))
    sides=np.column_stack((triangles.reshape(-1,3),np.repeat(normal,3,axis=0)))
    assert np.isfinite(sides).all()
    f.mesh(f.root,'SideWindowTunnel',mirror(sides),'CabSeal')



def transfer(triangles, shape, depth, uv=False):
    """Clip artwork to the painted triangles, retaining their exact curvature."""
    t = triangles.reshape(-1,3,6)
    x,y,z = t[:,:,:3].transpose(2,0,1)
    l,b,r,h = shape.bounds
    sel = (x.max(1)>l)&(x.min(1)<r)&(y.max(1)>b)&(y.min(1)<h)&(z.min(1)>1.05)
    t = t[sel].astype(float)
    m = t[:,1:,:2]-t[:,:1,:2]
    valid = np.linalg.det(m)>1e-10
    t,inv = t[valid],np.linalg.inv(m[valid])
    clipped = sh.intersection(sh.polygons(t[:,:,:2]),shape)
    faces,ids = sh.get_parts(sh.constrained_delaunay_triangles(clipped),return_index=True)
    xy = sh.get_coordinates(faces).reshape(-1,4,2)[:,:3]
    w = (xy-t[ids,:1,:2])@inv[ids]
    v = np.concatenate((1-w.sum(2,keepdims=True),w),2)@t[ids]
    v[:,:,2] += depth
    v[:,:,3:] = unit(v[:,:,3:])
    c = np.cross(v[:,1,:3]-v[:,0,:3],v[:,2,:3]-v[:,0,:3])
    v[c[:,2]<0] = v[c[:,2]<0,::-1]
    assert abs(abs(c[:,2]).sum()*.5-shape.area)<5e-4, (shape.area,abs(c[:,2]).sum()*.5)
    v = v[abs(c[:,2])>1e-10]
    if not uv:
        return v
    u = (v[:,:,0]-l)/(r-l)
    a = (h-v[:,:,1])/(h-b)
    back = v*[1,1,-1,1,1,-1]
    return np.vstack((np.dstack((v,u,a)),np.dstack((back,1-u,a))[:,::-1])).reshape(-1,8)



def door_details(f, panels):
    """Keep the bent rail tubes, remove their old full-length backing bars.
    Replace the three overlapping B pieces by one actual opening per side.
    """
    for name in ('slot','DoorPocket','StepTread','blue'):
        tris = f.geometry(name).reshape(-1,3,6)
        x,y,z = tris[:,:,:3].mean(1).T
        if name=='blue':
            drop = (abs(x-3.27)<.6)&(y>3.16)&(y<3.20)&(abs(z)>1.59)
        else:
            drop = (abs(x-3.27)<.16)&(y>1.09)&(y<1.25)&(abs(z)>1.55)
            if name!='StepTread':
                drop |= (abs(abs(x-3.27)-.46)<.045)&(y>1.58)&(y<2.80)&(abs(z)>1.52)
        assert drop.sum()==dict(slot=40,DoorPocket=72,StepTread=24,blue=4)[name]
        f.mesh(f.root,name,tris[~drop].reshape(-1,6))

    r = .016
    cut = sh.box(3.12+r,1.104+r,3.42-r,1.232-r).buffer(r,quad_segs=5)
    skin = panels[panels[:,:,2].min(1)>0]
    kept,outline = [],[]
    for tri in skin:
        a = sh.Polygon(tri[:,:2])
        if not cut.intersects(a):
            kept.append(tri[None])
            continue
        rest = transfer(tri,a-cut,0)
        kept.append(rest)
        outline.extend(rest.reshape(-1,6)[:,:3])
    points = np.unique(np.asarray(outline).round(8),axis=0)
    points = points[sh.distance(sh.points(points[:,:2]),cut.boundary)<1e-7]
    ring = points[np.argsort(np.arctan2(points[:,1]-1.168,points[:,0]-3.27))]
    assert len(ring)>=24
    back = ring.copy()
    back[:,:2] = [3.27,1.168]+(back[:,:2]-[3.27,1.168])*[.94,.85]
    back[:,2] = 1.485
    outer,inner = np.roll(ring,-1,axis=0),np.roll(back,-1,axis=0)
    sides = np.stack((ring,outer,inner,ring,inner,back),1).reshape(-1,3,3)
    cap = np.stack((back,inner,np.broadcast_to([3.27,1.168,1.485],back.shape)),1)
    def surface(t):
        normals = unit(np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]))
        return mirror(np.concatenate((t,np.repeat(normals[:,None],3,axis=1)),axis=2))
    f.mesh(f.root,'StepRecessWalls',surface(sides),'teal')
    f.mesh(f.root,'StepRecessBack',surface(cap),'DoorPocket')
    return mirror(np.vstack(kept))


def markings(f):
    wall = f.geometry('body')
    # Use the original plate position and the short subscript in the photo.
    for name in ('StarSerial','StarPlate'):
        f.material(dict(name=name,pbrMetallicRoughness=dict(
            baseColorFactor=[1,1,1,1],roughnessFactor=.4,
            metallicFactor=.07 if name=='StarSerial' else .54)))
    f.mesh(f.root,'StarSerial',transfer(wall,sh.box(4.975,2.035,6.495,2.225),.001,True))
    f.mesh(f.root,'StarPlate',transfer(f.geometry('SkirtPanels'),sh.box(-1.69,1.100,-1.28,1.230),.004,True))
    bolts = []
    for x in (-1.679,-1.291):
        for y in (1.111,1.219):
            bolts.append(tube([[x,y,1.603],[x,y,1.6068]],.006,16))
            bolts.append(tube([[x,y,1.6068],[x,y,1.6078]],.004,16))
    f.mesh(f.root,'PlateScrews',mirror(np.vstack(bolts)),'EndRing')

    # The off-white triangular service cover sits forward of the window,
    # rather than on top of the glass. Keep the fastener on its own panel.
    contour = sh.Polygon([(6.136,3.078),(6.335,2.89),(6.66,2.609),
                          (6.815,2.435),(6.136,2.435)]).buffer(-.033).buffer(.033)
    face = transfer(wall,contour,.005)
    f.mesh(f.root,'SideAccessCover',mirror(face),'body')
    # Close every perimeter edge back to the actual curved paint surface.
    edges = np.stack((face,np.roll(face,-1,axis=1)),2).reshape(-1,2,6)
    keys = np.sort(np.unique(edges[:,:,:3].round(6).reshape(-1,3),axis=0,
                             return_inverse=True)[1].reshape(-1,2),axis=1)
    _,idx,count = np.unique(keys,axis=0,return_index=True,return_counts=True)
    a,b = edges[idx[count==1],:,:3].transpose(1,0,2)
    down = np.array([0.,0.,-.005])
    q = np.stack((b,a,a+down,b,a+down,b+down),1).reshape(-1,3,3)
    n = unit(np.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]))
    gap = transfer(wall,contour.buffer(.007).difference(contour),.001)
    sides = np.concatenate((q,np.repeat(n[:,None],3,axis=1)),axis=2)
    f.mesh(f.root,'SideCoverReturn',mirror(np.vstack((gap,sides))),'slot')
    f.mesh(f.root,'CoverLatch',mirror(transfer(wall,sh.Point(6.366,2.769).buffer(.015),.006)),'EndRing')


def tube(path, radius, count=16):
    p = np.asarray(path,dtype=float)
    axis = unit(np.gradient(p,axis=0))
    ref = np.eye(3)[np.argmin(np.max(abs(axis),axis=0))]
    a = unit(np.cross(axis,ref))
    b = np.cross(axis,a)
    angles = np.arange(count)*2*np.pi/count
    n = a[:,None]*np.cos(angles)[None,:,None]+b[:,None]*np.sin(angles)[None,:,None]
    v = np.concatenate((p[:,None]+n*radius,n),axis=2)
    j = np.arange(count)
    k = (j+1)%count
    faces = [np.stack((v[:-1,j],v[:-1,k],v[1:,k],v[:-1,j],v[1:,k],v[1:,j]),2).reshape(-1,6)]
    for i,sign in [(0,-1),(-1,1)]:
        cap = np.stack((np.tile(p[i],(count,1)),v[i,j,:3],v[i,k,:3]),1)
        cap = cap[:,::sign].reshape(-1,3)
        faces.append(np.hstack((cap,np.tile(sign*axis[i],(len(cap),1)))))
    return np.vstack(faces)


def ceramic(x,z,base,height,scale):
    """Five red porcelain sheds. The alternating lip radii follow the detail photo."""
    core = .040*scale
    section = [(0,core)]
    for i in range(5):
        y = .1+i*.2
        radius = (.111 if i%2==0 else .083)*scale
        section.extend([(y-.067,core),(y-.050,core+.006*scale),
                        (y-.021,radius-.018*scale),(y-.010,radius-.003*scale),
                        (y-.003,radius),(y+.006,radius),(y+.013,radius-.003*scale),
                        (y+.026,radius-.024*scale),(y+.047,core+.007*scale),
                        (y+.062,core)])
    section.append((1.,core))
    yr = np.array(section)*[height,1]
    slope = unit(np.diff(yr,axis=0))
    dy,dr = unit(np.vstack(([1,0],slope[:-1]+slope[1:],[1,0]))).T
    angle = np.arange(32)*np.pi/16
    radial = np.stack((np.cos(angle),np.zeros_like(angle),np.sin(angle)),axis=1)
    p = [x,base,z]+radial*yr[:,None,1:2]+yr[:,None,:1]*[0,1,0]
    n = radial*dy[:,None,None]-dr[:,None,None]*[0,1,0]
    v = np.concatenate((p,n),axis=2)
    w = np.roll(v,-1,1)
    return np.stack((v[:-1],v[1:],w[1:],v[:-1],w[1:],w[:-1]),2).reshape(-1,6)


def roof(f):
    # Keep the animated six-link pantograph untouched. All cable terminals
    # are on the fixed base, not on the lifting arms.
    f.material(dict(name='StarPorcelain',pbrMetallicRoughness=dict(
        baseColorFactor=[.40,.011,.019,1],metallicFactor=.045,roughnessFactor=.235)))
    posts,feet,hardware,leads = [],[],[],[]

    def mount(x,z,lo,hi,scale,group):
        group.append(ceramic(x,z,lo,hi-lo,scale))
        for y0,y1,r in [(lo-.023,lo+.002,.065),(lo-.007,lo+.009,.049),
                        (hi-.008,hi+.009,.048),(hi+.008,hi+.024,.062)]:
            hardware.append(tube([[x,y0,z],[x,y1,z]],r*scale,24))

    for x,top in [(-10.37,4.31),(-8.67,4.33),(-7.92,4.35),
                  (-5.52,4.362),(-4.72,4.362),(-3.57,4.362),(-2.77,4.35)]:
        base = 3.971
        if x in (-4.72,-3.57):
            # Stand the lower porcelain lip above the adjacent equipment lid.
            hardware.append(tube([[x,3.95,0],[x,4.087,0]],.044,24))
            base = 4.106
        mount(x,0,base,top-.035,1,posts)
        hardware.append(tube([[x,top-.02,0],[x,top+.037,0]],.047,24))
        for s in (-1,1):
            hardware.append(tube([[x,top+.036,s*.029],[x,top+.048,s*.029]],.009,6))
    for x,z in [(-7.47,0),(-6.25,-.38),(-6.25,.38)]:
        mount(x,z,4.125,4.348,1.06,feet)

    # Preserve the measured slack of the original jumpers. Each cable
    # terminates inside a metal clamp, including the two formerly free ends.
    def lead(a,b,sag):
        t = np.linspace(0,1,25)[:,None]
        points = (1-t)*a+t*b-4*t*(1-t)*[0,sag,0]
        leads.append(tube(points,.020))
    lead([-10.37,4.31,0],[-8.67,4.33,0],.252)
    lead([-8.67,4.33,0],[-7.92,4.35,0],.136)
    lead([-7.92,4.35,0],[-7.422,4.408,.299],.065)
    # Bypass the central folding joint on the outside of the fixed rail.
    t = np.linspace(0,1,33)
    leads.append(tube(np.column_stack((-7.422+1.204*t,4.432-.05*np.sin(np.pi*t),
                                       .325+.133*np.sin(np.pi*t))),.017))
    lead([-6.218,4.408,.299],[-5.52,4.362,0],.125)
    lead([-3.57,4.362,0],[-2.77,4.35,0],.16)
    for x in (-7.422,-6.218):
        hardware.append(tube([[x,4.387,.299],[x,4.455,.299]],.048,20))
        hardware.append(tube([[x,4.455,.299],[x,4.468,.299]],.020,6))
    f.mesh(f.root,'busbar',tube([[-5.52,4.362,0],[-3.57,4.362,0]],.022,20))
    f.mesh(f.root,'cable',np.vstack(leads))
    f.mesh(f.root,'insulator',np.vstack(posts),'StarPorcelain')
    f.mesh(f.root,'CollectorBase_oxide',np.vstack(feet),'StarPorcelain')
    f.mesh(f.root,'steel',np.vstack(hardware))
