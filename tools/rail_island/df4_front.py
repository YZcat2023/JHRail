"""Offline DF4 cab-end inserts. Run py -3 -B tools/rail_island/df4_front.py TEMP_DIR
then run Godot --headless --script res://tools/rail_island/df4_pack.gd -- TEMP_DIR.
Coordinates (metres) follow the donor: +X forward, +Y up. Mirror across Z,
then rotate the complete end through pi in the packer. No runtime generation.
"""
from collections import defaultdict
from pathlib import Path
import sys
import numpy as np

X, Y, Z = np.eye(3)
PI = np.pi
lin = np.linspace


def unit(v):
    return v / np.maximum(1.e-12, np.linalg.norm(v, axis=-1, keepdims=True))


def grid(mat, xyz, facing, normals=None, wrap=False):
    """Orient actual triangles (Godot clockwise), including reflected parts."""
    p = np.asarray(xyz, float)
    if normals is None:
        du = np.gradient(p, axis=1)
        if wrap:
            du[:, 0] = du[:, -1] = p[:, 1] - p[:, -2]
        normals = unit(np.cross(du, np.gradient(p, axis=0)))
        if (normals * facing).sum() < 0:
            normals *= -1
    v = np.concatenate([p, np.broadcast_to(normals, p.shape)], axis=-1)
    a,b,c,d = v[:-1,:-1],v[:-1,1:],v[1:,1:],v[1:,:-1]
    t = np.stack([a,b,c,a,c,d], axis=2).reshape(-1,3,6)
    face = np.cross(t[:,2,:3]-t[:,0,:3], t[:,1,:3]-t[:,0,:3])
    keep = np.linalg.norm(face, axis=1)>1.e-10
    dot = (face*t[:,:,3:].mean(1)).sum(1)
    t[dot<0] = t[dot<0, ::-1]
    assert np.all(abs(dot[keep]) > 1.e-12), mat
    # At a highly curved corner the interpolated vertex direction can
    # cross a facet's tangent plane. Project only that endpoint back into
    # the visible hemisphere, without turning the entire lip into flat faces.
    geometric = unit(face)*np.sign(dot[:,None])
    normal = t[:,:,3:]
    alignment = np.sum(geometric[:,None]*normal,axis=2,keepdims=True)
    normal[:] = unit(normal+np.maximum(0,.025-alignment)*geometric[:,None])
    batches[mat].append(t[keep])


def tube(mat, path, r, axis, count=9):
    path = np.array(path)
    tangent = unit(np.gradient(path,axis=0))
    u = unit(np.cross(tangent,axis))[:,None,:]
    v = np.cross(tangent[:,None,:],u)
    a = lin(0,2*PI,count+1)[None,:,None]
    n = u*np.cos(a)+v*np.sin(a)
    grid(mat,path[:,None,:]+n*r,None,n)


def lathe(mat, origin, profile, count, lift=None):
    # Profiles run outwards across a face, or rearwards along the housing.
    radius,depth = np.array(profile).T[:,:,None,None]
    a = lin(0,2*PI,count+1)[None,:,None]
    radial = Y*np.sin(a)+Z*np.cos(a)
    p = origin+radial*radius+X*depth
    axial = np.gradient(radius,axis=0)
    if lift is not None:
        # Tilt the normals with the rising centreline before orienting triangles.
        rise = np.asarray(lift)[:,None,None]
        p += Y*rise
        axial = axial + np.sin(a)*np.gradient(rise,axis=0)
    n = unit(X*axial-radial*np.gradient(depth,axis=0))
    grid(mat,p,None,n)


def outline(w,h,r):
    a = lin(0,PI/2,6)
    arcs = []
    for i,(u,v) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]):
        t = a+i*PI/2
        arcs.extend(zip(u*(w-r)+r*np.cos(t),v*(h-r)+r*np.sin(t)))
    return np.array(arcs+[arcs[0]])


