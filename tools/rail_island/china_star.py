"""DJJ2 LOD0 forebody loft. Coordinates in metres, +X forward, Y up.
Run after stripping artwork, before packing. Requires Shapely >= 2.1.
"""
from collections import defaultdict

import numpy as np
import shapely as sh


STATIONS = np.array([6.18, 6.58, 6.98, 7.38, 7.78, 8.18, 8.53, 8.88, 9.23,
                     9.53, 9.78, 10.03, 10.2225, 10.35, 10.4605, 10.5455,
                     10.605, 10.6475, 10.673, 10.6849, 10.69])
WIDTH_HEIGHT = [1.298, 1.294, 1.287, 1.277, 1.244, 1.193, 1.143, 1.097,
                1.046, 1.002, .972, .952, .942, .936, .931, .927, .924, .922, .921, .920]
SKIN = "blue body teal screenGlass surround trim seam grille lampLens lampLight lampHead lampTail chrome".split()


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-14)


def cubic(t):
    a = t[..., None]
    b = 1-a
    return np.concatenate((b**3, 4-6*a*a+3*a**3, 4-6*b*b+3*b**3, a**3), -1)/6


def interp(t, s, curve):
    return np.stack([np.interp(t, s, p) for p in curve.T], -1)


def distance(curve):
    return np.r_[0., np.linalg.norm(np.diff(curve, axis=0), axis=1).cumsum()]


class Loft:
    """One tensor-product spline, shared by paint, glass and all cut edges.

    Use the source only as section measurements. Arc length distributes
    controls independently of the old triangle fans and paint slivers.
    V=0 is roof centre, 12 the side, 16 the skirt joint and 18 the belly.
    """
    def __init__(self, data):
        pts = np.concatenate([data[k][0] for k in SKIN]).reshape(-1, 3)
        pts = pts[pts[:, 2] >= 0]
        rows = []
        for i, x in enumerate(STATIONS[:-1]):
            p = pts[abs(pts[:, 0]-x)<.00005, 1:]
            p = p[np.argsort(-p[:, 0])]
            if i == 0:
                p = p[(p[:, 0]>.95) | (p[:, 1]>1.59)]
            p = p[np.r_[True, np.diff(p[:, 0]) < -1e-6]]
            mid = np.argmin(abs(p[:, 0]-WIDTH_HEIGHT[i]))
            foot = len(p)-1 if i<9 else len(p)-3
            upper, lower = p[:mid+1], p[mid:foot+1]
            a, b = distance(upper), distance(lower)
            a *= 12/a[-1]
            b *= 4/b[-1]
            if i == 0:
                self.start = np.r_[a, 12+b[1:]], p
                f, n = (np.concatenate([data[k][j] for k in ("blue","body","teal")]).reshape(-1,3)
                        for j in range(2))
                sel = (abs(f[:,0]-x)<.00005) & (n[:,1]>-.5)
                self.join_n = n[sel][np.linalg.norm(p[:,None]-f[sel,1:], axis=2).argmin(1)]
            row = np.vstack((interp(np.arange(0,12,.5), a, upper),
                             interp(np.arange(0,4,.5), b, lower), p[foot:]))
            if i<9:
                row = np.vstack((row, [row[-1,0]-.018, row[-1,1]*.65],
                                 [row[-1,0]-.027, 0]))
            # Dampen alternation from the faceted section samples, keeping
            # the roof symmetric and the skirt joint on its original rail.
            row = np.vstack((row[:32], interp(np.arange(0,2.01,.5), np.arange(3), row[32:])))
            for _ in range(4):
                prev = np.vstack((row[1]*[1,-1],row[:-1]))
                nxt = np.vstack((row[1:],row[-2]*[1,-1]))
                row[:31] += .21*(prev+nxt-2*row)[:31]
            if i<9:
                row[33] = 2*row[32]-row[31]
            rows.append(np.column_stack((np.full(len(row), x), row)))
        tip = np.zeros_like(rows[0]) + [10.69, .920, 0.]
        # Mirror the terminal derivative in X to round off the pole.
        mirror = 2*tip-rows[-1]
        mirror[:,0] = rows[-1][:,0]
        cap = tip.copy()
        cap[:,0] += (tip[:,0]-rows[-1][:,0])*.5
        grid = np.array([2*rows[0]-rows[1], *rows, cap, mirror, mirror])
        self.grid = np.concatenate((grid[:,1:2]*[1,1,-1], grid,
                                    grid[:,-2:-4:-1]*[1,1,-1]), 1)

    def pos(self, uv):
        u,v = uv.T
        r = 2*v
        i,j = u.astype(int), r.astype(int)
        h = self.grid[i[:,None,None]+np.arange(4)[:,None], j[:,None,None]+np.arange(4)]
        xyz = np.einsum('ni,nj,nijc->nc', cubic(u-i), cubic(r-j), h)
        near = u<1
        if near.any():
            s, p = self.start
            # Interpolate the rear join exactly, fade into the new net.
            w = 1-u[near]
            t = v[near]
            k = r[near].astype(int)
            base = np.einsum('ni,nic->nc',cubic(r[near]-k),
                             self.grid[1,k[:,None]+np.arange(4),1:])
            xyz[near,1:] += (w*w*(3-2*w))[:,None]*(interp(t,s,p)-base)
        return xyz

    def sample(self, uv):
        # Compute the same derivatives on both sides of a material boundary.
        uv = uv.reshape(-1, 2)
        p = self.pos(uv)
        du, dv = np.eye(2)*.0005
        a = self.pos(np.minimum(uv+du,[20,18]))-self.pos(np.maximum(uv-du,0))
        b = self.pos(np.minimum(uv+dv,[20,18]))-self.pos(np.maximum(uv-dv,0))
        n = np.cross(b,a)
        axis = (uv[:,1]==0)|(uv[:,1]==18)
        p[axis,2] = n[axis,2] = 0.
        pole = uv[:,0]==20
        p[pole], n[pole] = [10.69,.92,0], [1,0,0]
        n = unit(n)
        join = uv[:,0]<1
        w = (1-uv[join,:1])**2
        n[join] = unit(w*interp(uv[join,1], self.start[0], self.join_n)+(1-w)*n[join])
        return p, n


