"""Offline CRH1_1..8 conversion. Run crh1_head_refinement.gd -- --art <dir> first.
Requires numpy, Pillow, simisa. Use crh1_head_refinement.gd -- <dir> --fleet for near-only updates.
Coordinates during construction: metres above rail, cab at +Z. Output: -Z forward.
"""
from pathlib import Path
from collections import defaultdict
from functools import lru_cache
import sys, json, math
import numpy as np
import msts2glb as m

WHITE = 'edf1f1'
NAVY = '0e3b85'
RUBBER = '19242b'
ALLOY = '849199'
FRAME = '40484b'
BAND = '101b25'
GLASS = 'Glass'
LAMPGLASS = 'LampGlass'
FRONTMARK = 'CRH2FrontMark'
SIDEMARK = 'CRH2SideMark'
LINER = 'dadcd5'
LAMP = 'Ceiling'
FRONT = 'Windshield'
INSIGNIA_TEXTURES = {}


def prepare_insignia(dest):
    """The offline Godot pass renders the actual CRH2A SVG, not an ACE chart."""
    from PIL import Image
    for tag,size in [(FRONTMARK,(1952,348)),(SIDEMARK,(3072,1024))]:
        with Image.open(dest / (tag+'.png')) as source:
            assert source.size == size and source.mode == 'RGBA'
            INSIGNIA_TEXTURES[tag] = np.array(source)
    # The front and side use identical outlines, spacing and edge coverage.
    assert np.array_equal(INSIGNIA_TEXTURES[FRONTMARK][:,:,3],
                          INSIGNIA_TEXTURES[SIDEMARK][600:948,20:1972,3])


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-10)


def measurements(src, number):
    """Only scalar dimensions leave this function. No source vertices, UVs or pixels."""
    shape = m.msts_shape.load(str(src / f'CRH1_{number}.s'))
    parent = shape.lod_controls[0].distance_levels[0].distance_level_header.hierarchy

    @lru_cache(None)
    def world(i):
        mat = np.eye(4)
        mat[:, :3] = m.part_matrix(shape, i)
        return mat @ world(parent[i]) if parent[i] >= 0 else mat

    pivots = {mat.name.upper(): float(world(i)[3,2]) for i,mat in enumerate(shape.matrices)
              if mat.name.upper().startswith(('BOGIE','WHEELS','CIPING','DINGGAI'))}
    head = number in (1,8)
    chart = next(f for f in shape.images if f.lower() in ('crh1_1.ace','crh1_2.ace','crh1_3.ace'))
    alpha = m.msts_ace.load_ace(src / chart)[82 if head else 305,:,3]
    return pivots, *side_layout(alpha,number)


def side_layout(alpha,number):
    head = number in (1,8)
    runs = np.flatnonzero(np.diff(alpha < 250)).reshape(-1,2)
    sense = -1 if head or number in (3,7) else 1

    def coord(u):
        return (506.9-u)/37.02 if head else sense*(u-518.1)/36.75

    door = coord(378 if head else 654)
    windows = []
    for a,b in runs:
        center = coord((a+b)/2)
        if abs(center-door)<1 or center> (10.143 if head else 13.30) or center< -13.475:
            continue
        half = (b-a)/74 + .025
        windows.append((float(center-half),float(center+half),False))
    assert len(windows)==(10 if head else 11)
    return door, sorted(windows+[(door-.69,door+.69,True)])


class Model:
    def __init__(self, number):
        self.no = number
        self.groups = defaultdict(list)
        self.part = 'Shell'

    def add(self, material, data, part=None):
        self.groups[part or self.part,material].append(data)

    def grid(self, material, pts, toward, uv=None, smooth=True):
        # Quad grid, first two axes span the surface. Orient against a reference field.
        p = np.asarray(pts, float)
        a,b = np.gradient(p,axis=(0,1))
        n = unit(np.cross(a,b))
        n *= np.where(np.sum(n*toward,axis=-1,keepdims=True)<0,-1,1)
        if not smooth:
            n = np.broadcast_to(unit(np.asarray(toward)),p.shape)
        if uv is None:
            uv = np.zeros((*p.shape[:2],2))
        v = np.concatenate([p,n,uv],axis=-1)
        q = np.stack([v[:-1,:-1],v[:-1,1:],v[1:,1:],v[1:,:-1]],axis=2)
        self.add(material,q[:,:,[0,1,2,0,2,3]].reshape(-1,3,8))

    def box(self, material, center, size):
        for axis in range(3):
            for sign in [-1,1]:
                n = np.eye(3)[axis]*sign
                u,v = np.eye(3)[[(axis+1)%3,(axis+2)%3]]
                corners = np.array([[n-u-v,n+u-v],[n-u+v,n+u+v]])
                self.grid(material,center+corners*size*.5,n,smooth=False)

    def tube(self, material, a, b, r, steps):
        d = unit(np.subtract(b,a))
        u = unit(np.cross(d,np.eye(3)[np.argmin(abs(d))]))
        v = np.cross(d,u)
        t = np.linspace(0,2*np.pi,steps+1)[:,None]
        n = u*np.cos(t)+v*np.sin(t)
        self.grid(material,np.array([a,b])[:,None,:]+n*r,n,smooth=False)
        for p,f in [(a,-1),(b,1)]:
            points = np.array([[p,p+r*x,p+r*y] for x,y in zip(n,n[1:])])
            self.add(material,np.concatenate([points,np.broadcast_to(d*f,points.shape),np.zeros((*points.shape[:2],2))],axis=2))

    def triangles(self):
        for (part,mat),pieces in self.groups.items():
            tri = np.concatenate(pieces).astype('f')
            tri[:,:,[0,3]] *= -1 if self.no==8 else 1
            tri[:,:,[2,5]] *= 1 if self.no==8 else -1
            u = tri[:,1,:3]-tri[:,0,:3]
            v = tri[:,2,:3]-tri[:,0,:3]
            face = np.cross(u,v)
            ok = np.linalg.norm(face,axis=1)>1.e-8
            tri,face = tri[ok],unit(face[ok])
            if not len(tri): continue
            flip = np.sum(face*tri[:,:,3:6].mean(1),axis=1)<0
            tri[flip] = tri[flip,::-1]
            face[flip] *= -1
            n = unit(tri[:,:,3:6])
            tri[:,:,3:6] = np.where(np.sum(n*face[:,None,:],axis=2,keepdims=True)<.05,face[:,None,:],n)
            assert np.isfinite(tri).all()
            yield part,mat,tri

    def write(self,file):
        gb = m.GlbBuilder()
        materials = {}
        nodes = {}
        total = 0
        for part,mat,tri in self.triangles():
            if part not in nodes:
                nodes[part] = len(gb.meshes)
                gb.meshes.append(dict(name=part,primitives=[]))
                gb.nodes.append(dict(name=part,mesh=nodes[part]))
            if mat not in materials:
                materials[mat] = len(gb.materials)
                pbr = dict(metallicFactor=.25 if mat in (FRAME,ALLOY) else .04,roughnessFactor=.49)
                item = dict(name=mat,pbrMetallicRoughness=pbr)
                if mat in (GLASS,FRONT):
                    pbr.update(baseColorFactor=[.017,.039,.057,.66 if mat==GLASS else .78],roughnessFactor=.15)
                    item['alphaMode']='BLEND'
                elif mat==LAMPGLASS:
                    pbr.update(baseColorFactor=[.12,.17,.20,.24],roughnessFactor=.10,metallicFactor=.05)
                    item['alphaMode']='BLEND'
                elif mat in (FRONTMARK,SIDEMARK):
                    pbr.update(baseColorFactor=[1.,1.,1.,1.],roughnessFactor=.58,metallicFactor=.0)
                    item.update(alphaMode='MASK',alphaCutoff=.45)
                else:
                    color = 'fff4d6' if mat==LAMP else WHITE if mat==SLOTS else mat
                    pbr['baseColorFactor']=[(v/255.)**2.2 for v in bytes.fromhex(color)]+[1.]
                if mat in (FRONTMARK,SIDEMARK):
                    assert mat in INSIGNIA_TEXTURES
                    pbr['baseColorTexture']={'index':gb.texture(mat+'.png',INSIGNIA_TEXTURES[mat])}
                if mat==SLOTS:
                    # Flat perforations on the rounded lower access panels.
                    y,x = np.ogrid[:256,:320]
                    slit = (x>=13)&(x<307)&(y>=16)&(y<240)&(((y-16)%43)<10)
                    rgba = np.full((256,320,4),255,dtype=np.uint8)
                    rgba[slit,3] = 0
                    pbr['baseColorTexture'] = {'index':gb.texture('PilotSlots.png',rgba)}
                    item.update(alphaMode='MASK',alphaCutoff=.5)
                if mat in (WHITE,NAVY,BAND,SLOTS):
                    pbr.update(roughnessFactor=.39,metallicFactor=.11)
                if mat=='bdcbd1':
                    pbr.update(roughnessFactor=.19,metallicFactor=.78)
                if mat==ALLOY:
                    pbr.update(roughnessFactor=.36,metallicFactor=.68)
                if mat==LAMP:
                    item["emissiveFactor"]=[.19,.17,.135]
                gb.materials.append(item)
            total+=len(tri)
            data,idx = np.unique(tri.reshape(-1,8),axis=0,return_inverse=True)
            attrs={}
            for attr,arr in [('POSITION',data[:,:3]),('NORMAL',data[:,3:6]),('TEXCOORD_0',data[:,6:])]:
                bounds = [arr.min(0).tolist(),arr.max(0).tolist()] if attr=='POSITION' else None
                attrs[attr] = gb.accessor(gb.view(arr.tobytes(),34962),5126,len(arr),f'VEC{arr.shape[1]}',bounds)
            index=gb.accessor(gb.view(idx.astype('<u4').tobytes(),34963),5125,idx.size,'SCALAR')
            gb.meshes[nodes[part]]['primitives'].append(dict(attributes=attrs,indices=index,material=materials[mat]))
        file.parent.mkdir(parents=True,exist_ok=True)
        assert len(gb.images)==len(gb.textures)==int(SLOTS in materials)+int(FRONTMARK in materials)+int(SIDEMARK in materials)
        file.write_bytes(gb.finish(file.stem))
        return total


