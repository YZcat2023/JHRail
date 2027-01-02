"""Generate SS9-0076 LOD0 in metres from the recovered 0076 stations.
py -3 tools/ss9/rebuild_0076.py <scratch>
godot --headless --script res://tools/ss9/pack_0076.gd -- <scratch> <original-0076.scn> <output.scn>
"""
import numpy as np
from shapely import Polygon, box, union_all, transform, orient_polygons
import rebuild as m
from rebuild import (X, Y, Z, PI, lin, unit, grid, faces, block, sweep, rod,
                     lathe, rr, patch, rim, optic, ENDS, ALL, ONE)

# MAIN sill, GROUP11 cab and GROUP10 crown. Tangents are shared across
# adjacent stations, including the joins between different paint colours.
W = 1.52751
H = 3.631
BREAK = 7.893
STATIONS = np.array([
    [.677,10.291,1.434], [1.044,10.463,1.514], [1.254,10.552,W],
    [1.426,10.634,W], [1.581,10.702,W], [1.714,10.746,W],
    [1.83,10.767,W], [1.911,10.769,W], [2.029,10.751,W],
    [2.215,10.694,W], [2.501,10.578,W], [2.784,10.434,W],
    [3.044,10.273,W], [3.316,10.094,W], [3.488,9.96,W],
    [H,9.847,W], [3.872,9.63,1.372], [4.001,9.493,1.276],
    [4.123,9.362,1.195], [4.374,9.036,1.028], [4.54,8.764,.878],
    [4.613,8.594,.773], [4.636,8.47,.669]])
Y0, Z0, W0 = STATIONS.T
DZ = np.gradient(Z0,Y0)
DW = np.gradient(W0,Y0)
DW[2:16] = 0
DW[15] = -.66


def profile(y,a,t):
    j=np.clip(np.searchsorted(Y0,y)-1,0,len(Y0)-2)
    h=Y0[j+1]-Y0[j]
    k=(y-Y0[j])/h
    return a[j]+(a[j+1]-a[j])*k*k*(3-2*k)+h*k*(1-k)*((1-k)*t[j]-k*t[j+1])


def length(y):
    return profile(y,Z0,DZ)


def width(y):
    return np.where((y>=1.254)&(y<=H),W,profile(y,W0,DW))


def sag(x):
    return .021*x**2+.006*x**4


def face(uv,d=0):
    x,y=uv[...,0],uv[...,1]
    return X*x[...,None]+Y*y[...,None]+Z*(length(y)-sag(x)+d)[...,None]


def fn(uv):
    x,y=uv[...,0],uv[...,1]
    return unit(Z+X*(.042*x+.024*x**3)[...,None]+Y*((length(y-.0001)-length(y+.0001))/.0002)[...,None])


def side(uv,d=0):
    return X*(W+d)+Y*uv[...,1,None]+Z*uv[...,0,None]


def sn(uv):
    return np.broadcast_to(X,uv.shape[:-1]+(3,))


def edge(y):
    return length(y)-.36


def part(name,copies=ALL):
    m.group,m.copies=name,copies


def rounded(points,r):
    poly=Polygon(points).buffer(-r,join_style='mitre').buffer(r,quad_segs=9)
    return np.array(orient_polygons(poly).exterior.coords[:-1])


def panel(mat,poly,mapper,n,depth=0,back=False):
    if poly.is_empty or poly.area<1e-10:
        return
    # Clips long edges to the nose's curved longitudinal and transverse
    # sections. Planar side sheets need no additional divisions.
    if mapper is face:
        lo,bot,hi,top=poly.bounds
        for i in range(int(np.floor(bot/.044)),int(np.ceil(top/.044))):
            strip=poly.intersection(box(-2,i*.044,2,(i+1)*.044))
            if strip.area<1e-10: continue
            for j in range(int(np.floor(lo/.148)),int(np.ceil(hi/.148))):
                tile=strip.intersection(box(j*.148,0,(j+1)*.148,5))
                if tile.area>1e-10: patch(mat,tile,mapper,n,depth)
    else:
        patch(mat,poly,mapper,n,depth)
    if back:
        panel('Lining',poly,mapper,lambda uv:-n(uv),depth-.04)


def dense(uv,pitch=.032):
    return np.array(Polygon(uv).segmentize(pitch).exterior.coords[:-1])