def optics(origin, glass, r, sag, depth):
    # A pressed lens with two curved boundaries and a closed rim.
    # Spherical segment, not a hemisphere. Both faces are concentric.
    # Analytic normals allow a coarser crown. Internal parts behind
    # frosted glass do not need the rim tessellation.
    count = 4
    segments = 24 if glass=='head' else 20
    dish_segments = 8
    core_segments = 6
    R = (r*r+sag*sag)/(2*sag)
    wall = .005 if r<.1 else .010
    a = lin(0,np.arcsin(r/R),count+1)[:,None,None]
    b = lin(0,2*PI,segments+1)[None,:,None]
    n = np.cos(a)*X+np.sin(a)*(np.sin(b)*Y+np.cos(b)*Z)
    center = origin+X*(sag-R+(.004 if glass=="head" else -.005))
    outer = center+R*n
    inner = center+(R-wall)*n
    grid(glass,outer,None,n)
    grid(glass,[outer[-1],inner[-1]],X,unit(n[-1]-X*np.cos(a[-1])))
    # Only the roof lamp has an exposed seal.
    if glass=='head':
        lathe('roofBezel',origin,[(.178,-.060),(.182,-.035),(.184,-.008),
                                  (.195,.006),(.226,.006),(.242,-.012),
                                  (.242,-.043),(.232,-.060),(.178,-.060)],count=segments)
    else:
        # One pale rolled retainer, 8 mm across. The return laps the metal
        # face even in the troughs of the corrugations. No second dark band.
        lathe('nickel',origin,[(r-.001,-.009),(r+.0005,-.0006),(r+.007,-.0025),(r+.007,-.009)],count=segments)
    # Concave mirrored dish, recessed socket and separate opal bulb.
    s = lin(.20,1.055,3)
    lathe('silver', origin,
          list(zip(r*s,-depth+(.72*depth)*s*s)),count=dish_segments)
    lathe('socket',origin,[(0,-.68*depth),(.23*r,-depth)],count=core_segments)
    lathe('bulb',origin,
          [(0,-.53*depth),(.108*r,-.72*depth)],count=core_segments)



def marker_panel(center, radius):
    # One continuous pressed sheet, two holes. All dimensions in metres.
    # Sample the vertical flutes in one phase across both holes. The frame
    # overlaps the plate by 3 mm and its return is below the deepest trough.
    flutes = 9
    pitch = .508/flutes
    depth = .00185
    freq = 2*PI/pitch
    stations = lin(-.254, .254, 2*flutes+1)
    seat = radius+.001

    def strip(z, low, high):
        offset = -.006 + depth*np.cos(z*freq)
        normal = unit(X + (depth*freq*np.sin(z*freq))[:,None]*Z)
        base = center + offset[:,None]*X + z[:,None]*Z
        grid('plate',[base+np.asarray(y)[...,None]*Y for y in (low,high)],X,normal)

    left = -.254
    for axis in (-.127,.127):
        l,h = axis-seat,axis+seat
        strip(np.r_[left,stations[(stations>left)&(stations<l)],l],-.126,.126)
        # Interleave exact circular stations near the tangencies. The hole
        # stays behind the rolled rim as the press profile simplifies at range.
        arc = axis + seat*np.cos(lin(0,PI,11))
        z = np.unique(np.round(np.r_[arc,stations[(stations>l)&(stations<h)]],8))
        cut = np.sqrt(np.maximum(0,seat**2-(z-axis)**2))
        cut[[0,-1]] = 0
        strip(z,cut,.126)
        strip(z,-.126,-cut)
        left = h
    strip(np.r_[left,stations[(stations>left)&(stations<.254)],.254],-.126,.126)