# Cross section from the unwarped end ring. The aperture chart is in
# longitudinal and vertical metres; the side leans inward above the belt.
PROFILE = np.array([[.238,1.37],[.46,1.44],[.68,1.50],[.90,1.55],[1.12,1.60],
                    [1.34,1.64],[1.55,1.665],[1.76,1.675],[2.185,1.675],
                    [2.43,1.672],[2.69,1.661],[2.95,1.639],[3.21,1.601],
                    [3.45,1.54],[3.66,1.46],[3.82,1.36],[3.94,1.22],
                    [4.01,1.05],[4.06,.85],[4.08,.63],[4.084,.20]])


def radius(y):
    return np.interp(y,*PROFILE.T)


def levels(a,b,level):
    return sorted({a,b,*(y for y in PROFILE[::[1,2,4][level],0] if a<y<b)})


def flank(model,side,z0,z1,y0,y1,mat,level,offset=0.,inside=False):
    if z1-z0<1.e-6 or y1-y0<1.e-6: return
    y,z = np.meshgrid(levels(y0,y1,level),[z0,z1],indexing='ij')
    x = (radius(y)+offset)*side
    n = np.stack([np.full_like(y,side), (radius(y-.04)-radius(y+.04))/.08, y*0],-1)
    model.grid(mat,np.stack([x,y,z],-1),-n if inside else n,smooth=False)


def aperture(model,side,a,b,low,high,level):
    # Sweep corresponding rounded rings. The outer ring reaches the rectangular
    # boundary, and each intermediate ring closes the gasket and its returns.
    z0,y0=(a+b)/2,(low+high)/2
    def ring(w,h,r,depth):
        arc=np.linspace(0,math.pi/2,[6,3,1][level]+1)
        v=[]
        for k in range(4):
            t=arc+k*math.pi/2
            z=z0+(w-r)*(1 if k in [0,3] else -1)+r*np.cos(t)
            y=y0+(h-r)*(1 if k<2 else -1)+r*np.sin(t)
            v.extend(np.stack([side*(radius(y)+depth),y,z],-1))
        return np.array(v+v[:1])
    w,h=(b-a)/2,(high-low)/2
    outer=ring(w,h,0,0)
    lip=ring(w-.025,h-.025,.087,.009)
    pane=ring(w-.052,h-.052,.069,-.019)
    inner=ring(w,h,0,-.065)
    n=np.array([side,0,0])
    for x,y,mat,normal in [(outer,lip,BAND,n),(lip,pane,RUBBER,n),(pane,inner,FRAME,-n)]:
        model.grid(mat,[x,y],normal)
    for f in [1,-1]:
        edge=pane+[f*side*.001,0,0]
        center=np.broadcast_to(np.array([side*(radius(y0)-.019+f*.001),y0,z0]),edge.shape)
        model.grid(GLASS,[edge,center],n*f,smooth=False)


def end_cap(model, level, z, end):
    # The shank and the two guide rods pass through a single open-bottom notch.
    # Close the two reveals and lintel once, not once per skin.
    half,top=.178,1.096
    inner=z-end*.08
    y=np.array(sorted({top,*levels(.94,4.084,level)}))
    r=radius(y)
    for plane,sign in [(z,end),(inner,-end)]:
        edge=np.stack([r,y,np.full_like(y,plane)],1)
        jamb=edge.copy()
        jamb[:,0]=half
        for side in (-1,1):
            model.grid(WHITE,np.array([jamb,edge])*[side,1,1],[0,0,sign],smooth=False)
        above=jamb[y>=top]
        model.grid(WHITE,[above,above*[-1,1,1]],[0,0,sign],smooth=False)
    for side in (-1,1):
        x=side*half
        model.grid(FRAME,[[[x,h,d] for d in (z,inner)] for h in (.94,top)],[-side,0,0],smooth=False)
        model.grid(WHITE,[[[side*w,.94,d] for d in (z,inner)]
                          for w in (half,r[0])],[0,-1,0],smooth=False)
    model.grid(FRAME,[[[x,top,d] for d in (z,inner)] for x in (-half,half)],[0,-1,0],smooth=False)


