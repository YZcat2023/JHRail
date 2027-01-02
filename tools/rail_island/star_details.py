"""DJJ2 LOD0: cab-side details and the fixed roof circuit. +X forward, Y up."""
import numpy as np
import shapely as sh


def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)


def mirror(data):
    tris = np.asarray(data).reshape(-1,3,6)
    return np.vstack((tris,tris[:,::-1]*[1,1,-1,1,1,-1])).reshape(-1,6)


def panel(border, hole=None):
    """Triangulate between two closed profiles, retaining every shared vertex."""
    loops = [border] if hole is None else [border, hole]
    region = sh.Polygon(border[:, :2], [p[:, :2] for p in loops[1:]])
    assert region.is_valid
    faces = sh.constrained_delaunay_triangles(region)
    xy = sh.get_coordinates(faces).reshape(-1, 4, 2)[:, :3]
    lookup = {tuple(v[:2]): v for ring in loops for v in ring}
    v = np.array([lookup[tuple(q)] for q in xy.reshape(-1, 2)]).reshape(-1, 3, 6)
    return oriented(v)


def oriented(v):
    cross = np.cross(v[:, 1, :3]-v[:, 0, :3], v[:, 2, :3]-v[:, 0, :3])
    flip = (cross*v[:, :, 3:].mean(1)).sum(1) < 0
    v[flip] = v[flip, ::-1]
    return v


def surface_at(data, xy):
    triangles=np.asarray(data).reshape(-1,3,6).astype(float)
    x,y,z=triangles[:,:,:3].transpose(2,0,1)
    ids=np.flatnonzero((z.mean(1)>1.15)&
        (x.min(1)<xy[:,0].max()+.02)&(x.max(1)>xy[:,0].min()-.02)&
        (y.min(1)<xy[:,1].max()+.02)&(y.max(1)>xy[:,1].min()-.02))
    tri=triangles[ids]
    d=tri[:,1,:2]-tri[:,0,:2]
    e=tri[:,2,:2]-tri[:,0,:2]
    det=d[:,0]*e[:,1]-d[:,1]*e[:,0]
    valid=abs(det)>1e-12
    out=[]
    for q in xy:
        v=q-tri[:,0,:2]
        w1,w2=np.zeros(len(tri)),np.zeros(len(tri))
        w1[valid]=(v[valid,0]*e[valid,1]-v[valid,1]*e[valid,0])/det[valid]
        w2[valid]=(d[valid,0]*v[valid,1]-d[valid,1]*v[valid,0])/det[valid]
        w0=1-w1-w2
        inside=valid&(w0>=-1e-4)&(w1>=-1e-4)&(w2>=-1e-4)
        hits=np.flatnonzero(inside)
        assert len(hits),(q,xy[[0,-1]])
        i=hits[np.argmax(tri[hits,:,:3].mean(1)[:,2])]
        out.append(np.array([w0[i],w1[i],w2[i]])@tri[i])
    result=np.asarray(out)
    result[:,3:6]=unit(result[:,3:6])
    return result


def ribbon(row, edge):
    cells=np.stack((row[:-1],row[1:],edge[1:],
                    row[:-1],edge[1:],edge[:-1]),axis=1).reshape(-1,3,6)
    return oriented(cells)


