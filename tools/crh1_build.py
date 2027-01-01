"""Offline CRH1_1..8 conversion. Run with the MSTS trainset folder and a desktop output folder.
Requires numpy, Pillow, simisa. Pass the output to tools/crh1_pack.gd for Godot scenes.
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
LINER = 'dadcd5'
LAMP = 'Ceiling'
FRONT = 'Windshield'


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
    return pivots, door, sorted(windows+[(door-.69,door+.69,True)])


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
                else:
                    color = 'fff4d6' if mat==LAMP else mat
                    pbr['baseColorFactor']=[(v/255.)**2.2 for v in bytes.fromhex(color)]+[1.]
                if mat in (WHITE,NAVY,BAND):
                    pbr.update(roughnessFactor=.39,metallicFactor=.11)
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
        assert not gb.images and not gb.textures
        file.write_bytes(gb.finish(file.stem))
        return total


# Cross section from the unwarped end ring. The aperture chart is in
# longitudinal and vertical metres; the side leans inward above the belt.
PROFILE = np.array([[.238,1.37],[.46,1.44],[.68,1.50],[.90,1.55],[1.12,1.60],
                    [1.34,1.64],[1.55,1.665],[1.76,1.675],[2.185,1.675],
                    [2.43,1.672],[2.69,1.661],[2.95,1.639],[3.21,1.601],
                    [3.45,1.54],[3.66,1.46],[3.82,1.36],[3.94,1.22],
                    [4.01,1.05],[4.06,.85],[4.08,.63],[4.084,.20]])
FRONT_LINE = np.array([[.94,13.41],[1.13,13.475],[1.29,13.46],[1.55,13.37],
                       [1.70,13.29],[2.99,12.51],[3.15,12.39],[3.57,12.03],
                       [3.77,11.80],[3.91,11.57],[4.01,11.34],[4.05,11.09],
                       [4.08,10.62],[4.084,10.143]])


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


def body(model,head,level,door,spaces):
    lo,hi=(-13.475,10.143) if head else (-13.30,13.30)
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
        if head:
            # Draw all marks as curved vector geometry; no decals or image maps.
            side_text(model,side,-2.08,3.29,.339,'和谐号',BAND)
            if level<2:
                side_text(model,side,9.25,1.552,.148,'CRH-010A',BAND)
                flank(model,side,hi-.022,hi,1.012,3.943,FRAME,level,.004)
        # Close both faces and the bottom return of the recessed skirt.
        # Actual bogie pockets: no opaque skirt across the axles.
        for a,b in [(lo,-12.17 if head else -12.08),(-7.60 if head else -7.20,7.08 if head else 7.20)]+([] if head else [(12.08,hi)]):
            flank(model,side,a,b,.238,.94,WHITE,level)
            flank(model,side,a,b,.238,.94,FRAME,level,-.052,True)
            model.box(FRAME,[side*1.342,.25,(a+b)/2],[.058,.024,b-a])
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
            model.box(ALLOY,[side*1.458,3.667,(lo+hi)/2],[.026,.031,hi-lo])
            model.box(LAMP,[side*.85,3.52,(lo+hi)/2],[.14,.024,hi-lo-.32])
        for z in np.arange(lo+1,hi-1,2.15):
            if abs(z-door)<1.25: continue
            if level==0: model.box(ALLOY,[side*1.36,3.12,z],[.315,.034,2.14])
    model.box('ced5da',[0,4.069,(lo+hi)/2],[.40,.03,hi-lo])
    model.box(LINER,[0,3.60,(lo+hi)/2],[2.9,.08,hi-lo])
    model.box('726e67',[0,1.21,(lo+hi)/2],[3.12,.116,hi-lo])
    model.box(FRAME,[0,.60,-.24 if head else 0],[2.69,.69,14.44])
    for e in ([-1] if head else [-1,1]):
        z=hi if e>0 else lo
        y=np.array(levels(.94,4.084,level))
        edge=np.stack([radius(y),y,y*0+z],-1)
        for f in [1,-1]:
            model.grid(WHITE,[edge*[1,1,1]+[0,0,-e*.04*(1-f)],edge*[-1,1,1]+[0,0,-e*.04*(1-f)]],[0,0,e*f],smooth=False)
        for i in range([7,4,2][level]):
            offset=(i+.5)*.28/[7,4,2][level]
            model.box(RUBBER if i%2==0 else FRAME,[0,2.32,z+e*offset],[1.52,2.40,.28/[7,4,2][level]])
    model.tube(FRAME,[-.47,.938,lo],[.47,.938,hi if not head else 12.18],.037,[12,8,5][level])
    if head:
        model.box(FRAME,[0,1.065,11.24],[2.78,.218,2.201])
        model.box('726e67',[0,1.21,11.27],[2.81,.116,2.26])
    # Flush floor underside and cable/air trunk.
    for a,b in [(lo,-7.52),(7.07,hi)]:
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
    '和':'1,2 6,0;0,5 6,4;4,1 3,14;3,5 0,11;3,6 6,9;8,3 7,13;8,3 14,2 13,12 7,12',
    '谐':'1,0 3,2;0,5 2,5 1,12 4,9;6,0 5,6 8,5;6,3 9,2;11,0 10,5 11,6 14,5;10,3 14,1;9,6 8,8;5,8 4,14;5,8 13,7 12,14;5,11 12,10;4,14 12,13',
    '号':'4,1 3,5 11,5 12,0 4,1;0,8 14,7;5,8 3,11 11,10 10,13 8,14 6,13'
}


def strokes(model,word,height,place,color,normal):
    wide = word=='和谐号'
    pitch = height*(1.40 if wide else .855)
    for i,ch in enumerate(word):
        for curve in GLYPHS[ch].split(';'):
            pts=np.array([list(map(float,p.split(','))) for p in curve.split()])
            pts[:,0]-=7 if wide else 4.5
            pts[:,1]=7-pts[:,1]
            pts[:,0]+=pts[:,1]*(.23 if wide else .12)
            pts=pts*(height/14)+[(i-(len(word)-1)*.5)*pitch,0]
            for a,b in zip(pts,pts[1:]):
                u=unit(b-a)
                v=np.array([-u[1],u[0]])*height*(.055 if wide else .091 if word=='CRH' else .063)
                ends=[a-u*height*.027,b+u*height*.027]
                model.grid(color,[[place(*(p+v)),place(*(p-v))] for p in ends],
                           normal,smooth=False)


def side_text(m,side,z,y,h,word,color,depth=.009):
    strokes(m,word,h,lambda u,v:[side*(radius(y+v)+depth),y+v,z+side*u],color,[side,0,0])


def cab(m,lod):
    # One continuous longitudinal loft. Columns run along lights, glass edges,
    # cab side windows and the swept-back boundary of the navy face.
    def section(y):
        return np.interp(y,*FRONT_LINE.T)
    def front(x,y):
        k=np.interp(y,[.94,1.7,2.5,3.5,4.084],[4.7,4.3,4.1,3.7,2.8])
        return 10.143+(section(y)-10.143)*max(0.,1-abs(x/radius(y))**k)**(1/k)
    def width(y):
        return min(.774+.144*(y-1.55),radius(y)*.92)
    def flank_x(z,y):
        k=np.interp(y,[.94,1.7,2.5,3.5,4.084],[4.7,4.3,4.1,3.7,2.8])
        return radius(y)*max(0.,1-abs((z-10.143)/max(section(y)-10.143,.001))**k)**(1/k)
    def xy(y):
        r=radius(y)
        w=width(y)
        # Parameterise the front by width, the shoulder by azimuth, the
        # rearward extension by Z so the cab quarter-light stays rectangular.
        rows=[(x,y,front(x,y)) for x in np.linspace(0,w-.09,[7,5,3][lod])]
        rows+=[(w-.052,y,front(w-.052,y)),(w,y,front(w,y))]
        split=10.143+min(1.46,(front(w,y)-10.143)*.94)
        start=math.asin(min(1,w/r))
        stop=math.asin(min(1,flank_x(split,y)/r))
        for a in np.linspace(start,stop,[11,7,4][lod])[1:-1]:
            x=r*math.sin(a)
            rows.append((x,y,front(x,y)))
        # Give the cab side light radiused corners by moving boundary columns.
        def inset(lo,hi,r):
            dy=min(r,max(0.,lo+r-y,y-hi+r))
            return r-math.sqrt(max(0.,r*r-dy*dy))
        r0=inset(2.576,3.392,.117)
        r1=inset(2.62,3.348,.073)
        scale=(split-10.143)/1.46
        for dz in [1.46,1.373-r0,1.329-r1,.713+r1,.669+r0,0.]:
            z=10.143+dz*scale
            rows.append((flank_x(z,y),y,z))
        return [(-x,h,z) for x,h,z in rows[:0:-1]]+rows
    ys=[.94,1.12,1.29,1.43,1.55,1.70,1.845,1.88,2.045,2.085,2.145,2.19,
        2.34,2.52,2.60,2.64,2.86,3.0,3.055,3.18,3.35,3.39,3.43,3.57,3.77,3.91,4.01,4.05,4.08]
    ys=sorted(set(ys+[2.576,2.59,2.62,2.65,2.693,3.275,3.314,3.348,3.374,3.392,3.235,3.29,2.276,2.224,1.39]))
    if lod==0:
        ys=sorted(set(ys+[1.21,1.61,2.25,2.72,3.28,3.68,3.85,3.97,4.034]))
    pts=np.array([xy(y) for y in ys])
    a,b=np.gradient(pts,axis=(0,1))
    normals=unit(np.cross(b,a))
    center=pts.shape[1]//2
    # The first and last points meet the straight sides tangentially.
    for i,y in enumerate(ys):
        for col,side in [(0,-1),(-1,1)]:
            normals[i,col]=unit(np.array([side,(radius(y-.04)-radius(y+.04))/.08,0.]))
    for i in range(len(ys)-1):
        y=(ys[i]+ys[i+1])*.5
        for j in range(pts.shape[1]-1):
            k=np.s_[i:i+2,j:j+2]
            x=abs(pts[k][:,:,0].mean())
            z=pts[k][:,:,2].mean()
            edge=min(j,2*center-1-j)
            mat=WHITE
            if 1.39<y<4.01 and abs(j+.5-center)<[8,6,4][lod]:
                mat='0e192c'
                if 2.224<y<3.29 and abs(j+.5-center)<[7,5,3][lod]:mat=RUBBER
                if 2.276<y<3.235 and abs(j+.5-center)<[6,4,2][lod]:mat=FRONT
            if 2.576<y<3.392 and 1<=edge<=3:
                mat=FRONT if 2.62<y<3.348 and edge==2 else RUBBER
            m.grid(mat,pts[k],normals[k],smooth=False)
            if mat==FRONT:
                m.grid(mat,pts[k]-.004*normals[k],-normals[k],smooth=False)
    # Each tapered stripe is a surface ribbon sampled along the shoulder.
    for side in (-1,1):
        ribbon=[]
        for q in np.linspace(0,1,[28,16,9][lod]):
            z=10.143+2.583*q
            row=[]
            for y in (1.88,1.88+.165*(1-q**1.38)):
                row.append([side*(flank_x(z,y)+.009),y,z])
            ribbon.append(row)
        m.grid(NAVY,ribbon,[side,0,.45])
    row=pts[-1]
    m.grid(WHITE,[row,row*[1,1,0]+[0,0,10.143]],[0,1,0],smooth=False)
    # The chin rolls down into a recessed bottom, ending at the wheel pocket.
    rim=pts[0]
    inner=rim.copy()
    inner[:,2]=10.143
    m.grid(FRAME,[rim,inner],[0,-1,0],smooth=False)
    for y,half,tip,rear in [(.856,1.505,13.372,11.43),(.76,1.476,13.305,11.53),
                            (.684,1.45,13.211,11.60),(.618,1.387,13.078,11.67)]:
        p=pts[0].copy()
        p[:,0]*=half/radius(.94)
        p[:,1]=y
        p[:,2]=rear+(tip-rear)*(p[:,2]-pts[0,2,2])/(section(.94)-pts[0,2,2])
        # Avoid stretching the aft boundary of the upper ring across the bogie.
        if y==.856:
            rim=rim[2:-2]
        p=p[2:-2]
        m.grid(WHITE,[rim,p],np.stack([p[:,0],p[:,1]*0-1,p[:,2]-11.65],1))
        m.grid(FRAME,[[rim[0],rim[-1]],[p[0],p[-1]]],[0,-1,-1])
        rim=p
    m.grid(FRAME,[rim,rim*[1,1,0]+[0,0,11.67]],[0,-1,0],smooth=False)
    # Swept snowguard: a slightly flared lower lip and a rounded plan profile.
    skirt=[]
    for y,half,tip,rear in [(.245,1.252,13.177,12.495),(.31,1.24,13.166,12.521),
                            (.58,1.178,13.12,12.621),(.837,1.134,13.076,12.705)]:
        a=np.linspace(-math.pi*.5,math.pi*.5,[37,21,11][lod])
        x=half*np.sin(a)
        z=rear+(tip-rear)*np.maximum(0.,1-(x/half)**6)**.32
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
        strokes(m,'和谐号',.202,lambda u,v:[-u,1.796+v,front(u,1.796+v)+.016],WHITE,[0,.5,1])
        for side in [-1,1]:
            def mark(u,v):
                z=11.053+side*u
                return [side*(flank_x(z,2.334+v)+.014),2.334+v,z]
            strokes(m,'CRH',.293,lambda x,y:mark(x+.335,y),NAVY,[side,0,0])
            for k in range(4):
                t=np.linspace(0,1,18)
                # The four swept ribbons finish clear of the C on both sides.
                u=-.172-.091*k+.048*(1-t)**2+(.075-.016*k)*t**2
                v=.196-.041*k-(.251-.008*k)*t
                m.grid(NAVY,[[mark(x,y),mark(x-.064*math.sin(ti*math.pi)**.62,y)]
                            for x,y,ti in zip(u,v,t)],[side,0,0],smooth=False)
        for sign in [-1,1]:
            curve=[]
            for y in np.linspace(.949,1.39,8):
                x=sign*.746
                curve.append([x,y,front(x,y)+.01])
            for a,b in zip(curve,curve[1:]):m.tube(FRAME,a,b,.009,6)
            for y in [.954,.986,1.018,1.05,1.082]:
                x=sign*1.038
                m.tube(FRAME,[x-.083,y,front(x-.083,y)+.015],[x+.083,y,front(x+.083,y)+.015],.009,6)
            # Fit the lamp recess and nose access lines directly to the loft.
            for x1,x2,y1,y2 in [(.72,1.374,1.526,1.43),(1.374,1.31,1.43,.949),
                                (.59,.64,1.575,2.092),(.802,.87,1.575,2.092),
                                (.59,.802,1.575,1.575),(.64,.87,2.092,2.092)]:
                path=[]
                for q in np.linspace(0,1,10 if not lod else 4):
                    x=sign*(x1+(x2-x1)*q)
                    y=y1+(y2-y1)*q
                    path.append([x,y,front(x,y)+.014])
                for a,b in zip(path,path[1:]):m.tube(FRAME,a,b,.009,5)
        for y in [.957,1.39,2.095,3.765]:
            w=.746 if y<=1.39 else width(y)
            line=[[x,y,front(x,y)+.014] for x in np.linspace(-w,w,14)]
            for a,b in zip(line,line[1:]):m.tube(FRAME,a,b,.009,6)
        def wipe(x,y):
            return [x,y,front(x,y)+.062]
        m.tube(RUBBER,wipe(0,2.118),wipe(-.49,2.723),.018,8)
        m.tube(RUBBER,wipe(-.46,2.302),wipe(-.513,3.194),.024,8)
    for x,y in [(0,3.526),(-.147,3.526),(.147,3.526)]+[(s*(width(y)-.104),y) for s in [-1,1] for y in [1.667,1.831,1.995]]:
        a=np.array([x,y,front(x,y)+.017])
        d=unit(np.array([0,.61,1]))
        m.tube(ALLOY,a-d*.048,a+d*.018,.066,14 if lod<2 else 7)
        m.tube('972f2c' if y==1.995 else LAMP,a+d*.018,a+d*.025,.049,14 if lod<2 else 7)


def truck(m,piv,k,lod):
    prefix=f'BOGIE{k}'
    z=piv[prefix]
    dark='333a40'
    steel='525b61'
    rim='92999d'
    steps=[20,12,7][lod]
    m.part=prefix
    for side in (-1,1):
        m.box(dark,[side*1.034,.73,z],[.244,.214,3.72])
        if lod<2:
            for end in (-1,1):
                m.tube(steel,[side*.942,.765,z+end*.45],[side*1.172,.548,z+end*1.34],.095,steps)
                m.tube(dark,[side*1.022,.781,z+.62*end],[side*1.022,1.059,z+.62*end],.195,steps)
                for y in [.795,.902,1.026]:
                    m.tube(steel,[side*1.022,y,z+.62*end],[side*1.022,y+.028,z+.62*end],.209,steps)
                m.tube(steel,[side*1.219,.612,z+.032*end],[side*1.219,.901,z+.972*end],.044,steps)
    for end in (-1,1):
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
    m.part='Couplings'
    for e in ([-1] if head else [-1,1]):
        a=13.475 if head else 13.30
        m.box(FRAME,[0,.985,e*(a+.171)],[.224,.162,.614])
        m.box('31383d',[0,.985,e*(a+.452)],[.392,.252,.164])
        for k in [-1,1]:
            m.tube(FRAME,[k*.098,.94,e*a],[k*.098,.94,e*(a+.52)],.057,10)


def rebuild(n,piv,door,spaces,lod):
    m=Model(n)
    head=n in (1,8)
    body(m,head,lod,door,spaces)
    if head: cab(m,lod)
    cabin(m,head,lod,door)
    roof_and_ends(m,piv,head,lod)
    for k in [1,2]:truck(m,piv,k,lod)
    return m


def build(src,dest):
    report=[]
    for n in range(1,9):
        piv,door,spaces=measurements(src,n)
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
    (dest/'cars.json').write_text(json.dumps(report,indent=2),encoding='utf8')


if __name__=='__main__':
    build(Path(sys.argv[1]),Path(sys.argv[2]))