def body(model,head,level,door,spaces):
    lo,hi=(-13.475,10.143) if head else (-13.30,13.30)
    # Interior rails and the floor stop inside the 80 mm end walls.
    # Previously their caps shared the visible end plane across its full width.
    start,stop=lo+.074, hi if head else hi-.074
    mid=(start+stop)/2
    for side in [-1,1]:
        def wall(a,b,bottom,top):
            for l,r,mat in [(.94,2.858,BAND),(2.858,3.061,BAND),(3.061,4.084,WHITE)]:
                if l==.94:
                    for y1,y2,color in [(.94,1.88,WHITE),(1.88,2.045,NAVY),(2.045,2.083,WHITE),(2.083,2.858,BAND)]:
                        flank(model,side,a,b,max(bottom,y1),min(top,y2),color,level)
                else: flank(model,side,a,b,max(bottom,l),min(top,r),mat,level)
            flank(model,side,a,b,bottom,top,LINER,level,-.065,True)
        cursor=lo
        for a,b,isdoor in spaces:
            assert cursor<a and b<hi
            wall(cursor,a,.94,4.084)
            if isdoor:
                wall(a,b,.94,1.25)
                wall(a,b,3.32,4.084)
                model.part='DoorL' if (side<0) != (model.no==8) else 'DoorR'
                for z0,z1 in [(a,a+.035),(b-.035,b)]:
                    flank(model,side,z0,z1,1.25,3.32,RUBBER,level)
                for y in [1.25,3.29]: flank(model,side,a+.035,b-.035,y,y+.03,RUBBER,level)
                a,b=a+.035,b-.035
                wall(a,b,1.28,2.10)
                wall(a,b,3.06,3.29)
                for x,y in [(a,door-.45),(door+.45,b)]:wall(x,y,2.10,3.06)
                aperture(model,side,door-.45,door+.45,2.10,3.06,level)
                if level<2:
                    model.box(ALLOY,[side*1.673,1.65,door+.54],[.044,.176,.034])
                    model.box(FRAME,[side*1.64,1.252,door],[.12,.054,1.36])
                model.part='Shell'
                b+=.035
            else:
                wall(a,b,.94,2.126)
                wall(a,b,2.957,4.084)
                aperture(model,side,a,b,2.126,2.957,level)
            cursor=b
        wall(cursor,hi,.94,4.084)
        # Door returns, threshold and inset destination display.
        for end in (-1,1):
            z = door+end*.69
            yy = np.array(levels(1.25,3.32,level))
            edge = np.stack([side*radius(yy), yy, yy*0+z],axis=1)
            model.grid(RUBBER,[edge,edge-[side*.065,0,0]],[0,0,-end],smooth=False)
        model.box(ALLOY,[side*1.535,1.245,door],[.20,.043,1.395])
        flank(model,side,door-.59,door+.59,3.345,3.575,RUBBER,level,.008)
        if level<2:
            side_text(model,side,door,3.46,.131,f'{model.no:02d}', 'f5bd66',.031)
        if head and level<2:
            # Window-top group: blue railway emblem is always towards the cab.
            side_insignia(model,side,-1.40,3.323,2.20,.39,(5,150,488,87))
            side_insignia(model,side,-.05,3.32,.37,.42,(465,5,82,93))
            side_text(model,side,9.25,1.552,.148,'CRH-010A',BAND)
            flank(model,side,hi-.022,hi,1.012,3.943,FRAME,level,.004)
        # Close both faces and the bottom return of the recessed skirt.
        # Actual bogie pockets: no opaque skirt across the axles.
        for a,b in [(lo,-12.17 if head else -12.08),(-7.60 if head else -7.20,7.08 if head else 7.20)]+([] if head else [(12.08,hi)]):
            flank(model,side,a,b,.238,.94,WHITE,level)
            flank(model,side,a,b,.238,.94,FRAME,level,-.052,True)
            model.box(FRAME,[side*1.342,.25,(a+b)/2],[.058,.024,b-a-.012])
            for edge,sign in ((a,-1),(b,1)):
                yy=np.asarray(levels(.238,.94,level))
                rim=np.stack([side*radius(yy),yy,yy*0+edge],axis=1)
                model.grid(WHITE,[rim,rim-[side*.052,0,0]],[0,0,sign],smooth=False)
            if level<2 and b-a>8:
                # Access hatches follow the actual sill curvature, not a box in front.
                for z in [-6.5,-5.1,-3.99,-2.41,-1.08,.45,1.88,2.55,4.12,5.18,6.58]:
                    flank(model,side,z-.008,z+.008,.242,.935,FRAME,level,.005)
                    if not level:
                        for dz in [-.074,.074]:
                            x=side*radius(.844)
                            model.tube(FRAME,[x,.844,z+dz],[x+side*.013,.844,z+dz],.021,7)
                flank(model,side,a,b,.923,.94,FRAME,level,.004)
                for z,w in [(-5.82,.43),(-3.2,.61),(1.17,.51),(4.68,.351)]:
                    flank(model,side,z-w,z+w,.348,.741,FRAME,level,.008)
                    for x in np.arange(z-w+.023,z+w,.067 if not level else .126):
                        flank(model,side,x,x+.024,.358,.732,ALLOY,level,.013)
        if level<2:
            model.box(ALLOY,[side*1.458,3.667,mid],[.026,.031,stop-start])
            model.box(LAMP,[side*.85,3.52,(lo+hi)/2],[.14,.024,hi-lo-.32])
        for z in np.arange(lo+1,hi-1,2.15):
            if abs(z-door)<1.25: continue
            if level==0: model.box(ALLOY,[side*1.36,3.12,z],[.315,.034,2.14])
    model.grid('ced5da',[[[x,4.084,z] for x in (-.20,.20)]
                         for z in (lo,hi)],[0,1,0],smooth=False)
    model.box(LINER,[0,3.60,mid],[2.9,.08,stop-start])
    model.box('726e67',[0,1.21,mid],[3.12,.116,stop-start])
    model.box(FRAME,[0,.60,-.24 if head else 0],[2.69,.69,14.44])
    for e in ([-1] if head else [-1,1]):
        z=hi if e>0 else lo
        end_cap(model,level,z,e)
        # One continuous bellows skin; no internal box caps on the end wall.
        count=[7,4,2][level]
        for i in range(count):
            d0,d1=z+e*i*.28/count,z+e*(i+1)*.28/count
            mat=RUBBER if i%2==0 else FRAME
            for sign in (-1,1):
                model.grid(mat,[[[sign*.76,h,d] for h in (1.12,3.52)]
                                for d in (d0,d1)],[sign,0,0],smooth=False)
                model.grid(mat,[[[x,2.32+sign*1.20,d] for x in (-.76,.76)]
                                for d in (d0,d1)],[0,sign,0],smooth=False)
        model.grid(RUBBER,[[[x,h,z+e*.28] for x in (-.76,.76)]
                           for h in (1.12,3.52)],[0,0,e],smooth=False)
    model.tube(FRAME,[-.47,.938,start],[.47,.938,stop if not head else 12.18],.037,[12,8,5][level])
    if head:
        model.box(FRAME,[0,1.065,11.24],[2.78,.218,2.201])
        model.box('726e67',[0,1.21,11.27],[2.81,.116,2.26])
    # Flush floor underside and cable/air trunk.
    for a,b in [(start+.05,-7.52),(7.07,stop if head else stop-.05)]:
        model.box(FRAME,[0,1.05,(a+b)/2],[3.121,.22,b-a])
    return door