def opening(uv,mapper,n,glass='Glass',depth=.018):
    loop=dense(uv)
    rim('Seal',loop,mapper,n,[(0,-.042),(0,.002),(.006,.009),(.021,.011),(.031,.003),(.031,-.042),(0,-.042)])
    rim('Satin',loop,mapper,n,[(.004,.007),(.006,.012),(.010,.012),(.012,.008)])
    pane=Polygon(uv).buffer(-.028)
    panel(glass,pane,mapper,n,-depth)
    panel(glass,pane,mapper,lambda u:-n(u),-depth-.004)


def welded(mat,uv,mapper,n):
    # Only shading normals change across a stamped 9 mm groove.
    rim(mat,dense(uv),mapper,n,[(0,0,0),(.0021,0,.72),(.0045,0,0),(.0069,0,-.72),(.009,0,0)])
    return Polygon(uv).buffer(-.0088)


def sides():
    cab=rr(9.168,3.018,.495,.627,.085,10)
    quarter=rounded([(9.478,2.751),(9.877,2.751),(9.877,2.84),
                     (9.685,3.301),(9.478,3.301)],.047)
    door=rr(8.55,2.68,.464,1.865,.031,8)
    step=rr(8.55,1.412,.402,.154,.069,10)
    # UV breakpoints x=605,643,666 correspond to the rising stripe.
    red=Polygon([(0,0),(11,0),(11,1.607),(8.84,1.607),(8.615,1.985),(0,1.985)])
    wall=Polygon([(0,1.254)]+[(edge(y),y) for y in levels(1.254,H)]+[(0,H)])
    red=red.union(Polygon([(9.76,1.607),(9.971,1.975),(9.865,2.605),(9.885,2.865),
                           (9.706,3.349),(9.467,H),(11,H),(11,1.607)]))
    # Two central bays plus two at opposite ends of the two side walls.
    for far,copies in [(True,ENDS),(False,[(1,-1),(-1,1)])]:
        part('SideShell',copies)
        centres=[.711,5.066,6.487] if far else [.711]
        ducts=[box(z-.643,2.225,z+.643,3.452) for z in centres]
        skin=wall.difference(union_all(ducts+[Polygon(w) for w in (cab,quarter,door,step)]))
        for poly,d in [(skin,0),(Polygon(door).buffer(-.006),-.004)]:
            for mat,zone in [('Carmine',poly.intersection(red)),('Ivory',poly.difference(red))]:
                panel(mat,zone,side,sn,d,True)
        for z in centres:
            radiator(z)
    part('CabWindows')
    opening(cab,side,sn)
    opening(quarter,side,sn)
    rim('Seal',door,side,sn,[(0,-.045),(0,0),(.006,-.003),(.009,-.042)])
    for y in [2.022,2.814]:
        rod('Satin',X*W+Y*y+Z*8.743,X*1.568+Y*y+Z*8.743,.027,16)
        rod('Nickel',X*1.568+Y*y+Z*8.743,X*1.568+Y*y+Z*8.602,.013)
    block('Carmine',[1.542,3.576,8.656],[.061,.029,1.497])
    block('Satin',[1.568,3.586,8.656],[.014,.019,1.497])
    # Rear-view mirror on a bent, round support.
    sweep('Satin',[[1.526,2.7,9.709],[1.581,2.7,9.709],[1.597,2.705,9.709],
                   [1.61,2.719,9.709],[1.612,2.777,9.709]],.012,Z)
    block('Seal',[1.612,2.827,9.709],[.034,.135,.179])
    block('Mirror',[1.63,2.827,9.709],[.005,.114,.158])
    part('CabSteps')
    rim('Carmine',step,side,sn,[(0,0),(.005,.002),(.009,0),(.011,-.034)])
    rim('Shadow',step,side,sn,[(.011,-.034),(.011,-.228)])
    patch('Well',Polygon(step),side,sn,-.227)
    block('Iron',[1.416,1.356,8.55],[.218,.027,.316])
    for x in lin(1.331,1.51,8):
        block('Satin',[x,1.373,8.55],[.009,.009,.303])
    for z,lo,hi,reach in [(8.258,1.532,3.017,.095),(8.844,1.532,3.017,.095),
                           (10.022,1.465,2.263,.083)]:
        for y in [lo,hi]:
            c=X*W+Y*y+Z*z
            rod('Satin',c-X*.006,c+X*.021,.033,16)
        m.handle(W,z,lo,hi,reach,.013)


