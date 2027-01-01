"""Offline CRH1_1..8 conversion. Run with the MSTS trainset folder and a desktop output folder.
Requires numpy, Pillow, simisa. Pass the output to tools/crh1_pack.gd for Godot scenes.
Coordinates during construction: metres above rail, cab at +Z. Output: -Z forward.
"""
from pathlib import Path
from collections import defaultdict
from functools import lru_cache
import sys, json, math, struct
import numpy as np
from PIL import Image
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


def source(src, number):
    shape = m.msts_shape.load(str(src / f'CRH1_{number}.s'))
    level = shape.lod_controls[0].distance_levels[0]
    parent = level.distance_level_header.hierarchy

    @lru_cache(None)
    def world(i):
        mat = np.eye(4)
        mat[:, :3] = m.part_matrix(shape, i)
        return mat @ world(parent[i]) if parent[i] >= 0 else mat

    pivots = {mat.name.upper(): world(i)[3,:3] for i, mat in enumerate(shape.matrices)}
    xyz = np.array([[p.x,p.y,p.z,1.] for p in shape.points])
    normal = np.array([[p.x,p.y,p.z] for p in shape.normals])
    uv = np.array([[p.u,p.v] for p in shape.uv_points])
    chunks = []
    for so in level.sub_objects:
        # Point indices can be shared by wheelsets with different parent transforms.
        rows = np.zeros((len(so.vertices),8))
        parts = np.full(len(rows), -1)
        for vs in so.vertex_sets:
            i = shape.vtx_states[vs.vtx_state].matrix_index
            section = slice(vs.vtx_start_index, vs.vtx_start_index + vs.vtx_count)
            verts = so.vertices[section]
            parts[section] = i
            rows[section,:3] = xyz[[v.point_index for v in verts]] @ world(i)[:,:3]
            rows[section,3:6] = normal[[v.normal_index for v in verts]] @ np.linalg.inv(world(i)[:3,:3]).T
            rows[section,6:] = uv[[v.vertex_uvs[0] if v.vertex_uvs else 0 for v in verts]]
        for prim in so.primitives:
            state = shape.prim_states[prim.prim_state_index]
            tex = m.texture_for(shape, state).lower()
            indices = np.array([[t.vertex1_index,t.vertex2_index,t.vertex3_index]
                                for t in prim.indexed_trilist.vertex_idxs],dtype=int)
            if not indices.size:
                continue
            assert np.all(parts[indices]==parts[indices[:,0:1]]) and np.min(parts[indices])>=0
            for i in np.unique(parts[indices[:,0]]):
                triangles = rows[indices[parts[indices[:,0]]==i]]
                chunks.append((shape.matrices[i].name.upper(),tex,triangles))
    return pivots, chunks


class Model:
    def __init__(self, number, textures, raw=False):
        self.no, self.tex, self.raw = number, textures, raw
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
                if mat in self.tex:
                    pbr['baseColorTexture'] = dict(index=gb.texture(mat,self.tex[mat]))
                    if self.raw and self.tex[mat][:,:,3].min()<255:
                        item['alphaMode']='BLEND'
                elif mat in (GLASS,FRONT):
                    pbr.update(baseColorFactor=[.055,.115,.146,.54 if mat==GLASS else .38],roughnessFactor=.15)
                    item['alphaMode']='BLEND'
                else:
                    color = 'fff4d6' if mat==LAMP else mat
                    pbr['baseColorFactor']=[(v/255.)**2.2 for v in bytes.fromhex(color)]+[1.]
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
        file.write_bytes(gb.finish(file.stem))
        return total


def read_textures(folder):
    return {p.name.lower():m.msts_ace.load_ace(p) for p in folder.glob('CRH1_*.ace')}


def convert(number,src,dest,textures):
    pivots,chunks = source(src,number)
    model = Model(number,textures,True)
    for part,mat,tri in chunks:
        model.add(mat,tri,part)
    count = model.write(dest/'转换原模'/f'CRH1_{number}.glb')
    print('source',number,count,flush=True)
    return model,pivots,chunks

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