def lamps():
    o = 10.145*X+4.155*Y
    # One roof-painted pressing from the dark retaining ring to the fairing.
    # Match the ring's angular stations; there is no joint at the taper.
    lathe('roof',o,[(.225,-.030),(.243,-.046),(.247,-.11),(.247,-.69),
                    (.224,-.82),(.18,-.98),(.09,-1.18)],
          count=24,lift=[0,.0014,.0055,.043,.073,.121,.181])
    optics(o,'head',.184,.038,.102)
    marker_radius = .086
    for side in [-1,1]:
        c = X*10.335+Y*2.2525+Z*side*1.156
        def frame(mat,profile):
            rings=[]
            for inset,x in profile:
                uv = outline(.264-inset,.1375-inset,.036-inset*.65)
                rings.append(c+x*X+uv[:,:1]*Z+uv[:,1:]*Y)
            grid(mat,rings,X,None,True)
        frame('paint',[(.008,-.007),(.012,-.418)])
        # The fluted plate is set slightly behind the narrow folded border.
        frame('polish',[(.014,-.008),(.006,.003),(.004,-.018)])
        marker_panel(c,marker_radius)
        for slot in [-1,1]:
            lamp = c+Z*side*slot*.127
            optics(lamp,'ruby' if slot<0 else 'clear',marker_radius,.035,.049)
        for z in [-.222,.222]:
            for y in [-.099,.099]:
                lathe('steel',c+Z*z+Y*y,[(0,-.003),(.005,-.004),(.006,-.007)],count=4)


# The cab is parameterised by distance around the lower sill. Upper and
# lower seams use the actual shell stations; interpolate the lean per station.
sill = np.array([[10.2898,0],[10.28,.33],[10.2477,.70],[10.1949,1.06],
                 [10.1548,1.2],[10.0998,1.3],[10.0148,1.385],[9.8997,1.46],
                 [9.76,1.52],[9.5899,1.57],[9.3399,1.6],[8.25,1.6]])
eave = np.array([[10.06,3.78],[10.0498,3.78],[10.0179,3.78],[9.9648,3.78],
                 [9.925,3.78],[9.87,3.78],[9.7859,3.7764],[9.6743,3.7635],
                 [9.5409,3.7403],[9.3791,3.7109],[9.1347,3.69],[8.25,3.69]])
station = np.r_[0,np.linalg.norm(np.diff(sill,axis=0),axis=1).cumsum()]