def radiator(z):
    m.group='CoolingBank'
    # GROUP07: folded metal vertical vanes, 36 mm pitch, dark returns.
    count=36
    lip=np.array([[1.546,-.014],[1.553,-.011],[1.555,-.007],[1.553,-.004],
                  [1.548,-.002],[1.482,.017],[1.481,.013],[1.545,-.006]])
    p=np.empty((count,2,len(lip),3))
    p[:,:,:,0]=lip[:,0]
    p[:,:,:,1]=np.array([2.226,3.451])[None,:,None]
    p[:,:,:,2]=lip[:,1]+z-.643+(np.arange(count)[:,None,None]+.5)*1.286/count
    for i in range(len(lip)):
        j=(i+1)%len(lip)
        e=lip[j]-lip[i]
        faces('Louvre' if i<4 else 'Returns',
              p[:,[0,0,1,1,0,1],[i,j,i,i,j,j]],unit(np.array([e[1],0,-e[0]])))
    block('Well',[1.38,2.839,z],[.022,1.265,1.319])
    for s in (-1,1):
        block('Returns',[1.462,2.839,z+s*.646],[.17,1.251,.012])
        block('Returns',[1.462,2.839+s*.616,z],[.17,.012,1.294])
        block('Pearl',[1.545,2.839+s*.619,z],[.04,.036,1.326])
        block('Pearl',[1.545,2.839,z+s*.65],[.04,1.218,.026])
        for dz in lin(-.55,.55,6):
            c=X*1.565+Y*(2.839+s*.619)+Z*(z+dz)
            rod('Satin',c,c+.004*X,.007,6)


def levels(lo,hi):
    return np.unique([lo,hi,*[i*.044 for i in range(1,110) if lo<i*.044<hi]])


def front():
    part('FrontShell')
    glass=rr(.595,3.12,1.103,.733,.038,12)
    marker=rr(.912,1.872,.448,.228,.021,9)
    weld=rr(.912,1.872,.494,.282,.034,10)
    # Rectangular cream belt bends continuously over the twin lamp pockets.
    field=box(0,1.254,1.184,H).difference(Polygon(glass))
    belt=box(0,1.67,1.173,2.078)
    panel('Carmine',field.difference(belt),face,fn,back=True)
    panel('White',belt.difference(Polygon(weld)),face,fn,back=True)
    part('WeldNormals')
    panel('White',welded('White',weld,face,fn).difference(Polygon(marker)),face,fn)
    panel('Lining',Polygon(weld).difference(Polygon(marker)),face,lambda uv:-fn(uv),-.04)
    part('CabWindows')
    opening(glass,face,fn)
    def nose_pt(x,y,d=0):
        return face(np.array([x,y]),d)
    hub=nose_pt(.552,2.716,.063)
    rod('Iron',nose_pt(.552,2.716,-.008),hub,.037,20)
    rod('Seal',hub,nose_pt(.32,3.067,.058),.012)
    sweep('Seal',[nose_pt(x,y,.042) for x,y in zip(lin(.151,.519,13),lin(2.834,3.345,13))],.013,Z)
    part('TwinLamps')
    loop=dense(marker)
    rim('Satin',loop,face,fn,[(0,0),(.002,.004),(.009,.004),(.013,0),(.014,-.178)])
    rim('Seal',loop,face,fn,[(.011,0),(.016,.0005),(.018,-.005),(.018,-.076)])
    panel('Lens',Polygon(marker).buffer(-.016),face,fn,-.006)
    panel('Well',Polygon(marker),face,fn,-.176)
    for x,kind in [(.810,'Crystal'),(1.014,'Ruby')]:
        optic(X*x+Y*1.872+Z*10.677,Z,.084,.097,kind,'Reflector' if kind=='Crystal' else 'Mirror')
    p=nose_pt(.862,1.538)
    lathe('Pilot',p,Z,[(.05,-.035),(.05,.049),(.041,.056),(.034,.056),(.03,.018)],20)
    rod('Ruby',p,p+.059*Z,.035,20)
    # Recessed centre light with four segments.
    part('Marker',ENDS)
    block('Satin',[0,1.872,10.777],[.584,.17,.03])
    block('Seal',[0,1.872,10.794],[.564,.15,.009])
    for x in [-.206,-.069,.069,.206]:
        block('Returns',[x,1.872,10.8],[.129,.131,.006])
        for y in lin(1.817,1.928,8):
            block('Satin',[x,y,10.805],[.126,.004,.005])
        block('Ridge',[x,1.872,10.811],[.134,.133,.006])