# Single-line artwork in a 10 x 14 design grid. Stroke ribbons are projected
# to the curved surface, not rendered to a font or copied from the ACE files.
GLYPHS = {
    'A':'0,14 4,0 6,0 10,14;2,9 8,9',
    'C':'9,3 8,1 6,0 3,0 1,2 0,5 0,9 1,12 3,14 6,14 8,13 9,11',
    'R':'0,14 0,0 6,0 8,1 9,3 9,5 7,7 0,7;5,7 10,14',
    'H':'0,0 0,14;9,0 9,14;0,7 9,7',
    '-':'1,7 9,7',
    '0':'4,0 7,0 9,3 9,11 7,14 3,14 1,11 1,3 3,0 4,0',
    '1':'2,3 5,0 5,14;2,14 8,14',
    '2':'1,3 3,0 7,0 9,2 9,5 1,14 9,14',
    '3':'1,1 9,1 4,7 7,7 9,9 9,12 7,14 2,14 0,12',
    '4':'7,14 7,0 0,10 10,10',
    '5':'9,0 2,0 1,6 7,6 9,8 9,12 7,14 3,14 1,12',
    '6':'8,1 6,0 3,1 1,5 1,12 3,14 7,14 9,12 9,8 7,6 3,6 1,8',
    '7':'0,0 9,0 3,14',
    '8':'3,0 7,0 9,2 9,5 7,7 3,7 1,5 1,2 3,0;3,7 1,9 1,12 3,14 7,14 9,12 9,9 7,7',
}


def strokes(model,word,height,place,color,normal):
    pitch = height*.855
    for i,ch in enumerate(word):
        for curve in GLYPHS[ch].split(';'):
            pts=np.array([list(map(float,p.split(','))) for p in curve.split()])
            pts[:,0]-=4.5
            pts[:,1]=7-pts[:,1]
            pts[:,0]+=pts[:,1]*.12
            pts=pts*(height/14)+[(i-(len(word)-1)*.5)*pitch,0]
            for a,b in zip(pts,pts[1:]):
                u=unit(b-a)
                v=np.array([-u[1],u[0]])*height*.063
                ends=[a-u*height*.027,b+u*height*.027]
                model.grid(color,[[place(*(p+v)),place(*(p-v))] for p in ends],
                           normal,smooth=False)


def side_text(m,side,z,y,h,word,color,depth=.009):
    strokes(m,word,h,lambda u,v:[side*(radius(y+v)+depth),y+v,z+side*u],color,[side,0,0])


def front_insignia(m):
    # Keep the CRH2A artwork intact. Re-space only the front UV islands;
    # these are the three ink extents in the 1952 px name strip, not the
    # separate radicals. +X is on the left in a head-on view.
    glyphs = [(32,423),(765,1181),(1503,1915)]
    scale,gap = 1.45,.045
    pitch = 1.124*scale/1952
    left = (sum(b-a for a,b in glyphs)*pitch+2*gap)/2
    for a,b in glyphs:
        px,v = np.meshgrid(np.linspace(a-14,b+14,13),np.linspace(0,1,11))
        x,y = left-(px-a)*pitch, 2.153+(.5-v)*.243*scale
        p = np.stack([x,y,face_z(x,y)+.003],-1)
        m.grid(FRONTMARK,p,[0,.6,1],np.stack([px/1952,v],-1))
        left -= (b-a)*pitch+gap


def side_insignia(m,side,z,y,width,height,rect,read=True):
    # CRH2A form.py/markings: reverse the reading direction, not the wing.
    x0,y0,w,h = rect
    yy = np.asarray(levels(y-height/2,y+height/2,0))
    u,yy = np.meshgrid(np.linspace(0.,1.,9),yy)
    zz = z+(u-.5)*width
    p = np.stack([side*(radius(yy)+.003),yy,zz],-1)
    if read and side<0:
        u = 1.-u
    uv = np.stack([(x0+w*u)/768.,(y0+h*(.5+(y-yy)/height))/256.],-1)
    m.grid(SIDEMARK,p,[side,0,0],uv)


# Height above rail, forward station. Reference points are in metres.
# Keep the centre broad; the shoulders, not the entire face, turn back.
NOSE = np.array([
    [.689,13.188],[.72,13.339],[.765,13.418],[.82,13.458],[.94,13.473],
    [1.06,13.475],[1.25,13.452],[1.46,13.39],[1.66,13.307],
    [1.83,13.218],[2.45,12.847],[2.64,12.72],[3.54,12.062],
    [3.74,11.88],[3.90,11.681],[4.,11.434],[4.05,11.19],[4.08,10.76]])
MASK = '0e192c'
RETURN = '434950'
CHANNEL = '131921'
SLOTS = 'PilotSlots'


def nose_station(y):
    # Cubic Hermite interpolation with zero slope at the tip.
    h,z = NOSE.T
    sec = np.diff(z)/np.diff(h)
    a,b = sec[:-1],sec[1:]
    slopes = np.r_[sec[0],np.where(a*b>0, 2*a*b/(a+b), 0.),sec[-1]]
    i = np.clip(np.searchsorted(h,y)-1,0,len(h)-2)
    dy = h[i+1]-h[i]
    t = (y-h[i])/dy
    return (z[i]+(z[i+1]-z[i])*t*t*(3-2*t)
            +dy*t*(1-t)*((1-t)*slopes[i]-t*slopes[i+1]))


def mask_width(y):
    return np.minimum(np.interp(y,[.689,.83,1.21,1.66,2.45,3.54,4.08],
                               [.764,.80,.809,.853,.953,1.067,1.098]),radius(y)*.937)


def face_z(x,y):
    return nose_station(y)-.027*x*x