def cab(side):
    # The red-marked side-window jambs must stay plumb. Blend their shell
    # correction into nearby wall samples so the glazing, seal and body remain
    # one continuous surface instead of pinching at a single vertex column.
    windows = [(.168,1.201,2.968,3.671,.097),(1.35,1.68,2.973,3.665,.069),
               (1.79,2.32,2.986,3.615,.049),(2.51,2.85,2.977,3.39,.058)]
    # These two rear jambs are the red-marked upright edges on the side view.
    vertical_edges = {hi:(bt,tp,(bt+tp)*.5) for lo,hi,bt,tp,_radius in windows[2:]}
    du = 1.e-4
    def shell_x(u,y):
        sill_x = np.interp(u,station,sill[:,0])
        eave_x = np.interp(u,station,eave[:,0])
        eave_y = np.interp(u,station,eave[:,1])
        blend = (y-2.95)/(eave_y-2.95)
        return sill_x + (eave_x-sill_x)*blend
    def smooth01(value):
        value = np.clip(value,0.,1.)
        return value*value*(3.-2.*value)
    def wall_x(u,y):
        u,y = np.broadcast_arrays(u,y)
        x = shell_x(u,y)
        for edge,(bt,tp,anchor_y) in vertical_edges.items():
            across = 1.-smooth01(np.abs(u-edge)/.12)
            below = np.where(y<bt,smooth01((y-(bt-.08))/.08),1.)
            above = np.where(y>tp,1.-smooth01((y-tp)/.08),1.)
            target = shell_x(edge,anchor_y)
            x += across*below*above*(target-shell_x(edge,y))
        return x
    def wall_normal(u,y):
        u,y = np.broadcast_arrays(u,y)
        ulo = np.maximum(0.,u-du)
        uhi = np.minimum(station[-1],u+du)
        dx = (wall_x(uhi,y)-wall_x(ulo,y))/np.maximum(1.e-9,uhi-ulo)
        dz = (np.interp(uhi,station,sill[:,1])-np.interp(ulo,station,sill[:,1]))/np.maximum(1.e-9,uhi-ulo)
        dy = (wall_x(u,y+du)-wall_x(u,y-du))/(2.*du)
        return unit(np.stack([dz,-dz*dy,-side*dx],axis=-1))

    def wall(u,y,d=0):
        u,y,d = np.broadcast_arrays(u,y,d)
        n = wall_normal(u,y)
        x = wall_x(u,y)
        z = np.interp(u,station,sill[:,1])
        return ((x+d*n[...,0])[...,None]*X + (y+d*n[...,1])[...,None]*Y
                + (side*z+d*n[...,2])[...,None]*Z)
    # Four independent apertures: windshield, wraparound quarter, sliding
    # light and door. Sweep both skins, jamb and seal with identical samples.
    edges = [0,1.278,1.737,2.43,station[-1]]
    for j,(lo,hi,bt,tp,r) in enumerate(windows):
        l,h = edges[j:j+2]
        r = min(r,(hi-lo)*.48)
        a = lin(0,PI/2,6)
        u = np.r_[lo+r-r*np.cos(a),lin(lo+r,hi-r,10)[1:-1],hi-r+r*np.sin(a)]
        u = np.unique(np.r_[u,station[(station>lo)&(station<hi)]])
        dy = r-np.sqrt(np.maximum(0,r*r-np.maximum(0,np.maximum(lo+r-u,u-hi+r))**2))
        def skin(us,lower,upper):
            for mat,off,sgn in [('paint',0,1),('lining',-.038,-1)]:
                edge_normals = np.stack([wall_normal(us,lower),wall_normal(us,upper)])
                grid(mat,[wall(us,lower,off),wall(us,upper,off)],side*Z,edge_normals*sgn)
        for left,right in [(l,lo),(hi,h)]:
            us = np.r_[left,station[(station>left)&(station<right)],right]
            skin(us,2.95,np.interp(us,station,eave[:,1]))
        skin(u,2.95,bt+dy)
        skin(u,tp-dy,np.interp(u,station,eave[:,1]))
        # Keep the side window slightly open like the reference.
        glass_top = tp-dy if j!=2 else tp-.099
        for off,sgn in [(-.009,1),(-.017,-1)]:
            glass_normals = np.stack([wall_normal(u,bt+dy),wall_normal(u,glass_top)])
            grid('window',[wall(u,bt+dy,off),wall(u,glass_top,off)],side*Z*sgn,glass_normals*sgn)
        bot = np.stack([u,bt+dy],axis=1)
        top = np.stack([u,tp-dy],axis=1)[::-1]
        loop = np.vstack([bot,top,bot[0]])
        perimeter = wall(*loop.T,-.006)
        grid('lining',[wall(*loop.T,-.045),wall(*loop.T,0)],wall((hi+lo)/2,(bt+tp)/2)-perimeter,wrap=True)
        facing = wall_normal(loop[:,0],loop[:,1])
        tube('seal',perimeter,.017 if j<2 else .013,facing)
        if j==2:
            tube('steel',wall(u,glass_top,-.012),.008,Y)
        if j==0:
            # Outboard parked blades, jointed arms and spindle boots.
            tube('wiper',wall([.805,1.102],[3.735,3.42],.038),.010,X)
            tube('seal',wall([1.115,1.085],[3.59,3.062],.015),.012,X)
            tube('wiper',wall([1.115,1.085],[3.55,3.12],.026),.007,X)
            for s,y in [(.805,3.735),(1.103,3.42)]:
                tube('wiper',wall(s,y,[-.002,.043]),.016,Y)
    tube('polish',wall(1.734,[2.963,3.63],.023),.015,X)
    # Tangent quarter-circle returns on the handrails under the glazing.
    for start,end in [(.242,1.13),(1.56,2.365)]:
        def rail(u,d):
            p = wall(u,2.95,d)
            p[...,1] = 2.84
            p[...,0] += np.interp(u,[0,station[-2],station[-1]],[.047,.047,0])
            return p
        a = lin(0,PI/2,6)
        us = np.r_[start+.036*(1-np.cos(a)),lin(start+.036,end-.036,10)[1:-1],end-.036+.036*np.sin(a)]
        out = np.r_[.019+.036*np.sin(a),np.full(8,.055),.019+.036*np.cos(a)]
        tube('polish',np.vstack([rail(start,-.01),rail(us,out),rail(end,-.01)]),.013,Y)
        for u0 in (start,end):
            tube('steel',rail(u0,[-.013,.012]),.024,Y)