def shoulder(y):
    # Bezier transition, tangent both to the cambered glazing face and
    # to the side wall. Upper stations draw the hood inward.
    w=width(y)
    joint=min(1.184,w-.34351)
    t=lin(0,1,21)[:,None]
    p=face(np.array([joint,y]))
    a=(w-joint)*.565
    q=p+a*(X-Z*(.042*joint+.024*joint**3))
    s=X*w+Y*y+Z*edge(y)
    r=s+Z*.182
    return (1-t)**3*p+3*(1-t)**2*t*q+3*(1-t)*t*t*r+t**3*s


def corners_and_hood():
    part('Corners')
    for a,b,mat in [(.677,1.254,'Pilot'),(1.254,H,'Carmine'),(H,4.636,'Carmine')]:
        ys=levels(a,b)
        rows=np.stack([shoulder(y) for y in ys])
        ns=unit(np.cross(np.gradient(rows,axis=1),np.gradient(rows,axis=0)))
        ns[:,0]=fn(rows[:,0,:2])
        if a==1.254: ns[:,-1]=X
        if a==H:
            # Horizontal sheets taper around the projector. The aperture
            # lies entirely inside the straight centre strip.
            # Use the same vertices as the shrinking shoulder right up to
            # the crest; a rectangular clip here can leave a hairline slit.
            f=np.array([np.column_stack([lin(.236,p[0],10),np.full(10,p[1])])
                        for p in rows[:,0]])
            grid(mat,face(f),normals=fn(f))
            grid('Lining',face(f,-.04),normals=-fn(f))
            side_rows=np.stack([rows[:,-1],rows[:,-1]*[1,1,0]+Z*7.908],axis=1)
            normals=unit(X-Y*np.gradient(width(ys),ys)[:,None])
            ns[:,-1]=normals
            grid(mat,side_rows,normals=normals[:,None,:])
            grid('Lining',side_rows-X*.035,normals=-normals[:,None,:])
            # Rounded crest, downward flange at the cab / centre deck joint.
            top=np.vstack([face(np.array([[0,b],[.148,b]])),face(f[-1,:-1]),
                           rows[-1],side_rows[-1,1],Y*b+Z*7.908])
            patch(mat,Polygon(top[:,[0,2]]),lambda v,d:X*v[...,0,None]+Y*b+Z*v[...,1,None],Y)
            back=np.stack([side_rows[:,1],side_rows[:,1]*[0,1,1]],axis=1)
            grid('Deck',back,-Z)
            for i in range(5):
                y=3.768+i*.071
                q=unit(X+Y*(width(y-.003)-width(y+.003))/.006)
                centre=X*width(y)+Y*y+Z*(8.265-i*.031)
                axes=(q,unit(np.cross(Z,q)),Z)
                block('Well',centre+.002*q,[.008,.047,.548-i*.064],axes)
                block('Deck',centre+.017*q+.019*axes[1],[.031,.017,.562-i*.064],axes)
        grid(mat,rows,normals=ns)
        grid('Lining',rows-.038*ns,normals=-ns)
        grid('Lining',[rows[:,0]-.038*ns[:,0],rows[:,0]-.04*Z],-Z)
        grid('Lining',[rows[:,-1]-.038*ns[:,-1],rows[:,-1]-.04*X],-X)
    part('Canopy')
    # Axis inside stays horizontal. Only the rubber seating ring follows
    # the inclined fairing. The vertical glass sits behind its upper lip.
    y0=3.841
    t=lin(-PI/2,PI/2,49)
    def loop(r):
        uv=np.column_stack([r*np.cos(t),y0+r*np.sin(t)])
        uv[[0,-1],0]=0  # exact mirror cut, not cos(pi/2) slivers
        return uv
    panel('Carmine',box(0,H,.236,4.636).difference(Polygon(loop(.181))),face,fn,back=True)
    loops=[(.183,-.004),(.181,.005),(.177,.011),(.171,.014),(.163,.013),(.158,.007),(.156,-.004)]
    ring=np.array([face(loop(r),d) for r,d in loops])
    normal=unit(np.cross(np.gradient(ring,axis=1),np.gradient(ring,axis=0)))
    grid('Seal',ring,normals=normal)
    inner=face(loop(.156))
    inner[:,2]=9.418
    radial=unit(inner-Z*9.418-Y*y0)
    grid('Iron',[ring[-1],inner],normals=-radial)
    m.copies=ENDS
    optic(Y*y0+Z*9.426,Z,.147,.187,'Crystal','Reflector')
    rod('Well',Y*y0+Z*9.19,Y*y0+Z*9.224,.162,36)