def curve(points, steps=6, loop=False):
    p = np.asarray(points, float)
    k = np.arange(len(p) if loop else len(p)-1)
    c = np.vstack((p[-1],p,p[:2])) if loop else np.vstack((2*p[0]-p[1],p,2*p[-1]-p[-2]))
    q = np.einsum('sj,ijc->isc', cubic(np.arange(steps)/steps), c[k[:,None]+np.arange(4)])
    return q.reshape(-1,2) if loop else np.vstack((q.reshape(-1,2),p[-1]))


def half_outline(points):
    p = np.asarray(points)
    return sh.Polygon(curve(np.vstack((p,p[-2:0:-1]*[1,-1])),loop=True)).intersection(sh.box(0,0,20,18))


def panels(loft):
    # All of these paths cut the same curved surface, including the gaskets.
    edge = [(0,0),(20,0),(20,18),(9,18),(9,16),(0,16)]
    shell = sh.Polygon(edge)
    stripe = curve([(0,loft.start[0][7]),(1,6.45),(2,7.52),(3,7.65),(4,7.73),
                    (5,7.53),(6,7.28),(7,6.55),(7.64,5.30),(8,3.3),(8.18,1.5),(8.18,0)])
    blue = sh.Polygon(np.vstack(([0,0],stripe)))
    belt = curve([(0,loft.start[0][13]),(1,12.3),(2,13),(3,13.6),(4,13.76),
                  (6,13.88),(8,13.86),(9.5,13.75),(11,13.94),(12,14.36),
                  (13,15.1),(13.85,16.6),(13.96,18)])
    teal = sh.Polygon(np.vstack((belt,[(0,18)])))
    frame = half_outline([(1.62,0),(1.52,1.96),(.81,4.36),(1.1,5.29),(2.39,6.85),
                          (3.12,7.01),(4.32,6.18),(4.92,4.73),(5.19,2.1),(5.19,0)])
    screen = half_outline([(2.3,0),(2.36,2.19),(1.30,4.69),(1.78,5.29),(2.89,6.02),
                           (3.26,6.13),(4.25,5.25),(4.67,3.92),(4.81,2.13),(4.81,0)])
    high = half_outline([(5.78,0),(5.78,1.35),(5.92,1.39),(7.42,1.85),
                         (7.64,1.78),(7.62,0)])
    side = sh.Polygon(curve([(4.98,8.82),(5.08,8.51),(5.86,7.97),(6.60,7.53),
                             (7.72,5.8),(8.64,5.52),(9.24,5.98),(9.2,6.94),
                             (8.25,8.49),(7.18,9.03),(5.45,8.98)],loop=True))
    joint = sh.LineString(curve([(10.90,0),(10.90,4.2),(10.83,8.2),
                                 (10.56,11.7),(10.32,13.79)])).buffer(.016)
    axis = np.r_[10.89,np.arange(11,20,.25),20.]
    width = np.minimum(.70,.00043/loft.pos(np.column_stack((axis,np.full_like(axis,.1))))[:,2].clip(.0001))
    mid = sh.Polygon([*zip(axis,width),(20,0),(axis[0],0)])
    width = np.minimum(.20,.00043/loft.pos(np.column_stack((axis,np.full_like(axis,17.9))))[:,2].clip(.0001))
    lower = sh.Polygon([*zip(axis,18-width),(20,18),(axis[0],18)])
    mid = mid.union(lower).union(sh.box(19.92,0,20,18))
    lock = sh.Point(12.79,0).buffer(.15,quad_segs=8)
    lock = sh.affinity.scale(lock,1,1.85,origin='center')
    grate = sh.Polygon([(8.4,0),(8.4,1.265),(10.4,1.53),(10.4,0)])
    regions = []
    for name, region in [
            ("trim",lock), ("seam",mid.union(joint)), ("grille",grate),
            ("lampLens",side.buffer(-.061)), ("lampLens",high.union(sh.affinity.scale(
                high,1,-1,origin=(0,0))).buffer(-.06)),
            ("trim",side.union(high)), ("screenGlass",screen), ("surround",frame),
            ("blue",blue), ("teal",teal), ("body",shell)]:
        part = region.intersection(shell)
        regions.append((name,part))
        shell = shell.difference(part)
    return regions