def nose_grid(lod):
    # 0..1 spans half the mask, 1..2 the tangent cheek, >2 the straight
    # return to the saloon. Fixed stations delimit the openings and the cuts.
    mask = np.r_[np.linspace(0,.244,[5,3,2][lod]),
                 np.linspace(.244,.707,[6,4,2][lod])[1:],.721,.939,.969,.982,.993]
    shoulder = np.unique(np.r_[.004,.204,.478,.505,.809,.815,1.,
                              np.linspace(.06,.77,[11,5,2][lod]),[.88,.94][:2-lod]])
    u = np.r_[mask,1+shoulder,2.1,2.2,2.3,2.4,2.5]
    ys = [.689,.72,.765,.777,.789,.82,.94,1.,1.255,1.46,1.653,1.665,
          1.818,1.831,1.848,1.86,1.88,2.045,2.425,2.438,2.465,2.59,
          2.612,2.646,2.658,2.73,3.431,3.49,3.54,3.555,3.596,3.69,
          3.704,3.824,3.838,3.90,3.94,4.,4.01,4.05,4.08]
    ys += levels(.94,4.084,lod)[:-1]
    if lod<2:
        ys += [.737,.855,1.125,1.34,1.565,1.747,2.2,2.635,2.681,3.466,3.526,3.77,3.97,4.034]
    if lod==0:
        ys += [.703,.753,.806,.90,1.06,1.19,1.385,1.615,2.32,2.52,2.625,
               2.67,2.86,3.08,3.27,3.45,3.51,3.55,3.65,3.87,3.923,4.066]
    ys = np.unique(ys)
    t = np.clip(u-1,0,1)
    # The lamp sill joint sweeps down onto the sides, above the coupler lid.
    drop = .105*np.minimum(t/.815,1)**1.9*np.clip((1-t)/.185,0,1)
    y = ys[:,None]-np.interp(ys,[.689,1.255,1.818,1.831,2.425],[0,0,1,1,0])[:,None]*drop
    # Terminate the belt in the skin instead of floating a ribbon over it.
    taper = np.clip((2-u)/.495,0,1)
    belt = u>=1.505
    y[np.ix_(ys==1.88,belt)] = 1.88-.029*taper[belt]**2.3
    y[np.ix_(ys==2.045,belt)] = 2.045-.1935*taper[belt]**1.9
    assert (np.diff(y,axis=0)>0).all()
    r = radius(y) - np.interp(y,[.689,.72,.765,.82,.94],[.122,.065,.028,.010,0])
    w = mask_width(y)
    z0 = face_z(w,y)
    join = 10.143
    zs = join + np.minimum(1.26,(z0-join)*.855) + np.interp(y,[.689,.82,.94],[.205,.07,0])
    h = (r-w)*.66
    s = 1-t
    x = w*s**3+3*(w+h)*t*s*s+r*t*t*(3-2*t)
    z = z0*s**3+3*(z0-.054*w*h)*t*s*s+3*(zs+.56*(z0-zs))*s*t*t+zs*t**3
    x = np.where(u<=1,w*u,x)
    z = np.where(u<=1,face_z(x,y),z)
    # The side light and windshield retain their original glass material.
    def inset(lo,hi,rad):
        dy = np.clip(np.maximum(lo+rad-ys,ys-hi+rad),0,rad)
        return rad-np.sqrt(np.maximum(rad**2-dy**2,0))
    outer = inset(2.612,3.555,.118)
    inner = inset(2.658,3.49,.072)
    z[:,-5:] = join+(zs[:,-1:]-join)*np.stack([1.025-outer,.978-inner,.446+inner,.399+outer,ys*0],1)/1.26
    pts = np.stack([x,y,z],-1)
    # Arc-length derivatives prevent pinching at the narrow panel edges.
    tangent = np.array([np.gradient(row,np.r_[0.,np.cumsum(np.linalg.norm(np.diff(row,axis=0),axis=1))],axis=0)
                        for row in pts])
    tangent[:,0] = [1,0,0]
    normals = unit(np.cross(tangent,np.gradient(pts,y[:,0],axis=0)))
    normals[:,-1] = unit(np.stack([ys*0+1,(radius(ys-.04)-radius(ys+.04))/.08,ys*0],1))
    return u,ys,pts,normals


def cab_panels(m,lod):
    u,ys,pts,normals = nose_grid(lod)
    a,b = np.meshgrid((u[1:]+u[:-1])*.5,(ys[1:]+ys[:-1])*.5)
    skin = np.full(a.shape,WHITE,dtype=object)
    skin[(a<1)&(b>1.665)&(b<4.01)] = MASK
    skin[(a<.969)&(b>2.59)&(b<3.596)] = RUBBER
    skin[(a<.939)&(b>2.646)&(b<3.54)] = FRONT
    skin[(a>2.1)&(a<2.4)&(b>2.612)&(b<3.555)] = RUBBER
    skin[(a>2.2)&(a<2.3)&(b>2.658)&(b<3.49)] = FRONT
    skin[(a>1.505)&(b>1.88)&(b<2.045)] = NAVY
    # Cut through the outer skin. The sill, wraparound ends, bottom lip,
    # coupler door top and its two vertical edges meet at open T-junctions.
    cuts = ((a<1.815)&(b>.777)&(b<.789) |
            (a<1.815)&(b>1.818)&(b<1.831) |
            (a>1.809)&(a<1.815)&(b>.777)&(b<1.831) |
            (a<1.004)&(b>1.653)&(b<1.665) |
            (a>.993)&(a<1.004)&(b>.777)&(b<1.665))
    side_trim = (a>.707)&(a<.982)&(b>1.848)&(b<2.438)
    top_trim = (a<.244)&(b>3.69)&(b<3.838)
    skin[side_trim|top_trim] = '657179'
    bays = ((a>.721)&(a<.969)&(b>1.86)&(b<2.425)) | ((a<.244)&(b>3.704)&(b<3.824))
    vents = (a>1.204)&(a<1.478)&(b>1.)&(b<1.255)
    assert not np.any(cuts&(bays|vents))
    depth = np.where(cuts,.043,np.where(bays,.094,np.where(vents,.055,0.)))
    uv = np.stack(np.meshgrid((u-1.204)/.274,(1.255-ys)/.255),-1)
    wheel_open = (a>2)&(b<.94)
    for sign in (-1,1):
        mirror = [sign,1,1]
        p,n = pts*mirror,normals*mirror
        for i,j in zip(*np.where(~wheel_open)):
            k = np.s_[i:i+2,j:j+2]
            q,ns = p[k],n[k]
            d = depth[i,j]
            if not d:
                mat = skin[i,j]
                m.grid(mat,q,ns,smooth=False)
                if mat==FRONT:
                    m.grid(mat,q-.004*ns,-ns,smooth=False)
                continue
            if bays[i,j]:
                # Use the opening's vertices and smooth normal field, including
                # the top row of lamps. No seams or steps between reflectors.
                m.grid(LAMPGLASS,q,ns,smooth=False)
            if vents[i,j]:
                m.grid(SLOTS,q,ns,uv[k],smooth=False)
            # No outer quad at the cut. Fold both edges into the car and
            # install the backing 43 mm behind the true gap, along the normal.
            floor = q-d*ns
            m.grid(CHANNEL if cuts[i,j] else '202831',floor,ns,smooth=False)
            for axis,step in [(0,-1),(0,1),(1,-1),(1,1)]:
                ii,jj = (i+step,j) if axis==0 else (i,j+step)
                if jj<0 or depth[ii,jj]==d: continue
                edge = q.take(int(step>0),axis=axis)
                inner = floor.take(int(step>0),axis=axis)
                inward = q.mean((0,1))-edge.mean(0)
                m.grid(RETURN if cuts[i,j] else RUBBER,[edge,inner],inward)
        cap = p[-1]
        roof = cap*[.2/radius(4.08),0,0]+[0,4.084,10.143]
        m.grid(WHITE,[cap,roof],[0,1,0],smooth=False)
        sill = p[0,u<=2]
        m.grid(FRAME,[sill,sill*[1,1,0]+[0,0,sill[-1,2]]],[0,-1,0],smooth=False)
        end = p[ys<=.94,u.tolist().index(2.)]
        m.grid(FRAME,[end,end*[0,1,1]],[0,0,-1])
        rail = p[ys==.94][0,u>=2]
        m.grid(FRAME,[rail,rail*[0,1,1]],[0,-1,0],smooth=False)