def roof():
    part('Roof')
    # Separate pressed sheets, folded margins and dark recessed drains.
    # Each joint has an unobstructed 20 mm mouth, not a painted stripe.
    arc=lin(0,PI/2,19)[:,None]
    cross=np.vstack([X*(W-.265*(1-np.cos(arc)))+Y*(H+.369*np.sin(arc)),Y*4])
    n=np.vstack([unit(X*.369*np.cos(arc)+Y*.265*np.sin(arc)),Y])
    for lo,hi in [(0,1.386),(1.406,4.388),(4.408,6.468),(6.488,7.886)]:
        part('RoofPanels')
        grid('Deck',[cross+Z*lo,cross+Z*hi],normals=n)
        grid('Lining',[cross+Z*lo-.035*n,cross+Z*hi-.035*n],normals=-n)
        for z,s in [(lo,-1),(hi,1)]:
            if z==0: continue
            grid('Deck',[cross+z*Z,cross+z*Z-.045*n],Z*s)
            if s==1:
                grid('Shadow',[cross+z*Z-.043*n,cross+(z+.022)*Z-.043*n],normals=n)
        # Off-centre stiffening rib, crown access cover, retained bolts.
        span=hi-lo
        block('Carmine',[1.429,3.929,(hi+lo)/2],[.04,.038,span-.012])
        block('Deck',[.597,4.009,(hi+lo)/2],[1.19,.018,span-.038])
        for z in lin(lo+.094,hi-.094,int(span/.41)+1):
            c=1.142*X+Y*4.018+Z*z
            rod('Satin',c,c+.011*Y,.016,6)
    part('Roof')
    grid('Deck',[[[W-.044,H,0],[W-.044,H,7.9]],[[W-.044,3.66,0],[W-.044,3.66,7.9]]],X)
    # Internal bulkhead only, leaving the eaves open to the recessed flange.
    grid('Shadow',[cross+Z*7.865-.05*n,cross*[1,0,0]+Z*7.865+Y*H],Z)


def insulator(c,h,axis=Y,count=5,mat='Porcelain'):
    # Smooth glazed ceramic sheds, rolled rims and a continuous neck.
    lathe('Satin',c,axis,[(.097,0),(.097,.021),(.085,.027),(0,.027)],20)
    rod(mat,c+.022*axis,c+axis*(h-.008),.044,20)
    pitch=(h-.061)/count
    for j in range(count):
        a=lin(0,2*PI,23)[:,None]
        r=unit(np.cross(axis,X if abs(axis[0])<.9 else Y))
        radial=r*np.cos(a)+np.cross(axis,r)*np.sin(a)
        profile=[(.042,.09),(.073,.08),(.094,.015),(.101,.038),(.103,.112),
                 (.101,.202),(.092,.294),(.063,.46),(.048,.653),(.043,.85)]
        rows=np.array([c+axis*(.031+(j+f)*pitch)+radial*r0 for r0,f in profile])
        ns=unit(np.cross(np.gradient(rows,axis=1),np.gradient(rows,axis=0)))
        ns[:,-1]=ns[:,0]=unit(np.cross((rows[:,1]-rows[:,-2]),np.gradient(rows[:,0],axis=0)))
        grid(mat,rows,normals=ns)
    lathe('Nickel',c,axis,[(.057,h-.05),(.071,h-.04),(.071,h-.014),(.052,h),(0,h)],18)