def box(mat,center,size):
    for i in range(3):
        n,u,v = np.roll(np.eye(3),-i,axis=0)
        for s in (-1,1):
            grid(mat,[[center+(n*s+u*a+v*b)*size*.5 for a in (-1,1)] for b in (-1,1)],s*n,s*n)


def interior():
    # Recessed returns obscure the unfinished engine room, not the windows.
    box('lining',X*8.27+Y*3.31,np.array([.04,.85,3.198]))
    box('lining',X*9.07+Y*3.696,np.array([1.55,.024,2.58]))
    box('lining',X*9.09+Y*2.92,np.array([1.65,.042,2.80]))
    for s in (-1,1):
        box('desk',X*9.86+Y*2.96+Z*s*.63,np.array([.39,.07,1.05]))
        box('desk',X*9.13+Y*3.13+Z*s*.75,np.array([.12,.46,.45]))
        box('socket',X*9.135+Y*3.402+Z*s*.75,np.array([.12,.108,.294]))
        box('wiper',X*9.82+Y*3.027+Z*s*.65,np.array([.165,.091,.51]))



def ribs(side):
    # Raised pressed bands, not contrasting stripes. Follow the taper below
    # the waist and keep the three staggered ends on the return into the side.
    path = np.array([[10.2088,0],[10.199,.33],[10.1668,.7],[10.114,1.06],
                     [10.0739,1.2],[10.0189,1.3],[9.9338,1.385],[9.8188,1.46],
                     [9.6791,1.52],[9.575,1.551],[9.509,1.57],[9.409,1.582],[9.259,1.6],[8.25,1.6]])
    tangent = unit(np.gradient(path,axis=0))
    tangent[0] = [0,1]
    out = tangent[:,1:]*X-side*tangent[:,:1]*Z
    for j,(low,high,last) in enumerate([(1.375,1.457,9),(1.457,1.53,11),(1.53,1.625,13)]):
        samples = 9
        a = lin(0,1,samples)[:,None,None]
        y = low+(high-low)*a
        p = path[:last+1]
        offset = out[:last+1]
        extra = .007+.012*np.sin(PI*a)**.62
        coords = p[:,:1]*X+side*p[:,1:]*Z+y*Y+(y-1.2)*.13*X
        if j==2:
            coords[:,-1,0]=8.25
        surface = coords+offset*extra
        slope = np.gradient(extra,axis=0)/np.gradient(y,axis=0)
        n = unit(offset-(slope+.13*offset[:,0:1])*Y)
        grid('stripe',surface,None,n)
        if j!=2:
            grid('stripe',[surface[:,-1],coords[:,-1]-.004*offset[-1]],-X)
        if j in (0,2):
            k = 0 if j==0 else -1
            grid('stripe',[surface[k],coords[k]-.003*offset],-Y if j==0 else Y)


