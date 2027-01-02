"""QJ front-end detail, in source metres. +X forward, +Y up."""
from collections import defaultdict
from math import pi, tau
import numpy as np
from qj_detail import X, Y, Z, circle, faces, fan, handrail, lathe, polar, strip, unit


def block(center, size, basis=(X,Y,Z)):
    parts = []
    for i, axis in enumerate(basis):
        a, b = (basis[j]*size[j]/2 for j in (i-2,i-1))
        for side in (-1,1):
            c = center+side*axis*size[i]/2
            parts.append(strip(np.array([c-a-b,c-a+b]), np.array([c+a-b,c+a+b]), side*axis))
    return np.concatenate(parts)


def pin(center, axis, r, length, k):
    side = unit(np.cross(axis, Z if abs(axis @ Z)<.95 else Y))
    rim = circle(k, side, np.cross(axis, side))
    return lathe(center, axis, rim, [(0,0), (0,r), (.77*length,r), (length,.82*r), (length,0)])


def dome(center, radius, sag, ring, steps):
    # The reflector and lens are separate paraboloids, both visible from +X.
    parts = []
    for t in np.linspace(1, 0, steps+1):
        c = center + sag*(1-t*t)*X
        loop = c + radius*t*ring
        n = unit(radius*X+2*sag*t*ring)
        if t != 1:
            if t:
                parts.append(strip(last, loop, normal, n))
            else:
                ns = np.stack([normal[:-1], normal[1:], n[:-1]], 1)
                parts.append(faces(np.stack([last[:-1], last[1:], loop[:-1]], 1), ns))
        last, normal = loop, n
    return np.concatenate(parts)