def equipment():
    part('RoofEquipment',ENDS)
    # The fixed frames bridge the four original Lift root pivots.
    for x in [-.548,.548]:
        for z in [4.958,6.293]:
            insulator(X*x+Y*4.017+Z*z,.329,count=4,mat='Ceramic')
        block('Pilot',[x,4.362,5.626],[.046,.058,1.464])
    for z in [5.144,6.126]:
        block('Iron',[0,4.371,z],[1.188,.064,.074])
        for x in [-.067,.067]:
            rod('Satin',X*x+Y*4.398+Z*z,X*(x*1.9)+Y*4.398+Z*z,.041,16)
    # Two ventilated housings. Keep a continuous curved roof and folded lips.
    for x,z,span in [(-.738,3.17,1.92),(.73,3.167,.774)]:
        a=lin(0,PI/2,11)
        p=np.array([[-.439,0],*[[-.297-.142*np.cos(t),.362+.142*np.sin(t)] for t in a],
                    *[[.297+.142*np.sin(t),.362+.142*np.cos(t)] for t in a],[.439,0]])
        poly=Polygon(p)
        c=X*x+Y*4.014+Z*z
        def mapper(uv,d): return c+X*uv[...,0,None]+Y*uv[...,1,None]+Z*d
        n=unit(np.gradient(p,axis=0))
        grid('Carmine',[mapper(p,-span/2),mapper(p,span/2)],normals=-X*n[:,1,None]+Y*n[:,0,None])
        for s in [-1,1]:
            patch('Deck',poly,mapper,Z*s,s*span/2)
            block('Returns',c+Y*.246+Z*s*(span/2+.004),[.702,.381,.014])
            for y in lin(.086,.415,9):
                block('Carmine',c+Y*y+Z*s*(span/2+.025),[.712,.011,.054],(X,.866*Y+.5*Z*s,.866*Z*s-.5*Y))
            block('Deck',c+X*.44*s+Y*.209,[.012,.34,span-.072])
            for y in lin(.075,.354,8):
                block('Carmine',c+X*.46*s+Y*y,[.049,.013,span-.049],(.866*X*s-.5*Y,.866*Y+.5*X*s,Z))
    for z in (2.37,4.328,6.295):
        insulator(X*.854+Y*4.017+Z*z,.45,count=5)
    # Route around the short duct through the central service corridor.
    bus=[[.854,4.466,0],[.854,4.466,2.37]]
    for z,rev in [(2.55,False),(3.91,True)]:
        bend=[]
        for a in lin(0,PI/2,8):
            bend.append([.724+.13*np.cos(a),4.466,z-.13+.13*np.sin(a)])
        for a in lin(0,PI/2,8):
            bend.append([.206-.13*np.sin(a),4.466,z+.13-.13*np.cos(a)])
        bus.extend([[x,y,2*z-d] for x,y,d in bend[::-1]] if rev else bend)
    sweep('Copper',bus+[[.854,4.466,6.16],[.851,4.466,6.216],
                     [.83,4.466,6.259],[.797,4.466,6.284],[.752,4.466,6.295],
                     [.583,4.466,6.295],[.532,4.441,6.295],[.51,4.37,6.295]],.016,Y)
    part('RoofEquipment',ONE)
    for x,z in [(-.854,-1.704),(-.854,-.904),(.854,-1.914),(-.854,.971),(.854,.004)]:
        insulator(X*x+Y*4.017+Z*z,.45)
    for sign,z in [(-1,.971),(1,-1.914)]:
        start=X*.854*sign+Y*4.466
        rod('Copper',start,start+Z*z,.016)
        lathe('Nickel',start+Z*z,Z*np.sign(z),[(.034,-.045),(.034,.03),(0,.03)],14)
    block('Deck',[.102,4.264,.041],[.416,.504,.423])
    block('Carmine',[.102,4.533,.041],[.451,.042,.448])
    block('Satin',[.102,4.465,.041],[.465,.029,.453])
    insulator(X*(-.112)+Y*4.406+Z*.041,.512,-X)
    rod('Copper',X*(-.624)+Y*4.406+Z*.041,X*(-.854)+Y*4.466+Z*.041,.026)
    rod('Copper',X*.323+Y*4.412+Z*.041,X*.854+Y*4.466+Z*.041,.026)