def body(model,head,level):
    lo,hi=(-13.475,10.143) if head else (-13.30,13.30)
    texture=f'crh1_{1 if head else 2 if model.no==2 else 3}.ace'
    # Read horizontal window runs from the transparency of the actual ACE chart.
    row=82 if head else 305
    alpha=model.tex[texture][row,:,3]<250
    runs=np.flatnonzero(np.diff(alpha)).reshape(-1,2)
    sense=-1 if head or model.no in (3,7) else 1
    def coord(u):
        return (506.9-u)/37.02 if head else sense*(u-518.1)/36.75
    door=coord(378 if head else 654)
    span=.69
    spaces=[]
    for a,b in runs:
        c=coord((a+b)/2)
        if abs(c-door)<1 or c<lo or c>hi: continue
        w=(b-a)/37.0+.05
        spaces.append((c-w/2,c+w/2,False))
    spaces.append((door-span,door+span,True))
    spaces.sort()
    assert len(spaces)==(11 if head else 12), spaces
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
                model.part='DoorL' if (side==1) != (model.no==8) else 'DoorR'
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
        if head:
            # Cab side light and original operator identity, projected from the two ACE strips.
            for y0,y1,color,off in [(2.61,3.43,BAND,.006),(2.65,3.39,'294253',.010)]:
                flank(model,side,hi+.71,hi+1.37,y0,y1,color,level,off)
            for left,right,top,bottom in [(47,125,82,103),(538,636,43,62),(134,201,118,131)]:
                # Keep the mark readable on the opposite flank.
                v0=820 if side==1 else 0
                corners=[coord(left),coord(right)]
                yy,zz=np.meshgrid(np.linspace((183-bottom)/38.6,(183-top)/38.6,4),corners,indexing='ij')
                uu,vv=np.meshgrid([left,right],np.linspace(bottom+v0,top+v0,4))
                model.grid(texture,np.stack([side*(radius(yy)+.006),yy,zz],-1),
                           [side,0,0],np.stack([uu,vv],-1)/1024.,smooth=False)

        # Actual bogie pockets: no opaque skirt across the axles.
        for a,b in [(lo,-12.17 if head else -12.08),(-7.60 if head else -7.20,7.08 if head else 7.20)]+([] if head else [(12.08,hi)]):
            flank(model,side,a,b,.238,.94,WHITE,level)
            model.box(FRAME,[side*1.32,.256,(a+b)/2],[.094,.034,b-a])
            if level<2 and b-a>8:
                for z in np.arange(-6,6.8,1.45):
                    model.box(ALLOY,[side*1.502,.652,z],[.018,.36,.018])
                for z in [-5.6,-2.7,2.95,5.9]:
                    for y in np.linspace(.51,.79,7 if not level else 3):
                        flank(model,side,z-.46,z+.46,y,y+.019,FRAME,level,.005)
        if level<2:
            model.box(ALLOY,[side*1.458,3.667,(lo+hi)/2],[.026,.031,hi-lo])
            model.box(LAMP,[side*.85,3.52,(lo+hi)/2],[.14,.024,hi-lo-.32])
        for z in np.arange(lo+1,hi-1,2.15):
            if abs(z-door)<1.25: continue
            if level==0: model.box(ALLOY,[side*1.36,3.12,z],[.315,.034,2.14])
    model.box(WHITE,[0,4.069,(lo+hi)/2],[.40,.03,hi-lo])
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
    model.tube(FRAME,[-.47,.92,lo],[.47,.92,hi if not head else 12.18],.037,[12,8,5][level])
    return door