def paint_joint(f):
    """Share the exact edge vertices at the white, blue, and teal boundaries."""
    body = f.geometry('body')
    teal_tris = f.geometry('teal').reshape(-1, 3, 6)
    x, y, z = teal_tris[:, :, :3].transpose(2, 0, 1)
    replace = (x.min(1)>4.179) & (x.max(1)<6.181) & (y.max(1)>1.3001) & (abs(z).min(1)>1.59)
    assert replace.sum()==32

    # Align the lower paint seam to the cab shell and split both rows identically.
    x, y, z = body[:, :3].T
    guide = [4.18, 4.93, 5.58, 6.18]
    belt = np.interp(x, guide, [1.38, 1.37367, 1.35610, 1.31283])
    at_belt = (x>=4.17999) & (x<=6.18001) & (abs(y-belt)<1e-5) & (abs(z)>1.59)
    rear = at_belt & (x<=4.93001)
    t = (x[rear]-4.18)/.75
    body[rear, 3:] = unit(np.column_stack((.00131-.00036*t, .0048+.0117*t, np.sign(z[rear]))))
    top = np.unique(body[at_belt & (z>0)], axis=0)
    _, indices = np.unique(top[:,0].round(5), return_index=True)
    top = top[indices]
    assert len(top)==12
    flat_teal = teal_tris.reshape(-1,6)
    for v in (body, flat_teal):
        at_tip = (abs(v[:,0]-6.18)<1e-5) & (abs(v[:,1]-top[-1,1])<1e-5) & (abs(v[:,2])>1.59)
        side = np.sign(v[at_tip,2])
        v[at_tip] = top[-1]
        v[at_tip,2::3] *= side[:,None]
    base = surface_at(flat_teal, np.column_stack((top[:,0],np.full(len(top),1.30))))
    assert np.max(abs(base[:,1]-1.30))<1e-5
    teal_result = np.vstack((teal_tris[~replace].reshape(-1,6),mirror(ribbon(base,top))))
    f.mesh(f.root,'teal',teal_result,'teal')

    # Match the denser roof edge to the white cab side, preserving its curve.
    blue = f.geometry('blue')
    def roof_edge(v):
        x,y,z = v[:,:3].T
        height = np.interp(x,guide,[3.20,3.20084,3.20,3.11767])
        return (x<6.18001)&(abs(y-height)<1e-5)&(abs(z)>1.35)&(abs(v[:,5])>.5)
    wall = np.unique(body[roof_edge(body)&(body[:,2]>0)],axis=0)
    roof = np.unique(blue[roof_edge(blue)&(blue[:,2]>0)],axis=0)
    stations = np.unique(np.r_[wall[:,0],roof[:,0]])
    def sample(v):
        return np.column_stack([np.interp(stations,v[:,0],col) for col in v.T])
    seam = sample(wall)
    seam[:,3:] = unit(seam[:,3:]+sample(roof)[:,3:])
    for name,v in [('body',body),('blue',blue)]:
        sel=roof_edge(v)
        side=np.sign(v[sel,2])
        v[sel]=seam[np.searchsorted(stations,v[sel,0])]
        v[sel,2::3]*=side[:,None]
        tris=v.reshape(-1,3,6)
        mask=sel.reshape(-1,3)
        split=mask.sum(1)==2
        parts=[tris[~split]]
        for tri,on_edge in zip(tris[split],mask[split]):
            tip,a,b=np.roll(tri,-np.argmin(on_edge),axis=0)
            lo,hi=sorted((a[0],b[0]))
            row=seam[(stations>=lo)&(stations<=hi)].copy()
            row[:,2::3]*=np.sign(a[2])
            if a[0]>b[0]: row=row[::-1]
            parts.append(np.stack((np.broadcast_to(tip,row[:-1].shape),row[:-1],row[1:]),axis=1))
        f.mesh(f.root,name,np.concatenate(parts).reshape(-1,6),name)