def underframe():
    part('Skirt')
    panel('Pilot',box(0,.677,1.184,1.254),face,fn,back=True)
    ys=levels(.677,1.254)
    def section(y):
        return np.array([[width(y),y,np.interp(y,[.677,1.254],[9.655,9.154])],
                         [width(y),y,edge(y)]])
    flank=np.array([section(y) for y in ys])
    ns=unit(np.cross(np.gradient(flank,axis=1),np.gradient(flank,axis=0)))
    grid('Pilot',flank,normals=-ns)
    grid('Pilot',flank-.026*X,normals=ns)
    grid('Pilot',[flank[:,0],flank[:,0]*[0,1,1]],-Z)
    y=.677
    outline=np.vstack([face(np.column_stack([lin(0,1.184,9),[y]*9])),shoulder(y)[1:],
                       section(y)[0],[0,y,9.655]])
    patch('Pilot',Polygon(outline[:,[0,2]]),lambda uv,d:X*uv[...,0,None]+Y*y+Z*uv[...,1,None],-Y)
    # Folded, 19 mm pilot sheet. A swept-back leading edge curves into
    # two short returns. Leave the hollow space behind the blade open.
    angle=lin(0,PI/2,14)[:,None]
    def blade(y):
        t=(y-.194)/.483
        w=1.155+.276*t
        tip=10.61-.317*t
        return np.vstack([Y*y+Z*tip,X*(w-.316+.316*np.sin(angle))+Y*y+Z*(tip-.316+.316*np.cos(angle)),
                          X*w+Y*y+Z*(9.936-.282*t)])
    rows=np.array([blade(y) for y in (.194,.235,.652,.677)])
    normals=unit(np.cross(np.gradient(rows,axis=1),np.gradient(rows,axis=0)))
    normals[:,0]=normals[:,1]=unit(Z+.656*Y)
    inner=rows-.019*normals
    grid('Pilot',rows,normals=normals)
    grid('Pilot',inner,normals=-normals)
    for j,s in [(0,-1),(-1,1)]:
        grid('Iron',[rows[j],inner[j]],s*Y)
    grid('Iron',[rows[:,-1],inner[:,-1]],-Z)
    sweep('Iron',rows[0],.017,Y)
    for x in [.41,.935]:
        rod('Iron',X*x+Y*.662+Z*9.897,X*x+Y*.298+Z*10.512,.027)
    c=X*.847+Y*1.037+Z*10.525
    lathe('Satin',c,Z,[(.099,-.136),(.099,0),(.08,.015),(0,.015)],24)
    lathe('Red',c,Z,[(.082,0),(.082,.024),(.071,.036),(0,.036)],24)
    rod('Iron',c+Z*.034,c+Z*.059,.033,16)
    v=lin(0,PI/2,7)[:,None]
    lower=c+Z*.062-Y*.211
    path=np.vstack([c-X*.088+Z*.062,lower-X*(.059+.029*np.cos(v))+Y*.029*(1-np.sin(v)),
                    lower+X*(.059+.029*np.sin(v))+Y*.029*(1-np.cos(v)),c+X*.088+Z*.062])
    sweep('Satin',path,.009,Z)
    part('Chassis',ENDS)
    block('Iron',[0,1.282,4.59],[3.044,.056,9.18])
    block('Iron',[0,.888,.908],[1.324,.795,1.817])
    for i in range(3):
        for x in [-1,1]:
            a=X*x*1.08+Y*.849+Z*(-.72+i*.733)
            rod('Pilot',a-Z*.355,a+Z*.355,.312,24)
            for dz in [-.29,.29]:
                rod('Iron',a+Z*(dz-.026),a+Z*(dz+.026),.331,24)
            block('Iron',a+Y*.362,[.523,.109,.684])
    # GROUP01 coupler tip is at 11.1965. Extend the fixed supply pipe to
    # the 11.05 m hose pivot without translating its centre connection.
    m.drawbox()
    m.knuckle()
    m.train_pipe()
    m.wheel_dish()
    for (name,mat),triangles in m.batches.items():
        if name not in ['Knuckle','TrainPipe','Drawbox']: continue
        for a in triangles:
            z=a[:,:,2]
            if name=='Knuckle':
                z+=.0505
                z[z<10.35]-=.33
            elif name=='TrainPipe':
                z+=np.sign(z)*np.clip((abs(z)-10.3)/.5,0,1)*.25
            else:
                z+=np.sign(z)*.051