def cab(model,level):
    # Re-loft cab using measured centreline stations and superelliptical sections.
    ys=sorted(set([.94,1.13,1.29,1.55,1.70,1.84,2.09,2.52,3.,3.38,3.55,3.77,3.91,4.01,4.06,4.084]+
                  ([] if level else [1.42,1.97,2.25,2.71,3.15,3.68,3.98,4.04])))
    y=np.array(ys)[:,None]
    w=radius(y)
    tip=np.interp(y,*FRONT_LINE.T)
    extent=tip-10.143
    def coords(t):
        t=np.array(t)[None,:]
        k=np.interp(y[:,0],[.94,1.7,2.5,3.5,4.084],[4.7,4.3,4.1,3.7,2.8])[:,None]
        x=w*t
        z=10.143+extent*np.maximum(0,1-np.abs(t)**k)**(1/k)
        return np.stack([x,y+x*0,z],axis=2)
    ts=np.linspace(-1,1,[57,33,17][level])
    pts=coords(np.sort(np.unique(np.r_[np.sin(ts*math.pi/2),-.54,.54])))
    # Switch between projected front and side charts on the shoulders.
    x,h,z=pts.transpose(2,0,1)
    face=np.stack([782.85-110*x,830.8-98.5*h],axis=-1)/1024.
    face=np.clip(face,[.569,.405],[.961,.765])
    a,b=np.gradient(pts,axis=(0,1))
    normal=unit(np.cross(b,a))
    ref=np.stack([x*.47,h*.28-.44,z-10.143],-1)
    normal*=np.where(np.sum(normal*ref,axis=2,keepdims=True)<0,-1,1)
    for i in range(len(ys)-1):
        for j in range(pts.shape[1]-1):
            k=np.s_[i:i+2,j:j+2]
            mat='crh1_1.ace'
            cx=abs(x[k].mean())
            hy=h[k].mean()
            if cx>1.46 or z[k].mean()<11.06 or hy>4.01: mat=WHITE
            if cx<.90 and 2.09<hy<3.: mat=FRONT
            if cx>1.48 and hy<2.09 and hy>1.84:mat=NAVY
            model.grid(mat,pts[k],normal[k],face[k],smooth=False)
    for side in (-1,1):
        if level<2:
            model.box(FRAME,[side*.91,1.52,12.04],[.33,.37,.56])
    model.grid(FRAME,[pts[0],pts[0]*[1,1,0]+[0,0,10.143]],[0,-1,0],smooth=False)
    model.box('34444f',[0,1.963,11.76],[2.40,.18,.51])


def rebuild(number,tex,piv,chunks,level):
    model=Model(number,tex)
    head=number in (1,8)
    door=body(model,head,level)
    if head: cab(model,level)
    for part,mat,t in chunks:
        if part in ('MAIN','NEIBU','CHEPAI'): continue
        if part=='ZUOWEI' and level>0: continue
        if level==2 and (part.startswith(('WIPER','GOU','BOGIE','WHEELS')) or part in ('SHUAJIA','CIPING')):continue
        if part.startswith(('WHEELS','BOGIE')):
            t=t.copy()
            t[:,:,1]-=.019
        model.add(mat,t,part)
    if level:
        for sign in (-1,1):
            for z in np.arange(-12.45,9.96 if head else 12.45,1.04 if level==1 else 2.08):
                if abs(z-door)<1.05: continue
                model.box('536c7f',[sign*.98,1.94,z],[1.0,.96,.10])
    if level==2:
        for k in [1,2]:
            z=piv[f'BOGIE{k}'][2]
            model.part=f'BOGIE{k}'
            for side in [-1,1]:
                model.box(FRAME,[side*1.07,.72,z],[.37,.36,3.71])
            for j in [1,2]:
                model.part=f'WHEELS{k}{j}'
                z=piv[model.part][2]
                for x in [-.77,.77]:
                    model.tube(FRAME,[x-.094,.486,z],[x+.094,.486,z],.486,12)
                model.tube(ALLOY,[-1.12,.486,z],[1.12,.486,z],.095,6)
    return model


def build(src,dest):
    tex=read_textures(src)
    for key,rgba in tex.items():
        folder=dest/'贴图'
        folder.mkdir(exist_ok=True,parents=True)
        Image.fromarray(rgba).save(folder/(Path(key).stem+'.png'))
    report=[]
    for n in range(1,9):
        raw,piv,chunks=convert(n,src,dest,tex)
        data={'car':n,'length':27.3 if n in (1,8) else 26.9,'powered':n in (1,2,5,7,8),
              'pivots':{key:float(value[2])*(1 if n==8 else -1) for key,value in piv.items()
                        if key.startswith(('BOGIE','WHEELS'))},'triangles':[]}
        for l in range(3):
            model=rebuild(n,tex,piv,chunks,l)
            count=model.write(dest/('重建模型' if not l else '远近细节')/f'CRH1_{n}_LOD{l}.glb')
            data['triangles'].append(count)
        print(data,flush=True)
        report.append(data)
    (dest/'cars.json').write_text(json.dumps(report,indent=2),encoding='utf8')


if __name__=='__main__':
    build(Path(sys.argv[1]),Path(sys.argv[2]))