def pilot(side):
    # z measured on the upper seam. The bottom edge narrows towards the track.
    knots=np.array([0,.3285,.6971,1.0554,1.1908,1.2849,1.3654,1.4379,1.4755])
    top=np.array([10.1749,10.1649,10.1329,10.0802,10.0416,9.9898,9.9092,9.7981,9.7103])
    low=np.array([10.1388,10.1291,10.0971,10.045,10.008,9.9613,9.8866,9.841,9.8235])
    def pos(u,y,depth=0):
        u,y,depth = np.broadcast_arrays(u,y,depth)
        a = (y-.17)/.462
        x = np.interp(u,knots,low)*(1-a)+np.interp(u,knots,top)*a
        z = u-(1-a)*np.interp(u,knots,[0,.0022,.0042,.0066,.0133,.0217,.0281,.061,.0969])
        return (x+depth)[...,None]*X+y[...,None]*Y+side*z[...,None]*Z
    def patch(u,bt,tp):
        n=unit(np.interp(u,knots,np.r_[0,-np.gradient(top,knots)[1:]])[:,None]*side*Z+X-.085*Y)
        grid('pilot',[pos(u,bt),pos(u,tp)],None,n)
    for j,(bt,tp) in enumerate([(.17,.37),(.37,.499),(.499,.632)]):
        y = .302+.129*j
        left,right = .252+.098*j,1.197+.086*j
        for l,h in [(0,left),(right,knots[-1])]:
            patch(np.r_[l,knots[(knots>l)&(knots<h)],h],bt,tp)
        a = lin(0,PI/2,6)
        r=.037
        u = np.unique(np.r_[left+r*(1-np.cos(a)),knots[(knots>left+r)&(knots<right-r)],right-r+r*np.sin(a)])
        dy = np.sqrt(np.maximum(0,r*r-np.maximum(0,np.maximum(left+r-u,u-right+r))**2))
        dy[[0,-1]]=0
        patch(u,bt,y-dy)
        patch(u,y+dy,tp)
        uu=np.r_[u,u[-2::-1]]
        yy=y+np.r_[dy,-dy[-2::-1]]
        rings=[]
        for inset,d in [(0,0),(.003,-.002),(.006,-.007),(.006,-.033)]:
            rings.append(pos(uu+inset*np.clip(((left+right)*.5-uu)/(.5*(right-left)-r),-1,1),yy+(y-yy)*inset/r,d))
        toward = np.clip((np.clip(uu,left+r,right-r)-uu)/r,-1,1)[:,None]*side*Z+((y-yy)/r)[:,None]*Y
        shell = unit(X-side*np.interp(uu,knots,np.gradient(top,knots))[:,None]*Z-.08*Y)
        lip = unit(np.stack([shell,.6*shell+.8*toward,.12*shell+toward,toward]))
        grid('pilot',rings,None,lip)
    for y in (.17,.632):
        grid('pilot',[pos(knots,y),pos(knots,y,-.11)],-Y if y==.17 else Y)
    grid('pilot',[pos(knots[-1],[.17,.632]),pos(knots[-1],[.17,.632],-.11)],side*Z)


def build(folder):
    global batches
    from df4_sides import build as sides
    batches=defaultdict(list)
    lamps()
    interior()
    for side in (-1,1):
        cab(side)
        ribs(side)
        pilot(side)
    write_batch(folder/'ends.bin',batches)
    batches=defaultdict(list)
    sides(globals())
    write_batch(folder/'sides.bin',batches)


def write_batch(path,parts):
    total=0
    with path.open('wb') as f:
        for k in sorted(parts):
            data=np.concatenate(parts[k]).astype('<f4')
            assert np.isfinite(data).all() and np.allclose(np.linalg.norm(data[:,:,3:],axis=2),1),k
            points,idx=np.unique(data.reshape(-1,6),axis=0,return_inverse=True)
            f.write((k+' '+str(len(points))+' '+str(idx.size)+chr(10)).encode())
            points[:,:3].tofile(f)
            points[:,3:].tofile(f)
            idx.astype('<i4').tofile(f)
            total+=len(data)
    print(path.name,total,'triangles')


if __name__=='__main__':
    build(Path(sys.argv[1]))