def tessellate(loft, regions):
    # Polygonize ALL boundaries together; adjacent materials share actual
    # vertices, even where a parting line crosses several grid cells.
    us = np.r_[np.arange(0,12,.16),np.arange(12,20,.25),9.,19.92,20.]
    vs = np.r_[np.arange(0,16,.25),np.arange(16,18.01,.125)]
    paths = [p.boundary for _,p in regions]
    paths.extend(sh.LineString([(u,0),(u,18)]) for u in np.unique(us))
    paths.extend(sh.LineString([(0,v),(20,v)]) for v in vs)
    paths.extend(sh.LineString([(0,v),(.16,v)]) for v in loft.start[0])
    cells = sh.get_parts(sh.polygonize(sh.get_parts(sh.union_all(paths,grid_size=1e-7))))
    centers = sh.point_on_surface(cells)
    for name, patch in regions:
        inside = cells[sh.contains(patch,centers)]
        tris = sh.get_parts(sh.constrained_delaunay_triangles(inside))
        uv = sh.get_coordinates(tris).reshape(-1,4,2)[:,:3]
        p,n = loft.sample(uv)
        yield name, uv, p.reshape(-1,3,3), n.reshape(-1,3,3)


class Parts:
    def __init__(self):
        self.parts = defaultdict(list)

    def add(self, name, p, n, mirror=True):
        p = np.asarray(p,dtype='<f4').reshape(-1,3,3)
        n = np.asarray(n,dtype='<f4').reshape(-1,3,3)
        c = np.cross(p[:,1]-p[:,0], p[:,2]-p[:,0])
        keep = np.linalg.norm(c,axis=1)>1.e-11
        p,n,c = p[keep],n[keep],c[keep]
        flip = (c*n.mean(1)).sum(1)<0
        p[flip], n[flip] = p[flip,::-1], n[flip,::-1]
        self.parts[name].append((p,n))
        if mirror:
            self.parts[name].append((p[:,::-1]*[1,1,-1],n[:,::-1]*[1,1,-1]))

    def strip(self,name,a,b,na,nb):
        for p,n in [(np.stack((a[:-1],a[1:],b[1:]),1),np.stack((na[:-1],na[1:],nb[1:]),1)),
                    (np.stack((a[:-1],b[1:],b[:-1]),1),np.stack((na[:-1],nb[1:],nb[:-1]),1))]:
            self.add(name,p,n)

    def light(self, origin, radius, bulb, back):
        # Axial section of the lamp. Revolve around X, so the aperture
        # is vertical regardless of the rake of the exterior fairing.
        angle = np.linspace(0,np.pi*2,33)
        radial = np.column_stack((np.zeros_like(angle), np.cos(angle), np.sin(angle)))
        forward = np.array([1,0,0])
        def lathe(name, profile):
            for (x,r),(y,s) in zip(profile,profile[1:]):
                a = origin+radius*(x*forward+r*radial)
                b = origin+radius*(y*forward+s*radial)
                n = unit((s-r)*forward-(y-x)*radial)
                self.strip(name,a,b,n,n)
        lathe("trim",[(.04,.98),(-.06,1.03),(-.84,1.03),(-.84,.56),
                      ((back-origin[0])/radius,.56)])
        lathe("chrome", [(-.59,.16),(-.56,.31),(-.47,.50),(-.33,.68),
                         (-.14,.83),(.04,.90),(.08,.93),(.08,.98)])
        lathe("chrome",[(.08,.98),(.04,.98)])
        lathe(bulb,[(.005,0),(-.026,.19),(-.13,.28),(-.49,.28),(-.59,.16)])

    def well(self, uv, p, central):
        # Carry the actual tessellated lens boundary down to a recessed
        # backplate. The centreline of the twin high beams stays open.
        edges = np.stack((uv,np.roll(uv,-1,1)),2).reshape(-1,2,2)
        xyz = np.stack((p,np.roll(p,-1,1)),2).reshape(-1,2,3)
        _,ids = np.unique(edges.reshape(-1,2),axis=0,return_inverse=True)
        _,first,cnt = np.unique(np.sort(ids.reshape(-1,2),axis=1),axis=0,
                                return_index=True,return_counts=True)
        sel = first[cnt==1]
        sel = sel[edges[sel,:,1].max(1)>0]
        a,b = xyz[sel].transpose(1,0,2)
        center = np.array([8.33,2.105,0.] if central else [8.08,1.698,1.072])
        def inner(q):
            return center + (q-center)*[0,.92,.96]
        c,e = inner(a),inner(b)
        v = unit(np.cross(b-a,c-a))
        v[(v*(center-a)).sum(1)<0] *= -1
        # Share normals around the inside wall, but leave a sharp seat
        # against the vertical rear plate and a crisp edge at the gasket.
        _,idx = np.unique(np.vstack((a,b)),axis=0,return_inverse=True)
        sums = np.zeros((idx.max()+1,3))
        np.add.at(sums,idx.ravel(),np.vstack((v,v)))
        na,nb = np.split(unit(sums[idx.ravel()]),2)
        self.add("lampLight",np.stack((a,b,c),1),np.stack((na,nb,na),1))
        self.add("lampLight",np.stack((b,c,e),1),np.stack((nb,na,nb),1))
        self.add("lampBed",np.stack((c,e,np.broadcast_to(center,c.shape)),1),
                 np.tile([1,0,0],(len(c),3,1)))
        if central:
            self.light([8.55,2.102,.102],.078,"lampHead",center[0])
        else:
            self.light([8.72,1.706,1.121],.097,"lampHead",center[0])
            self.light([8.78,1.637,.944],.042,"lampTail",center[0])