def cab_optics(m,lod):
    # Each physical opening accepts a recessed set of optics. The upper
    # red marker and both white reflectors sit in the same narrow housing.
    angles = np.linspace(0,math.tau,[24,14,8][lod]+1)[:,None]
    for y in [1.972,2.127,2.29,3.761]:
        top = y>3
        scale = .045 if top else (.073 if y==2.29 else .062)
        positions = [-.148,0,.148] if top else [-.845*mask_width(y),.845*mask_width(y)]
        for x in positions:
            c = np.array([x,y,face_z(x,y)])
            normal = unit(np.array([.054*x,(nose_station(y-.002)-nose_station(y+.002))/.004,1.]))
            across = unit(np.cross([0.,1.,0.],normal))
            radial = across*np.cos(angles)+np.cross(normal,across)*np.sin(angles)
            def ring(r,d):
                return c+scale*r*radial-normal*d
            m.grid(FRAME,[ring(1.04,.099),ring(1.04,.016)],radial,smooth=False)
            m.grid(ALLOY,[ring(1.04,.016),ring(.897,.014)],normal)
            if y==2.29:
                m.grid('ac2032',[ring(.897,.014),ring(.71,.011),ring(0.,.010)],normal)
            else:
                bowl = [ring(.897,.014),ring(.76,.028),ring(.46,.04),ring(.30,.043)]
                m.grid('bdcbd1',bowl,normal)
                m.grid('eee7ce',[ring(.30,.043),ring(.26,.032),ring(0.,.03)],normal)


def cab(m,lod):
    cab_panels(m,lod)
    cab_optics(m,lod)
    # Separate pilot with a swept-back shoulder and a flared bottom lip.
    skirt=[]
    for y,half,tip,rear in [(.245,1.273,13.18,12.10),(.31,1.258,13.157,12.035),
                            (.56,1.203,13.05,11.785),(.744,1.17,13.01,11.60)]:
        angle=np.linspace(-math.pi*.5,math.pi*.5,[37,21,11][lod])
        x=half*np.sin(angle)
        z=rear+(tip-rear)*np.maximum(0.,1-np.abs(x/half)**5)**.32
        skirt.append(np.stack([x,x*0+y,z],1))
    skirt=np.array(skirt)
    m.grid(WHITE,skirt,[0,0,1])
    back=skirt-[0,0,.073]
    m.grid(FRAME,back,[0,0,-1])
    for j in (0,-1):
        m.grid(WHITE,[skirt[:,j],back[:,j]],[1 if j else -1,0,0])
        m.grid(WHITE,[skirt[j],back[j]],[0,1 if j else -1,0])
    m.box('34444f',[0,1.92,11.60],[2.30,.20,.50])
    m.box(FRAME,[0,1.45,11.60],[1.59,.75,.31])
    m.box('52606a',[0,1.75,10.58],[.54,.16,.54])
    m.box('364654',[0,2.04,10.31],[.52,.76,.105])
    m.box('46545b',[0,2.41,10.16],[2.97,2.25,.052])
    m.box('49555c',[0,3.58,10.87],[2.26,.074,1.42])
    if lod<2:
        front_insignia(m)
        for side in [-1,1]:
            # Under the cab window, between its sill and the swept belt.
            side_insignia(m,side,10.595,2.336,.708,.293,(5,5,276,95))
            side_insignia(m,side,11.183,2.326,.404,.39,(290,5,158,126),read=False)
        # Only physical wiper links, blade and the release handle project.
        def wipe(x,y,d):
            return [x,y,face_z(x,y)+d]
        m.tube(RUBBER,wipe(0,2.474,.036),wipe(.671,3.146,.044),.015,8)
        m.tube(RUBBER,wipe(-.053,2.474,.036),wipe(.657,3.177,.044),.009,8)
        m.tube(RUBBER,wipe(.642,2.666,.026),wipe(.718,3.408,.027),.019,8)
        m.tube(FRAME,wipe(.67,3.15,.024),wipe(.67,3.15,.058),.028,10)
        m.tube(RUBBER,wipe(0,2.474,-.006),wipe(0,2.474,.065),.042,12)
        m.box(RUBBER,[0,.839,13.464],[.195,.048,.033])
        m.tube(FRAME,[0,.843,13.465],[0,.704,13.598],.016,9)