def cab_interior():
    part('CabInterior',ENDS)
    block('Lining',[0,1.582,9.166],[2.964,.071,2.518])
    block('Lining',[0,2.594,8.00],[2.978,2.044,.053])
    block('Lining',[0,3.599,8.884],[2.967,.033,1.826])
    block('Iron',[0,2.535,8.037],[.735,1.854,.025])
    block('Lining',[0,2.529,8.061],[.69,1.812,.023])
    block('GlassFrame',[0,2.864,8.079],[.412,.477,.012])
    block('Panel',[0,2.052,10.077],[2.889,.867,.635])
    block('Desk',[0,2.472,9.973],[2.883,.124,.804])
    block('Panel',[0,2.628,10.182],[2.806,.207,.317])
    block('Lining',[0,3.558,8.717],[.846,.046,.206])
    block('Diffuser',[0,3.526,8.717],[.737,.02,.168])
    # An enclosed machinery room keeps cab light off the intake ducts.
    block('Well',[0,2.435,3.946],[1.615,2.21,7.89])
    m.copies=ALL
    # Form the inner A-post around the end of the windscreen lining.
    # Its flanges overlap both liner edges but stay clear of the pane.
    y=levels(2.535,3.595)
    pillar=np.column_stack([np.full_like(y,1.19),y])
    sweep('Lining',face(pillar,-.046),.022,X,14)
    for x in [.315,.966]:
        block('Seal',[x,2.637,10.017],[.341,.166,.03])
        block('Screen',[x,2.637,9.998],[.31,.137,.018])
        for i in range(6):
            block('Satin',[x-.135+.054*i,2.577,9.982],[.022,.009,.012])
    for x in [.553,.715,1.211]:
        c=Y*2.634+X*x+Z*10.04
        rod('Iron',c,c-Z*.062,.07,24)
        rod('Dial',c-Z*.061,c-Z*.068,.057,24)
        rod('Iron',c-Z*.07,c-Z*.07+X*.027+Y*.035,.004)
    for x in lin(.421,.771,7):
        block('Seal',[x,2.537,9.678],[.038,.028,.063])
        block('Ruby',[x,2.55,9.678],[.024,.023,.041])
    rod('Satin',X*1.039+Y*2.521+Z*9.657,X*1.039+Y*2.691+Z*9.721,.019)
    block('Seal',[1.039,2.694,9.72],[.142,.05,.048])
    rod('Iron',X*.863+Y*1.618+Z*9.171,X*.863+Y*2.007+Z*9.171,.067)
    block('Seat',[.863,2.041,9.171],[.53,.112,.491])
    block('Seat',[.863,2.34,8.949],[.501,.56,.115])
    block('Seat',[.863,2.681,8.912],[.309,.175,.135])
    for x in [.582,1.144]:
        block('Iron',[x,2.235,9.188],[.053,.063,.396])


def lettering():
    marks=m.strokes_from_svg('insignia.svg')
    marks.update(m.strokes_from_svg('insignia_0076.svg'))
    def label(key,x,y,w,h,mat,mapper=side,sign=-1):
        art=marks[key]
        a,b,c,d=art.bounds
        shape=transform(art,lambda u:(u-[(a+c)/2,(b+d)/2])*[sign*w/(c-a),-h/(d-b)]+[x,y])
        if mapper is side:
            patch(mat,shape,mapper,sn,.003)
        else:
            panel(mat,shape,mapper,fn,.003)
    part('Enamel',ENDS)
    label('emblem',0,2.388,.335,.321,'White',face,1)
    label('front76',0,1.465,.86,.168,'White',face,1)
    label('depot',0,1.812,.759,.149,'White')
    block('Nickel',[1.533,1.477,.194],[.016,.165,.504])
    block('Cast',[1.543,1.477,.194],[.006,.144,.481])
    for z in [-.018,.403]:
        for y in [1.422,1.531]:
            rod('Satin',X*1.546+Y*y+Z*z,X*1.552+Y*y+Z*z,.007,8)
    for sx,sz in ALL:
        m.copies=[(sx,sz)]
        label('side76',9.327,2.412,.814,.161,'Carmine',sign=-sx*sz)
        label('end1' if sz<0 else 'end2',9.306,2.166,.073 if sz<0 else .093,.117,'Carmine',sign=-sx*sz)


if __name__=='__main__':
    sides()
    front()
    corners_and_hood()
    roof()
    equipment()
    underframe()
    cab_interior()
    lettering()
    m.export()