def plough(parts, loft, under):
    # Join the green pilot to its original sole plate and the new skirt.
    edge = under.reshape(-1,3)
    edge = edge[(edge[:,0]>=6.17999)&(edge[:,2]>=0)&(edge[:,1]<.941)]
    x = np.unique(edge[:,0])
    foot = np.array([edge[edge[:,0]==i].max(0) for i in x])
    u = np.r_[np.arange(0,9,.16),np.full(17,9.)]
    v = np.r_[np.full(len(u)-17,16.),np.arange(16,18.01,.125)]
    top,n = loft.sample(np.column_stack((u,v)))
    lower = interp(distance(top)/distance(top)[-1],distance(foot)/distance(foot)[-1],foot)
    w = np.linspace(0,1,10)[:,None,None]
    hull = (1-w)*top+w*lower
    hull[:,:,2] -= .035*np.sin(np.pi*w[:,:,0])*np.minimum(1,top[:,2])*np.minimum(1,u/3)
    a,b = np.gradient(hull,axis=(0,1))
    normals = unit(np.cross(a,b))
    blend = np.clip((8.9-u)*1.5,0,1)[:,None]
    normals[0] = unit(n*blend+normals[0]*(1-blend))
    normals[:,0] = [0,0,1]
    normals[:,-1] = [1,0,0]
    for i in range(len(w)-1):
        parts.strip("teal", hull[i],hull[i+1],normals[i],normals[i+1])
    mid = lower.copy()
    mid[:,2] = 0
    down = np.tile([0,-1,0],(len(mid),1))
    parts.strip("under",lower,mid,down,down)