def headlamp(out, level, k):
    c = 3.725*Y
    ring = circle(k,Y,Z)
    out['black'].append(lathe(c,X,ring,[(6.685,0),(6.685,.142),(6.73,.189),(6.8,.211),
                                        (7.038,.212),(7.058,.224),(7.095,.224),(7.095,.185)]))
    out['lampRim'].append(lathe(c,X,ring,[(7.075,.221),(7.08,.227),(7.108,.227),
                                          (7.119,.22),(7.122,.212),(7.122,.19),(7.116,.185),(7.084,.185)]))
    out['dark'].append(lathe(c,X,ring,[(7.099,.186),(7.113,.184),(7.113,.175),(7.062,.175)]))
    out['lampHead'].append(dome(c+7.101*X,.177,.027,ring,(12,7,4)[level]))
    out['steel'].append(dome(c+7.066*X,.178,-.153,ring,(12,6,3)[level]))
    out['black'].append(pin(c+6.903*X,X,.044,.078,k//2))
    out['lampRim'].append(dome(c+6.98*X,.036,.028,ring,(6,4,2)[level]))
    # Rolled visor with a longer crown than its two cheeks.
    angle = np.linspace(-1.46,1.46,k//2+1)
    n = polar(angle,Y,Z)
    tip = 7.113+.137*np.cos(angle)**2
    base = c+6.97*X+.218*n
    edge = c+np.outer(tip,X)+.241*n
    out['fitting'].extend([strip(base,edge,n),strip(base-.009*n,edge-.009*n,-n),
                           strip(edge,edge-.009*n,X)])
    for i, side in [(0,-1),(-1,1)]:
        pair = np.array([base[i],edge[i]])
        out['fitting'].append(strip(pair,pair-.009*n[i],side*(np.cos(angle[i])*Z-np.sin(angle[i])*Y)))
        out['fitting'].append(block([6.806,3.7,side*.11],[.335,.204,.05]))
        out['lampRim'].append(pin(c+7.03*X+side*.208*Z,side*Z,.033,.043,k//4))
    for v in polar(np.arange(6)*tau/6,Y,Z):
        out['steel'].append(pin(c+7.12*X+.202*v,X,.008,.008,(10,6,4)[level]))
    out['black'].append(block([6.899,3.5,0],[.362,.038,.426]))
    out['black'].append(block([6.975,3.348,0],[.108,.3,.279]))
    out['plate'].append(block([7.046,3.346,0],[.04,.26,.54]))
    for side in (-1,1):
        out['plate'].append(pin([7.065,3.346,side*.246],X,.011,.009,k//8))


def smokebox(out, level, k):
    c, center = 3.09*Y, 3.046*Y
    ring = circle(k,Y,Z)
    out['smokebox'].append(lathe(c,X,ring,[(4.07,1.05),(6.65,1.05),(6.65,0)]))
    out['seam'].append(lathe(c,X,ring,[(6.545,1.049),(6.552,1.06),(6.633,1.06),
                                        (6.657,1.046),(6.657,1.027),(6.65,1.023)]))
    out['dark'].append(lathe(center,X,ring,[(6.649,.604),(6.675,.604),(6.682,.59),(6.682,.544)]))
    profile = [(6.666,.565),(6.71,.565),(6.718,.546),(6.718,.507)]
    out['door'].extend([lathe(center,X,ring,profile), dome(center+6.718*X,.507,.095,ring,(14,8,4)[level])])
    small = (12,8,5)[level]
    for v in polar(np.arange(48)*tau/48,Y,Z):
        out['rib'].append(pin(c+6.648*X+1.004*v,X,.016,.022,small))
    for v in polar(np.arange(8)*tau/8,Y,Z):
        if abs(v @ Y)>.99: continue
        out['fitting'].append(block(c+6.66*X+.758*v,[.045,.364,.039],(X,v,np.cross(X,v))))
    for v in polar((np.arange(12)+.5)*tau/12,Y,Z):
        a = center+.561*v
        out['black'].append(block(a+6.705*X,[.112,.135,.072],(X,v,np.cross(X,v))))
        out['rib'].append(pin(a+6.758*X,X,.023,.026,small))
    for side in (-1,1):
        h = center + side*.256*Y
        out['fitting'].append(block(h+6.757*X-.426*Z,[.053,.059,.332]))
        out['black'].append(block(h+6.691*X-.626*Z,[.091,.106,.226]))
        out['fitting'].append(pin(h+6.756*X-.584*Z-.084*Y,Y,.044,.168,k//4))
        for z in (-.328,-.48):
            out['seam'].append(pin(h+6.782*X+z*Z,X,.014,.014,small))
        y = 3.09+side*.529
        out['black'].append(block([6.69,y,-.858],[.092,.132,.325]))
        for dy in (-.044,.044):
            out['fitting'].append(block([6.755,y+dy,-.865],[.088,.025,.297]))
        out['fitting'].append(pin([6.756,y-.105,-.954],Y,.038,.21,k//4))
        out['fitting'].append(pin([6.647,2.349,side*.525],X,.039,.06,small))
    out['white'].append(handrail([(6.66,2.349,.525),(6.778,2.349,.525),
                                  (6.778,2.349,-.525),(6.66,2.349,-.525)],.016,.052,small, (9,5,3)[level]))
    out['seam'].append(handrail([(6.801,3.086,-.183),(6.87,3.114,-.323),
                                 (6.802,3.019,-.523),(6.746,3.192,-.702)],.018,.054,small,(8,4,2)[level]))



def deflectors(out, level):
    # Constant thickness around the roll, with a swept-back leading edge.
    steps = (30,16,8)[level]
    for s in (-1,1):
        t = np.linspace(0, 1, steps+1)
        n = polar(t*1.19, s*Z, Y)
        root = 3.9*Y + .98*s*Z
        back = root+.62*n + np.outer(4.15+.22*t**2, X)
        front = root+.62*n + np.outer(7.42-.62*(.47*t+.53*t*t), X)
        a,b = back-.03*n,front-.03*n
        out['sheet'].extend([strip(back, front, n), strip(a,b,-n), strip(back,a,-X),strip(front,b,X),
                             strip(np.array([a[-1],b[-1]]),np.array([back[-1],front[-1]]),Y)])
        curve = np.array([[4.15,3.9,0],[4.15,2.62,0],[6.03,2.62,0],
                          [7.09,1.24,0],[7.42,1.24,0],[7.42,3.9,0]])
        for offset, side in [(1.6,s),(1.57,-s)]:
            p = curve+offset*s*Z
            out['sheet'].append(faces(p[[[0,1,2],[0,2,5],[2,3,4],[2,4,5]]],side*Z))
        for p,q in zip(curve,curve[1:]):
            e = np.array([p,q]); out['sheet'].append(strip(e+1.57*s*Z,e+1.60*s*Z,unit(np.cross(q-p,Z))))
        # Paired pressed beads. Round the shoulder across the width, then
        # fade the depth to zero before reaching either sheet edge.
        for j in range(7):
            for y in (3.785-j*.358,3.646-j*.358):
                lo = 4.214 if y>2.65 else 6.10+(2.62-y)*1.06/1.38
                hi = 7.36
                v = np.linspace(-pi,pi,(12,8,4)[level]+1)
                for inner in (False,True):
                    axis = s*Z*(-1 if inner else 1)
                    base = (1.57 if inner else 1.60)*s*Z+y*Y
                    width, rise = (.034,.016) if inner else (.039,.026)
                    rows, normals = [], []
                    for x, scale, slope in [(lo,0,0),(lo+.029,.5,25),(lo+.058,1,0),
                                             (hi-.058,1,0),(hi-.029,.5,-25),(hi,0,0)]:
                        h = rise*(1+np.cos(v))*.5
                        rows.append(base+x*X+np.outer(v*width/pi,Y)+np.outer(h*scale-.0006,axis))
                        normals.append(unit(axis+np.outer(np.sin(v)*scale*rise*pi/(2*width),Y)-np.outer(h*slope,X)))
                    for u,w,r,tan in zip(rows,rows[1:],normals,normals[1:]):
                        if inner:
                            out['seam'].append(strip(u,w,r,tan))
                        else:
                            # Under the rolled shoulder the paint is in shade even in
                            # diffuse garage light. Preserve the smooth shared normals.
                            j0 = (len(v)-1)//2
                            out['black'].append(strip(u[:j0+1],w[:j0+1],r[:j0+1],tan[:j0+1]))
                            out['rib'].append(strip(u[j0:],w[j0:],r[j0:],tan[j0:]))



def apron(out, level):
    """Cast pilot. Each cell joins its rim to a rounded through opening."""
    steps = (8,5,3)[level]
    a = np.concatenate([np.linspace(i*pi/2,(i+1)*pi/2,steps+1) for i in range(4)])
    c,s = np.cos(a),np.sin(a)
    # Walk the four corners in (transverse,height) coordinates.
    signs = np.repeat([[1,1],[-1,1],[-1,-1],[1,-1]],steps+1,axis=0)
    def surface(z,y):
        return np.column_stack((7.75-.40*(y-.10)-.26*z*z, y,z))

    def cell(z0,z1,y0,y1,margin=.026,cap=.048,shift=0.,edges=(0,2)):
        # Taper the outer wings toward the top. Lay out the holes within the
        # same tapered domain so the top and bottom webs stay continuous.
        def warp(z,y):
            return z + shift*(y-y0)/(y1-y0)*(z-z0)/(z1-z0)
        def outline(inset):
            r = min(.036-inset, (z1-z0)/2-margin-inset-.001, cap-inset)
            z = (z0+z1)*.5+signs[:,0]*((z1-z0)*.5-margin-inset-r)+r*c
            y = (y0+y1)*.5+signs[:,1]*((y1-y0)*.5-cap-inset-r)+r*s
            return surface(warp(z,y),y)
        p = np.array([[z1,y1],[z0,y1],[z0,y0],[z1,y0]])
        p[:,0] = warp(p[:,0],p[:,1])
        boundary = surface(p[:,0],p[:,1])
        loop = outline(0)
        hole = outline(.008)
        # Subdivide around each curved corner without a zero-length outer edge.
        for sign,off in ((1,0),(-1,-.064)):
            pts = loop if sign==1 else hole
            f = []
            for i in range(4):
                start = i*(steps+1)
                for j in range(start,start+steps):
                    f.append([boundary[i],pts[j],pts[j+1]])
                end = start+steps
                f.extend([[boundary[i],pts[end],boundary[(i+1)%4]],
                          [boundary[(i+1)%4],pts[end],pts[(end+1)%len(pts)]]])
            tri = np.array(f)+off*X
            normal = unit(X+.40*Y+.52*tri[:,:,2,None]*Z)
            out['pilot'].append(faces(tri,sign*normal))
        lip = hole-.010*X
        for j in range(len(loop)):
            ids = [j,(j+1)%len(loop)]
            edge = hole[ids[1]]-hole[j]
            toward = unit(np.cross(edge,X))
            out['pilot'].append(strip(loop[ids],lip[ids],unit(toward+X)))
            out['pilot'].append(strip(lip[ids],hole[ids]-.064*X,toward))
        for j in edges:
            pair = boundary[[j,(j+1)%4]]
            out['pilot'].append(strip(pair,pair-.064*X,unit(np.cross(X,pair[1]-pair[0]))))
    for i in range(-5,5):
        cell(i*.126,(i+1)*.126,.135,.663,.025,.05)
    for side in (-1,1):
        # Two flared wings, each with a tall and a short lightening port.
        for low,high in [(.135,.326),(.326,.663)]:
            width = .27-.19*(low-.135)/.528
            shrink = -.19*(high-low)/.528
            start = len(out['pilot'])
            cell(.63,.63+width,low,high,.043,.038,shrink,(2,3) if low==.135 else (0,3))
            if side<0:
                for piece in out['pilot'][start:]:
                    piece[:,:,[2,5]] *= -1
                    piece[:] = piece[:,::-1].copy()
        for z in (.406,.526,.646):
            out['pilot'].append(block([7.494,.906,side*z],[.112,.565,.072]))
            for y in (.793,1.102):
                out['beam'].append(pin([7.545,y,side*z],X,.021,.022,(12,8,5)[level]))
    # Rolled lower wear strip across the entire curved leading edge.
    z = np.linspace(-.903,.903,(48,28,16)[level]+1)
    edge = surface(z,np.full_like(z,.135))
    profile = [(-.073,.032),(.002,.032),(.021,.019),(.026,-.03),(-.073,-.03),(-.073,.032)]
    loops = [edge+x*X+y*Y for x,y in profile]
    for left,right in zip(loops,loops[1:]):
        out['beam'].append(strip(left,right,unit(np.cross(Z-.52*z[:,None]*X,right-left))))
    for i,sign in [(0,-1),(-1,1)]:
        pts = np.array([l[i] for l in loops])
        out['beam'].append(fan(pts[:-1].mean(0),pts,sign*Z))


def buffer_beam(out, level):
    k = (16,10,6)[level]
    out['beam'].append(block([7.39,1.09,0],[.16,.30,3.24]))
    for y in (.948,1.232):
        out['beam'].append(block([7.398,y,0],[.175,.017,3.244]))
    out['beam'].append(handrail([(7.454,1.117,-1),(7.52,1.117,-1),(7.52,1.30,-1),
                                 (7.52,1.30,1),(7.52,1.117,1),(7.454,1.117,1)],.016,.048,k,(8,5,3)[level]))
    for side in (-1,1):
        out['beam'].append(block([7.48,1.26,side*.45],[.106,.12,.05]))
        out['beam'].append(block([7.473,.916,side*.516],[.078,.486,.338]))
        out['fitting'].append(block([7.574,.901,side*.29],[.14,.406,.059]))
        for y in (.76,1.049):
            out['knuckle'].append(pin([7.638,y,side*.29],X,.033,.029,k))
    # Rounded cast shoulders, jaw pivot and retaining pin on the existing coupler.
    out['knuckle'].append(pin([7.886,.656,.091],Y,.096,.424,k*2))
    out['fitting'].append(pin([7.886,1.078,.091],Y,.057,.022,k))
    out['knuckle'].append(pin([7.918,.691,-.177],Y,.075,.342,k*2))
    out['dark'].append(block([7.672,.877,0],[.026,.297,.406]))
    out['pipe'].append(handrail([(7.46,1.113,-.737),(7.634,1.113,-.737),
                                 (7.725,.898,-.575),(7.832,.545,-.492),
                                 (7.87,.19,-.363),(7.853,.105,-.351)],.035,.103,k,(10,6,3)[level]))
    out['pipe'].append(pin([7.458,1.113,-.737],X,.058,.114,k))
    out['fitting'].append(pin([7.869,.198,-.365],unit(-Y-.2*X+.12*Z),.046,.098,k))
    apron(out,level)


def build(level, source):
    out = defaultdict(list)
    k = (96,56,32)[level]
    headlamp(out,level,k)
    smokebox(out,level,k)
    deflectors(out,level)
    buffer_beam(out,level)
    # Retain unrelated surfaces from the same source material batches.
    for name, count, keep in [
        ('black',428,np.r_[0:88,224:428]), ('steel',100,np.r_[0:48,76:100]),
        ('dark',68,np.r_[0:12,48:68]), ('smokebox',178,np.r_[0:96]),
        ('fitting',1194,np.r_[0:428,544:1194]), ('sheet',412,np.r_[0:56,204:412]),
        ('seam',996,np.r_[0:370,418:450,498:530,660:996]), ('plate',36,np.r_[0:24]),
        ('pipe',1088,np.r_[0:568,632:1088]), ('knuckle',44,np.r_[0:44]),
        ('white',494,np.r_[84:96,132:144,350:398])]:
        assert len(source[name])==count, name
        out[name].append(source[name][keep])
    for name,count in [('beam',66),('pilot',414),('door',152),('rib',212)]:
        assert len(source[name])==count, name
    for side in (-1,1):
        base = 1.09*Y+side*1.36*Z
        ring = circle(k//2, Y, Z)
        out['white'].append(lathe(base, X, ring, [(7.466,.096), (7.477,.096), (7.49,.088),
                                                   (7.49,.063), (7.479,.056)]))
        out['dark' if side<0 else 'marker'].append(dome(base+7.479*X,.056,.009,ring,(6,4,2)[level]))
    return out