def side_window(f):
    """Replace both sloping window cutouts, including the matching cab liner."""
    # Recover the actual side section through the old aperture. The original
    # pane samples sit 9 mm below the paint measured along the surface normal.
    glass = f.geometry('cabGlass')
    glass[:, :3] += .009*glass[:, 3:]
    body = f.geometry('body')
    data = np.vstack((body, glass))
    data = data[(data[:, 2]>1.3) & (data[:, 1]>2.1) & (data[:, 1]<3.21)]
    stations = [5.15, 5.37, 5.58, 5.73, 5.89, 6.04, 6.11]
    sections = []
    for x in stations:
        section = data[abs(data[:, 0]-x)<1e-5]
        sections.append(section[section[:, 1].argsort()])

    def on_shell(xy, depth=0):
        x, y = xy.T
        samples = np.array([[np.interp(y, s[:, 1], col) for col in s[:, 2:].T] for s in sections])
        i = np.searchsorted(stations, x)-1
        j = np.arange(len(x))
        u = (x-np.take(stations, i))/(np.take(stations, i+1)-np.take(stations, i))
        values = (1-u[:, None])*samples[i, :, j] + u[:, None]*samples[i+1, :, j]
        return np.column_stack((xy, values[:, 0]-depth, unit(values[:, 1:])))

    # The XY silhouette stays square to the vehicle axes at every depth.
    # A shared set of samples carries the curved skin into the stepped reveal.
    def ring(inset, depth):
        r = .065-inset
        arc = np.linspace(0, np.pi/2, 13)
        corners = []
        for k, center in enumerate([(5.98, 3.045), (5.415, 3.045),
                                    (5.415, 2.515), (5.98, 2.515)]):
            a = arc+k*np.pi/2
            corners.append(center+r*np.column_stack((np.cos(a), np.sin(a))))
        xy = []
        for a, b in zip(corners, corners[1:]+corners[:1]):
            xy.extend((a, np.linspace(a[-1], b[0], 9)[1:-1]))
        return on_shell(np.vstack(xy), depth)

    outer = ring(0, 0)
    pane = ring(.039, .032)
    inside = ring(.039, .040)
    liner = ring(.028, .049)
    for name, edge, ceiling in [('body', outer, 3.202), ('CabLiner', liner, 3.197)]:
        tris = f.geometry(name).reshape(-1, 3, 6)
        x, y, z = tris[:, :, :3].transpose(2, 0, 1)
        cut = ((x.min(1)>5.13) & (x.max(1)<6.12) & (y.min(1)>2.09) &
               ((y+.137*np.maximum(0, x-5.58)).max(1)<ceiling) & (abs(z).min(1)>1.25))
        patch = tris[cut & (z.min(1)>0)]
        region = sh.union_all(sh.polygons(patch[:, :, :2]))
        assert len(region.interiors)==1 and len(patch)*2==cut.sum()
        lookup = {tuple(v[:2]): v for v in patch.reshape(-1, 6)}
        border = np.array([lookup[q] for q in list(region.exterior.coords)[:-1]])
        if name=='CabLiner':
            edge[:, 3:] *= -1
        wall = panel(border, edge)
        f.mesh(f.root, name, np.vstack((tris[~cut].reshape(-1, 6), mirror(wall))))

    def strip(a, b):
        # Counterclockwise rings seen from outside. Winding faces into the reveal.
        p, q = a[:, :3], b[:, :3]
        pn, qn = np.roll(p, -1, axis=0), np.roll(q, -1, axis=0)
        t = np.stack((p, pn, qn, p, qn, q), axis=1).reshape(-1, 3, 3)
        normal = unit(np.cross(t[:, 1]-t[:, 0], t[:, 2]-t[:, 0]))
        return np.concatenate((t, np.repeat(normal[:, None], 3, axis=1)), axis=2)

    steps = [outer, ring(.005, -.002), ring(.015, -.002), ring(.022, .003),
             ring(.026, .023), ring(.039, .026), pane, inside, liner]
    rim = np.concatenate([strip(a, b) for a, b in zip(steps, steps[1:])])

    # Reuse the glass node so that no old pane survives the rebuild. Preserve
    # the windshield and all interior trim outside this single side aperture.
    for name in ('CabSeal', 'CabPillar', 'CabInnerGlass'):
        t = f.geometry(name).reshape(-1, 3, 6)
        x, y, z = t[:, :, :3].transpose(2, 0, 1)
        old = ((x.min(1)>5.48) & (x.max(1)<6.10) & (y.min(1)>2.44) &
               (y.max(1)<3.20) & (abs(z).min(1)>1.35))
        assert old.sum()=={'CabSeal':1076, 'CabPillar':484, 'CabInnerGlass':236}[name]
        f.mesh(f.root, name, t[~old].reshape(-1, 6))
    f.mesh(f.root, 'SideWindowSeal', mirror(rim), 'CabSeal')

    # Include interior samples so there is no diagonal crease across the glass.
    grid = np.mgrid[5.45:5.98:.075, 2.55:3.04:.07].reshape(2, -1).T
    points = np.vstack((pane[:, :2], grid))
    faces = sh.delaunay_triangles(sh.multipoints(points))
    xy = sh.get_coordinates(faces).reshape(-1, 4, 2)[:, :3]
    glass = oriented(on_shell(xy.reshape(-1, 2), .032).reshape(-1, 3, 6))
    inner = glass[:, ::-1].copy()
    inner[:, :, 2] -= .008
    inner[:, :, 3:] *= -1
    f.mesh(f.root, 'cabGlass', mirror(glass))
    f.mesh(f.root, 'SideWindowInnerPane', mirror(inner), 'CabInnerGlass')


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
    points = np.asarray(outline)
    _, ids = np.unique(points.round(8), axis=0, return_index=True)
    points = points[ids]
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
    contour = sh.Polygon([(6.136,3.094),(6.335,2.89),(6.66,2.609),
                          (6.815,2.450),(6.136,2.450)]).buffer(-.033).buffer(.033)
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