def _truck_side(m,side,z,axles):
    """Near side frame, measured in the bogie's own longitudinal coordinates."""
    casting,arm,cap,bright,rubber='66645f','777671','9a9791','b6b5af','303236'

    def point(x,y,dz):
        return np.array([side*x,y,z+dz])

    def boss(mat,x0,x1,y,dz,r,n=16):
        m.tube(mat,point(x0,y,dz),point(x1,y,dz),r,n)

    def web(mat,x0,x1,stations):
        # Closed extrusion, with the outline sampled at the curved shoulders.
        q=np.array([[[point(x,y,d) for y in (lo,hi)] for d,lo,hi in stations]
                    for x in (x0,x1)])
        for i,s in [(0,-1),(-1,1)]:
            m.grid(mat,q[i],[side*s,0,0],smooth=False)
            m.grid(mat,q[:,:,i],[0,s,0])
            m.grid(mat,q[:,i,:],[0,0,s],smooth=False)

    def wire(mat,path,axis,r,n=6):
        # One swept surface; both open ends are buried in the fittings.
        p=np.array(path)
        tangent=unit(np.gradient(p,axis=0))
        v=unit(np.cross(tangent,axis))
        u=np.cross(v,tangent)
        a=np.linspace(0,math.tau,n+1)[:,None]
        normals=u[:,None]*np.cos(a)+v[:,None]*np.sin(a)
        m.grid(mat,p[:,None]+r*normals,normals,smooth=False)

    # Low waist rising over the primary springs, then dropping to the brake hangers.
    half=[(.54,.353,.652),(.61,.353,.667),(.69,.353,.710),(.78,.353,.803),
          (.85,.353,.868),(.91,.353,.898),(.96,.365,.906),(1.01,.418,.908),
          (1.055,.570,.908),(1.11,.689,.908),(1.165,.751,.908),(1.24,.774,.908),
          (1.56,.774,.908),(1.65,.736,.826),(1.72,.690,.782),(1.91,.690,.782)]
    web(casting,.961,1.158,[(-d,lo,hi) for d,lo,hi in half[::-1]]+half)

    # The centre air spring bears on the waist and the underside of the floor.
    for y0,y1,r,mat in [(.637,.705,.271,arm),(.697,.902,.252,rubber),
                        (.732,.791,.262,'414345'),(.822,.883,.262,'414345'),
                        (.897,.952,.266,arm)]:
        m.tube(mat,point(1.005,y0,0),point(1.005,y1,0),r,20)

    # Single shallow damper across the cheek. The cylinder, gland and exposed
    # rod follow one axis; the two eyes sit on separate mounting ears.
    a,b=point(1.337,.544,-.522),point(1.337,.630,.314)
    for t0,t1,r,mat in [(.03,.46,.039,bright),(.33,.90,.066,cap),
                         (.31,.36,.073,arm),(.87,.92,.070,arm),(.9,.98,.034,bright)]:
        m.tube(mat,a+(b-a)*t0,a+(b-a)*t1,r,14)
    for dz,y in [(-.522,.544),(.314,.630)]:
        m.box(casting,point(1.223,y,dz),[.155,.180,.125])
        boss(arm,1.294,1.390,y,dz,.068)
        boss(bright,1.385,1.403,y,dz,.026,6)

    for w in axles:
        d=w-z
        s=np.sign(d)
        # Each radius arm pivots inboard of its axle. Its bearings do not
        # rotate with the wheel; only the tread and brake disc do.
        pivot=d-s*.438
        web(arm,1.139,1.234,sorted([(pivot,.384,.531),(d-s*.20,.358,.555),
                                   (d,.328,.580),(d+s*.17,.363,.533)]))
        boss(casting,1.145,1.260,.4575,pivot,.109)
        boss(cap,1.252,1.277,.4575,pivot,.084)
        boss('494c4d',1.271,1.292,.4575,pivot,.038)
        boss(casting,.954,1.203,.4575,d,.167,20)
        boss(arm,1.197,1.255,.4575,d,.154,20)
        boss('4d5052',1.251,1.269,.4575,d,.136,20)
        boss(cap,1.266,1.305,.4575,d,.130,20)
        boss(bright,1.299,1.321,.4575,d,.084)
        for i in range(6):
            angle=i*math.pi/3
            boss('56534e',1.301,1.323,.4575+.108*math.cos(angle),d+.108*math.sin(angle),.016,6)

        for y in (.611,.769):
            m.tube(arm,point(1.105,y-.020,d),point(1.105,y+.020,d),.143,14)
        angles=np.linspace(0,math.tau*3,34)
        coil=[point(1.105+.111*math.cos(t),y,d+.111*math.sin(t))
              for t,y in zip(angles,np.linspace(.616,.765,len(angles)))]
        wire('404244',coil,[0,1,0],.021)
        # Vertical axle damper outboard of the coil.
        for y0,y1,r,mat in [(.424,.804,.020,bright),(.502,.739,.042,arm)]:
            m.tube(mat,point(1.245,y0,d+s*.183),point(1.245,y1,d+s*.183),r,10)
        for y in (.443,.795):
            boss(cap,1.125,1.286,y,d+s*.183,.044,10)

        # End brake, shoe bracket and the return hose swept around the actuator.
        end=d+s*.522
        m.box('474947',point(1.046,.517,end),[.192,.313,.165])
        m.box(arm,point(1.048,.682,end),[.233,.088,.232])
        m.box(casting,point(1.040,.366,d+s*.390),[.163,.071,.341])
        m.box(rubber,point(.971,.458,d+s*.391),[.121,.197,.065])
        boss(cap,1.136,1.197,.582,end,.068,12)
        path=[point(1.174,.687,d+s*.475),point(1.174,.687,d+s*.583)]
        for t in np.linspace(0,math.pi,11):
            path.append(point(1.174,.522+.165*math.cos(t),d+s*(.603+.119*math.sin(t))))
        path += [point(1.174,.357,d+s*.438),point(1.174,.369,d+s*.327)]
        wire('858784',path,[1,0,0],.016)
        for y,h in [(.685,.485),(.366,.34)]:
            boss(arm,1.103,1.199,y,d+s*h,.031,8)