def rebuild(doc, blocks):
    top = doc['nodes'][doc['scenes'][0]['nodes'][0]]
    assert top['name']=='proc-vehicle-cr-china-star'
    attrs = {}
    data = {}
    for i in top['children']:
        node = doc['nodes'][i]
        if 'mesh' not in node:
            continue
        name = node['name']
        prim, = doc['meshes'][node['mesh']]['primitives']
        attrs[name] = prim['attributes']
        data[name] = [np.frombuffer(blocks[attrs[name][k]],'<f4').reshape(-1,3,3).astype(float)
                      for k in ('POSITION','NORMAL')]
    loft, parts = Loft(data), Parts()
    for name, uv, p, n in tessellate(loft, panels(loft)):
        if name=='lampLens':
            parts.well(uv,p,p[:,:,2].max()<.5)
        parts.add(name,p,n)
    plough(parts,loft,data['under'][0])
    for name in SKIN+['under']:
        p,n = data[name]
        keep = p[:,:,0].max(1)<6.18001
        if keep.any():
            parts.parts[name].append((p[keep],n[keep]))
    for name, height in [('slot',.0016),('wiperArm',.005)]:
        p,n = data[name]
        sel = p.mean(1)[:,0]>6.18
        q = p[sel].reshape(-1,3)
        us = np.linspace(0,12,501)
        u = np.interp(q[:,0],loft.pos(np.column_stack((us,0*us)))[:,0],us)
        a,b = 0*u, 0*u+6
        for _ in range(22):
            mid = (a+b)*.5
            left = loft.pos(np.column_stack((u,mid)))[:,2]<abs(q[:,2])
            a,b = np.where(left,mid,a), np.where(left,b,mid)
        y = loft.pos(np.column_stack((u,mid)))[:,1]
        if name=='slot':
            q[:,1] = y+height
        else:
            q[:,1] += max(0,(y-q[:,1]).max()+height)
        p[sel] = q.reshape(-1,3,3)
        parts.parts[name].append((p,n))

    # Reuse the original lamp materials where possible. Keep the window
    # separate from the new transparent headlamp covers.
    for mat in doc['materials']:
        if mat['name']=='lampLens':
            mat.update(alphaMode='BLEND')
            mat['pbrMetallicRoughness'].update(baseColorFactor=[.32,.39,.41,.235],
                                               metallicFactor=.18,roughnessFactor=.105)
        if mat['name']=='lampLight':
            mat['pbrMetallicRoughness'].update(baseColorFactor=[.15,.16,.16,1],metallicFactor=.56)
    doc['materials'].append(dict(name='lampBed',pbrMetallicRoughness=dict(
        baseColorFactor=[.027,.031,.033,1],metallicFactor=.22,roughnessFactor=.42)))
    attrs['lampBed'] = {}
    for k in ('POSITION','NORMAL'):
        idx = len(blocks)
        attrs['lampBed'][k] = idx
        doc['accessors'].append(dict(bufferView=idx,componentType=5126,type='VEC3'))
        doc['bufferViews'].append(dict(buffer=0,target=34962,byteStride=12))
        blocks.append(b'')
    top['children'].append(len(doc['nodes']))
    doc['nodes'].append(dict(name='lampBed',mesh=len(doc['meshes'])))
    doc['meshes'].append(dict(primitives=[dict(mode=4,attributes=attrs['lampBed'],
                                               material=len(doc['materials'])-1)]))
    for name, groups in parts.parts.items():
        p,n = [np.concatenate(arr).astype('<f4') for arr in zip(*groups)]
        assert np.allclose(np.linalg.norm(n,axis=2),1,atol=1e-5),name
        for k,arr in [('POSITION',p),('NORMAL',n)]:
            idx = attrs[name][k]
            vec = arr.reshape(-1,3)
            doc['accessors'][idx].update(count=len(vec),min=vec.min(0).tolist(),max=vec.max(0).tolist())
            blocks[idx] = vec.tobytes()