def truck(m,piv,k,lod):
    prefix=f'BOGIE{k}'
    z=piv[prefix]
    dark='333a40'
    steel='525b61'
    rim='92999d'
    steps=[20,12,7][lod]
    m.part=prefix
    for side in (-1,1):
        if lod==0:
            _truck_side(m,side,z,[piv[f'WHEELS{k}{j}'] for j in (1,2)])
            continue
        m.box(dark,[side*1.034,.73,z],[.244,.214,3.72])
        if lod<2:
            for end in (-1,1):
                m.tube(steel,[side*.942,.765,z+end*.45],[side*1.172,.548,z+end*1.34],.095,steps)
                m.tube(dark,[side*1.022,.781,z+.62*end],[side*1.022,1.059,z+.62*end],.195,steps)
                for y in [.795,.902,1.026]:
                    m.tube(steel,[side*1.022,y,z+.62*end],[side*1.022,y+.028,z+.62*end],.209,steps)
                m.tube(steel,[side*1.219,.612,z+.032*end],[side*1.219,.901,z+.972*end],.044,steps)
    for end in (-1,1):
        if lod==0:
            m.box(dark,[0,.516,z+.400*end],[2.00,.189,.235])
            m.box(steel,[0,.733,z+1.825*end],[2.00,.076,.134])
        else:
            m.box(dark,[0,.716,z+.624*end],[1.98,.175,.235])
    for j in [1,2]:
        key=f'WHEELS{k}{j}'
        w=piv[key]
        m.part=key
        m.tube(steel,[-1.17,.4575,w],[1.17,.4575,w],.088,steps)
        for sign in [-1,1]:
            def lathe(color,x1,x2,r):
                m.tube(color,[sign*x1,.4575,w],[sign*x2,.4575,w],r,steps*2)
            lathe('44494d',.709,.852,.4575)
            lathe(rim,.699,.727,.483)
            if lod<2:
                lathe('282d31',.853,.873,.392)
                lathe(steel,.875,.904,.253)
                lathe('747b7d',.905,.93,.155)
                if not lod:
                    for a in np.arange(0,2*math.pi,.7854):
                        o=[0,.198*math.sin(a),.198*math.cos(a)]
                        m.tube(rim,np.add([sign*.901,.4575,w],o),np.add([sign*.919,.4575,w],o),.019,7)
        m.part=prefix
        if lod==0: continue
        for side in [-1,1]:
            m.box(steel,[side*1.104,.47,w],[.317,.297,.346])
            m.tube(dark,[side*1.252,.4575,w],[side*1.326,.4575,w],.135,steps)
            if lod<2:
                m.tube(steel,[side*1.326,.4575,w],[side*1.342,.4575,w],.086,steps)
                for sense in [-1,1]:
                    x=side*1.134
                    for y in np.linspace(.56,.778,6 if not lod else 3):
                        m.tube(dark,[x,y,w+sense*.267],[x,y+.032,w+sense*.267],.088,steps//2+2)
                m.tube('666e75',[side*1.24,.491,w],[side*1.24,.849,w+.382],.044,steps)
                m.box(dark,[side*1.14,.383,w],[.232,.07,.496])


def cabin(m,head,lod,door):
    m.part='Cabin'
    for z in np.arange(-12.46,9.96 if head else 12.53,1.015 if lod<2 else 2.03):
        if abs(z-door)<1.14:continue
        for side in [-1,1]:
            for x in ([.705,1.218] if lod==0 else [.962]):
                w=.495 if lod==0 else 1.01
                x*=side
                m.box('365769',[x,1.977,z],[w,.764,.108])
                if lod<2:
                    m.box('426379',[x,1.67,z+.204],[w,.104,.48])
                    m.box('dae2df',[x,2.307,z+.005],[w*.84,.176,.136])
                if not lod:
                    m.box('646e73',[x,1.466,z+.203],[.177,.345,.202])
                    m.box('2a3940',[x+side*.215,1.85,z+.182],[.042,.058,.44])


def roof_and_ends(m,piv,head,lod):
    m.part='Roof'
    z=piv['DINGGAI']
    m.box('abb7bf',[0,4.082,z],[1.86,.21,3.12])
    # Transverse curved enclosure. Fan mouths sit in cut-outs in the top sheet.
    for side in [-1,1]:
        xs=np.linspace(.686,1.18,[9,5,3][lod])*side
        ys=4.305-.326*(abs(xs)-.686)-.52*(abs(xs)-.686)**2
        arc=np.stack([xs,ys,xs*0+z],1)
        m.grid('b0bbc2',[arc-[0,0,1.61],arc+[0,0,1.61]],[side,.98,0])
        for end in [-1,1]:
            edge=arc+[0,0,end*1.61]
            m.grid('93a2ad',[edge,edge*[1,0,1]+[0,3.988,0]],[0,0,end],smooth=False)
    m.box('b0bbc2',[0,4.237,z],[1.374,.136,.64])
    for side in [-1,1]:
        m.box('b0bbc2',[0,4.212,z+1.498*side],[1.374,.186,.224])
        m.box('b0bbc2',[.604*side,4.212,z],[.166,.186,2.78])
        r=z+.853*side
        m.box(FRAME,[0,4.182,r],[1.046,.048,1.068])
        m.tube(RUBBER,[0,4.205,r],[0,4.223,r],.488,28)
        if lod<2:
            for j in range(7):
                a=j*math.tau/7
                c=np.array([0,4.234,r])
                v=np.array([math.cos(a),0,math.sin(a)])
                u=np.array([-v[2],0,v[0]])
                m.grid(ALLOY,[[c+v*.056,c+v*.065+u*.057],[c+v*.402-u*.069,c+v*.423+u*.102]],[0,1,0],smooth=False)
            m.tube(ALLOY,[0,4.222,r],[0,4.263,r],.085,14)
            for x in np.linspace(-.50,.50,23 if not lod else 11):
                m.box('a6b0b5',[x,4.296,r],[.014,.016,1.063])
            for dz in np.linspace(-.49,.49,9 if not lod else 4):
                m.box('a6b0b5',[0,4.28,r+dz],[1.055,.012,.013])
    if 'CIPING' in piv:
        m.part='Collector'
        sense=np.sign(piv['CIPING'])
        for side in [-1,1]:
            for a in [9.54,10.61,12.52]:
                x=.61*side
                m.tube('593d2d',[x,4.07,sense*a],[x,4.373,sense*a],.072,10)
                if lod<2:
                    for y in np.linspace(4.117,4.325,5):
                        m.tube('875745',[x,y,sense*a],[x,y+.026,sense*a],.112,10)
            m.box(FRAME,[side*.59,4.39,sense*10.06],[.094,.092,1.34])
            m.tube('a43426',[side*.495,4.394,sense*10.42],[side*.185,4.606,sense*8.76],.046,10)
            m.tube('ad3729',[side*.185,4.606,sense*8.76],[side*.56,4.728,sense*10.66],.033,10)
            m.box(FRAME,[0,4.796,sense*(10.66+side*.154)],[2.05,.041,.061])
            m.tube(ALLOY,[side*.93,4.78,sense*10.66],[side*1.266,4.60,sense*10.66],.031,9)
            m.tube(FRAME,[side*.56,4.71,sense*10.66],[side*.56,4.782,sense*10.66],.043,9)
        m.tube(ALLOY,[-.67,4.43,sense*10.52],[.67,4.43,sense*10.52],.079,10)
        m.tube('754631',[.61,4.38,sense*10.61],[.61,4.38,sense*12.52],.021,8)
    couplings(m,head)


def couplings(m,head):
    m.part='Couplings'
    for e in ([-1] if head else [-1,1]):
        a=13.475 if head else 13.30
        m.box(FRAME,[0,.985,e*(a+.171)],[.224,.162,.614])
        m.box('31383d',[0,.985,e*(a+.452)],[.392,.252,.164])
        for k in [-1,1]:
            m.tube(FRAME,[k*.098,.94,e*(a-.136)],[k*.098,.94,e*(a+.52)],.057,10)


def rebuild(n,piv,door,spaces,lod):
    m=Model(n)
    head=n in (1,8)
    body(m,head,lod,door,spaces)
    if head: cab(m,lod)
    cabin(m,head,lod,door)
    roof_and_ends(m,piv,head,lod)
    for k in [1,2]:truck(m,piv,k,lod)
    return m


def build_near(n,piv,door,spaces,dest):
    head=n in (1,8)
    model=Model(n)
    body(model,head,0,door,spaces)
    if head: cab(model,0)
    couplings(model,head)
    for k in (1,2): truck(model,piv,k,0)
    model.groups={key:value for key,value in model.groups.items() if key[0] not in ('DoorL','DoorR')}
    print('CRH1 near',n,model.write(dest/f'CRH1_{n}_LOD0.glb'),flush=True)


def build(src,dest,all_lods=False):
    prepare_insignia(dest)
    report=[]
    for n in range(1,9):
        piv,door,spaces=measurements(src,n)
        if not all_lods:
            build_near(n,piv,door,spaces,dest)
            continue
        row={'car':n,'length':27.3 if n in (1,8) else 26.9,'powered':n in (1,2,5,7,8),
             'pivots':{key:value*(1 if n==8 else -1) for key,value in piv.items()
                       if key.startswith(('BOGIE','WHEELS'))},'triangles':[]}
        for lod in range(3):
            model=rebuild(n,piv,door,spaces,lod)
            file=dest/('重建模型' if not lod else '远近细节')/f'CRH1_{n}_LOD{lod}.glb'
            row['triangles'].append(model.write(file))
        high,medium,low=row['triangles']
        assert high>medium>low>0
        print('CRH1',n,row['triangles'],flush=True)
        report.append(row)
    if all_lods:
        (dest/'cars.json').write_text(json.dumps(report,indent=2),encoding='utf8')


def build_heads(chart,dest):
    """Rebuild only the cab shells from a decoded CRH1_1 side chart."""
    from PIL import Image
    prepare_insignia(dest)
    with Image.open(chart) as img:
        assert img.mode=='RGBA' and img.width==1024
        alpha=np.array(img)[82,:,3]
    door,spaces=side_layout(alpha,1)
    for n in (1,8):
        model=Model(n)
        body(model,True,0,door,spaces)
        cab(model,0)
        model.groups={key:value for key,value in model.groups.items() if key[0]=='Shell'}
        print('CRH1 Shell',n,model.write(dest/f'CRH1_{n}_LOD0.glb'))


if __name__=='__main__':
    if sys.argv[1:2]==['--heads-only']:
        build_heads(Path(sys.argv[2]),Path(sys.argv[3]))
    else:
        build(Path(sys.argv[1]),Path(sys.argv[2]),'--all-lods' in sys.argv)
