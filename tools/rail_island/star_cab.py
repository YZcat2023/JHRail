"""Offline DJJ2 LOD0 assembly. The fitted shell and interior arrays use metres,
+X forward. china_star.png is Godot's 1:1 raster of china_star.svg for glTF.
star_crh2_collector contains the LOD0 groups from tools/crh2a/form.py collector().
"""
import json
from collections import defaultdict
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).parent


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


class Assembly:
    def __init__(self, doc, blocks):
        self.d, self.b = doc, blocks
        self.root = doc['scenes'][0]['nodes'][0]
        self.nodes = doc['nodes']
        self.materials = {m['name']: i for i,m in enumerate(doc['materials'])}

    def material(self, data):
        key = data['name']
        if key in self.materials:
            self.d['materials'][self.materials[key]] = data
        else:
            self.materials[key] = len(self.d['materials'])
            self.d['materials'].append(data)

    def mesh(self, parent, name, data, material=None, reuse=None):
        d = self.d
        if reuse is None:
            reuse = next((i for i in self.nodes[parent]['children'] if self.nodes[i]['name']==name),None)
        if reuse is None:
            reuse = len(self.nodes)
            self.nodes[parent]['children'].append(reuse)
            self.nodes.append(dict(name=name,mesh=len(d['meshes'])))
            d['meshes'].append(dict(primitives=[dict(mode=4,attributes={})]))
        node = self.nodes[reuse]
        node['name'] = name
        prim, = d['meshes'][node['mesh']]['primitives']
        prim['material'] = self.materials[material or name]
        attrs = prim['attributes']
        assert np.isfinite(data).all() and np.allclose(np.linalg.norm(data[:,3:6],axis=1),1,atol=2e-5),name
        for key,vec in zip(('POSITION','NORMAL','TEXCOORD_0'),(data[:,:3],data[:,3:6],data[:,6:])):
            if not vec.size:
                continue
            if key not in attrs:
                idx = len(self.b)
                attrs[key] = idx
                d['accessors'].append(dict(bufferView=idx,componentType=5126,type='VEC'+str(vec.shape[1])))
                d['bufferViews'].append(dict(buffer=0,target=34962))
                self.b.append(b'')
            idx = attrs[key]
            vec = vec.astype('<f4')
            d['accessors'][idx].update(count=len(vec),min=vec.min(0).tolist(),max=vec.max(0).tolist())
            self.b[idx] = vec.tobytes()

    def geometry(self, name):
        node = next(self.nodes[i] for i in self.nodes[self.root]['children'] if self.nodes[i]['name']==name)
        attrs = self.d['meshes'][node['mesh']]['primitives'][0]['attributes']
        return np.hstack([np.frombuffer(self.b[attrs[k]],'<f4').reshape(-1,3) for k in ('POSITION','NORMAL')])

    def remove(self, names):
        names = set(names)
        remove = {i for i,n in enumerate(self.nodes) if n.get('name') in names}
        for node in self.nodes:
            if 'children' in node:
                node['children'] = [i for i in node['children'] if i not in remove]

    def textures(self, images):
        self.d['images'], self.d['textures'] = [], []
        self.d['samplers'] = [dict(wrapS=w,wrapT=w,magFilter=9729,minFilter=9987) for w in (10497,33071)]
        for i,(name,raw) in enumerate(images):
            self.d['images'].append(dict(name=name,bufferView=len(self.b),mimeType='image/png'))
            self.d['textures'].append(dict(source=i,sampler=min(i,1)))
            self.d['bufferViews'].append(dict(buffer=0))
            self.b.append(raw)



def window_edges(data, side):
    """Directed open edges of a side-window part in the fitted cab."""
    tri = data[:, :3].reshape(-1, 3, 3)
    x, y, z = tri.mean(1).T
    tri = tri[(y > 2.44) & (y < 3.20) & (z*side > 1.32) & (x > 5.45) & (x < 6.10)]
    points, ids = np.unique(tri.reshape(-1, 3), axis=0, return_inverse=True)
    ids = ids.reshape(-1, 3)
    edges = np.stack((ids, np.roll(ids, -1, axis=1)), axis=-1).reshape(-1, 2)
    _, index, count = np.unique(np.sort(edges, axis=1), axis=0, return_index=True, return_counts=True)
    return points[edges[index[count == 1]]]


def window_returns(pillar, seal, glass):
    """Close both steps of the recessed rim without obscuring the glazing."""
    strips = [seal]
    for side in (-1, 1):
        edges = window_edges(pillar, side)
        pane = window_edges(glass, side)
        rubber = window_edges(seal, side)
        # The glass is 5 mm behind the reveal, the outer seal 4 mm above.
        # Match the entire opposite edge, not just a corner at a tight radius.
        def pair(other):
            diff = edges[:, None] - other[None, :, ::-1]
            dist = np.linalg.norm(diff, axis=-1).max(2)
            j = dist.argmin(1)
            return dist.min(1), other[j, ::-1]
        gap, inner = pair(pane)
        step, outer = pair(rubber)
        inside = gap < .0051
        assert inside.sum() == len(pane) and step[~inside].max() < .0041
        target = np.where(inside[:, None, None], inner, outer)
        a, b = edges.transpose(1, 0, 2)
        c, d = target.transpose(1, 0, 2)
        tris = np.stack((b, a, c, b, c, d), axis=1).reshape(-1, 3, 3)
        normal = unit(np.cross(tris[:, 1]-tris[:, 0], tris[:, 2]-tris[:, 0]))
        strips.append(np.column_stack((tris.reshape(-1, 3), normal.repeat(3, axis=0))))
    return np.vstack(strips)


def shell(f, surfaces):
    # Aperture, rebate, gasket and both panes must share the same warp.
    # Moving only the glass assembly leaves a wedge of open air at the sill.
    wall = window_fit(surfaces['body'])
    for mat in json.loads(surfaces['materials'].item()):
        if mat['name']=='louvreDark':
            mat['pbrMetallicRoughness']['baseColorTexture']['index'] = 1
        if mat['name']=='cabGlass':
            mat['pbrMetallicRoughness'].update(
                baseColorFactor=[.0075,.021,.027,.91], roughnessFactor=.095, metallicFactor=.06)
        f.material(mat)
    for name in surfaces.files:
        if name in ('materials','perforation'):
            continue
        data = wall if name == 'body' else surfaces[name]
        if name == 'blue':
            data = refine_roof(data)
        if name in ('cabGlass','CabInnerGlass','CabSeal','CabPillar','CabLiner'):
            data = window_fit(data)
        if name == 'CabSeal':
            data = window_returns(window_fit(surfaces['CabPillar']), data, window_fit(surfaces['cabGlass']))
        if name in ('body','blue'):
            data = join_sections(data)
        parent = f.root
        if name.startswith('bogie'):
            bogie,name = name.split('_')
            parent = next(i for i,n in enumerate(f.nodes) if n['name']==bogie)
        if name=='CabPillar':
            # Seat the tip of the outer rail below the shoulder, where its
            # 6.18 m corner previously pierced the painted exterior.
            end = np.isclose(abs(data[:,2]),1.2465) & np.isclose(data[:,1],3.3995) & np.isclose(data[:,0],6.18)
            data[end,2] = np.sign(data[end,2])*1.198
            # Recess both upper box rails behind the curved cab liner.
            rail = np.isclose(abs(data[:,2]),1.509) & (data[:,1]>3.18)
            data[rail,2] = np.sign(data[rail,2])*1.39
        if name == 'slot':
            # This mesh also holds the door and nose slots; replace just
            # the two diamond-shaped latches beside the cab windows.
            original = f.geometry(name).reshape(-1, 3, 6)
            x, y, z = original[:, :, :3].mean(1).T
            latch = (abs(x-6.15) < .04) & (abs(y-2.82) < .04) & (abs(z) > 1.4)
            assert latch.sum() == 4
            data = np.vstack((original[~latch].reshape(-1, 6), window_latch(wall)))
        if name == 'seamSoft':
            # The source polygon has unrelated seam marks immediately
            # behind the side window. The supplied side view has one clean,
            # uninterrupted body panel there.
            pwidth=data.shape[1]; p = data.reshape(-1,3,pwidth)
            c = p[:,:,:3].mean(1)
            flank = (c[:,0]>5.38)&(c[:,0]<6.67)&(c[:,1]>2.18)&(c[:,1]<3.24)&(abs(c[:,2])>1.25)
            end_cap = np.all(np.abs(p[:,:,:3][:,:,0]+10.6) < .0002,axis=1)
            data = p[~(flank | end_cap)].reshape(-1,pwidth)
        if name=='louvreDark':
            x,y,z = data[:,:3].T
            panel = np.floor((x+7.96)/1.212)
            data[:,6] = np.clip((x+7.914-panel*1.212)/1.12,0,1)
            data[:,7] = 1-(y-y.min())/(y.max()-y.min())
        if name=='steel':
            data = remove_old_feet(data)
        f.mesh(parent,name,data)
    # Clear the four old support posts. Other HV insulators remain in place.
    f.mesh(f.root,'insulator',remove_old_feet(f.geometry('insulator')))


def remove_old_feet(data):
    tri = data.reshape(-1,3,6)
    x = tri[:,:,0].mean(1)
    return tri[(x < -7.5)|(x > -6.1)].reshape(-1,6)


def logo(f, body):
    # Clip both strips to the measured side profile, including the waist taper.
    f.material(dict(name='ChinaStarInk',alphaMode='MASK',alphaCutoff=.45,
        pbrMetallicRoughness=dict(baseColorTexture=dict(index=2),metallicFactor=.055,roughnessFactor=.37)))
    # Use the entire uninterrupted side-wall section. Clipping this profile
    # at 1.65 m had dropped its lower sample, burying the bottom of the ink.
    section = body[(body[:,0] < -10.59) & (body[:,2] > 1.55),1:3]
    levels = np.unique(section[:,0])
    profile = np.array([(y,section[section[:,0]==y,1].max()) for y in levels])
    decal_width = 4.10
    h = decal_width*737/2135
    y0 = 2.343-h/2
    assert levels[0] < y0 and levels[-1] > y0+h
    ys = np.r_[y0,profile[(profile[:,0]>y0)&(profile[:,0]<y0+h),0],y0+h]
    zs = np.interp(ys,*profile.T)+.002
    for side in (-1,1):
        rows = []
        for y,z in zip(ys,zs):
            rows.extend([[-2.57+side*(u-.5)*decal_width,y,side*z,0,.0185,side,u,1-(y-y0)/h] for u in (0,1)])
        idx = np.arange(0,len(rows)-2,2)[:,None]+[0,1,3,0,3,2]
        data = np.array(rows)[idx.ravel()]
        data[:,3:6] = unit(data[:,3:6])
        f.mesh(f.root,'StarMark'+('Left' if side<0 else 'Right'),data,'ChinaStarInk')


def slots():
    img = Image.new('RGBA',(1536,704),'white')
    draw = ImageDraw.Draw(img)
    for x in range(16,1536,32):
        draw.rounded_rectangle((x-8,6,x+8,697),radius=8,fill=(255,255,255,0))
    stream = BytesIO()
    img.save(stream,format='PNG')
    return stream.getvalue()


def collector(f):
    # Transform the CRH2A collector's length axis (+Z) into the DJJ2's -X.
    # Split the elbow casting between two pivots to retain all six glTF tracks.
    origin = np.array([-6.82,4.40,0.])
    groups = ['Lower','Link','JointPin','Joint','Fork','Shoe']
    ids = [next(i for i,n in enumerate(f.nodes) if n['name']=='pantograph1-'+str(j)) for j in range(1,7)]
    fixed = next(i for i in f.nodes[f.root]['children'] if f.nodes[i]['name']=='pantograph')
    slots = {key:f.nodes[i]['children'].copy() for key,i in zip(groups,ids)}
    slots['Base'] = [fixed]
    mats = dict(metal='PantoAlloy',oxide='PantoCeramic',frame='PantoSteel',rubber='PantoBushing',silver='PantoAlloy')
    with np.load(HERE/'star_crh2_collector.npz') as parts:
        for key,data in parts.items():
            group,mat = key.split('_')
            if key=='Joint_metal':
                group='JointPin'
            parent = f.root if group=='Base' else ids[groups.index(group)]
            # Godot clockwise -> glTF counterclockwise.
            data = data[:,::-1].reshape(-1,6)[:,[2,1,0,5,4,3]]
            data[:,[0,3]] *= -1
            if group=='Base':
                data[:,:3] += origin
            reuse = slots[group].pop() if slots[group] else None
            f.mesh(parent,'Collector'+key,data,'carbon' if key=='Shoe_rubber' else mats[mat],reuse)
    assert not any(slots.values())
    clip, = f.d['animations']
    assert clip['name']=='pantograph1'
    for channel in clip['channels']:
        target = channel['target']
        j = ids.index(target['node'])
        sampler = clip['samplers'][channel['sampler']]
        t = np.frombuffer(f.b[sampler['input']],'<f4').astype(float)
        bend = np.arcsin((.235+(6.-origin[1]-.12-.235)*t)/3.19)
        knee = np.column_stack((-1.53*np.cos(bend),1.53*np.sin(bend),0*t))
        link = np.array([-.532,0,-.139])
        delta = knee+[0,-.165,-.139]-link
        shoe = knee+np.column_stack((1.66*np.cos(bend),1.66*np.sin(bend),0*t))
        if target['path']=='translation':
            values = origin+[knee*0,knee*0+link,knee,knee,knee,shoe][j]
            f.nodes[ids[j]]['translation'] = values[-1].tolist()
        else:
            angle = [-bend,-np.arctan2(delta[:,1],-delta[:,0]),0*t,0*t,bend,0*t][j]
            values = np.column_stack((0*t,0*t,np.sin(angle/2),np.cos(angle/2)))
            f.nodes[ids[j]]['rotation'] = values[-1].tolist()
        idx = sampler['output']
        values = values.astype('<f4')
        f.b[idx] = values.tobytes()
        f.d['accessors'][idx].update(min=values.min(0).tolist(),max=values.max(0).tolist())
    # Link length varies while the knee folds.
    scale = np.column_stack((np.linalg.norm(delta,axis=1)/1.53,1+0*t,1+0*t)).astype('<f4')
    f.nodes[ids[1]]['scale'] = scale[-1].tolist()
    idx = len(f.b)
    f.b.append(scale.tobytes())
    f.d['bufferViews'].append(dict(buffer=0))
    f.d['accessors'].append(dict(bufferView=idx,componentType=5126,type='VEC3',count=len(t)))
    clip['channels'].append(dict(sampler=len(clip['samplers']),target=dict(node=ids[1],path='scale')))
    clip['samplers'].append(dict(input=sampler['input'],output=idx,interpolation='LINEAR'))


def rounded_door(f):
    """Rebuild the end vestibule as a narrow flexible gangway, as photographed."""
    f.remove(('bellows','diaphragm','clearPane','rubber','endDoor','underframe','knuckle'))
    angles = np.linspace(0,np.pi/2,9)
    loops = []
    specs = [
        (-10.79,.67,3.31,.69,.25),
        (-10.69,.72,3.27,.65,.24),
        (-10.77,.77,3.22,.61,.22),
        (-10.65,.82,3.16,.58,.20),
    ]
    for x,low,high,width,radius in specs:
        ring = []
        for cy,cz,start in [
            (high-radius,width-radius,0),
            (high-radius,-width+radius,np.pi/2),
            (low+radius,-width+radius,np.pi),
            (low+radius,width-radius,3*np.pi/2),
        ]:
            t = start+angles
            ring.extend(np.column_stack((np.full(len(t),x),
                                         cy+radius*np.sin(t),
                                         cz+radius*np.cos(t))))
        loops.append(np.asarray(ring))

    bands = []
    for i,(outer,inner) in enumerate(zip(loops[:-1],loops[1:])):
        # Rounded-rectangle points are ordered clockwise from the end view.
        a,b = outer,inner
        center = np.array([2.0,0.0])
        for j in range(len(a)):
            k = (j+1)%len(a)
            faces = [(a[j],b[j],b[k]),(a[j],b[k],a[k])]
            for face in faces:
                tri = np.asarray(face)
                normal = unit(np.cross(tri[1]-tri[0],tri[2]-tri[0]))
                if normal[0] > 0:
                    tri = tri[::-1]
                    normal *= -1
                # Soft rubber changes direction across its folded depth.
                radial = unit(np.array([0.,tri[:,1].mean()-center[0],
                                         tri[:,2].mean()]))
                normal = unit(normal*.74+radial*.66)
                bands.extend(np.column_stack((tri,np.tile(normal,(3,1)))))
        f.mesh(f.root,'GangwayFold'+str(i),np.asarray(bands), 'GangwayRubber' if i%2==0 else 'GangwayRib')
        bands.clear()

    # The target has a plain opaque vestibule leaf. Its lower turquoise
    # kick panel is continuous with the lower end livery; there is no window.
    def quad(name, corners, material):
        p = np.asarray(corners,float)
        tris = []
        for ids in ((0,1,2),(0,2,3)):
            tri = p[list(ids)]
            normal = unit(np.cross(tri[1]-tri[0],tri[2]-tri[0]))
            if normal[0] > 0:
                tri = tri[::-1]
                normal *= -1
            tris.append(np.column_stack((tri,np.tile(normal,(3,1)))))
        f.mesh(f.root,name,np.vstack(tris),material)
    quad('VestibuleDoor',[
        [-10.625,.82,-.575],[-10.625,.82,.575],
        [-10.625,3.16,.575],[-10.625,3.16,-.575]],'EndDoorPanel')
    quad('VestibuleKick',[
        [-10.632,.82,-.575],[-10.632,.82,.575],
        [-10.632,1.015,.575],[-10.632,1.015,-.575]],'EndDoorKick')
    # A narrow sliding seam and low door pull replace the incorrect glazed
    # rectangle while leaving the broad, quiet door plane from the photo.
    quad('VestibuleSlideSeam',[
        [-10.632,.99,.43],[-10.632,.99,.435],
        [-10.632,3.0,.435],[-10.632,3.0,.43]],'DoorEdge')


def end_fittings(f):
    parts = defaultdict(list)

    def tube(mat, path, r, count=12):
        path = np.array(path,float)
        axis = unit(np.gradient(path,axis=0))
        ref = np.eye(3)[np.argmin(np.max(abs(axis),axis=0))]
        a = unit(np.cross(axis,ref))
        b = np.cross(axis,a)
        angles = np.arange(count)*2*np.pi/count
        n = a[:,None]*np.cos(angles)[None,:,None]+b[:,None]*np.sin(angles)[None,:,None]
        v = np.concatenate((path[:,None]+n*r,n),axis=2)
        j = np.arange(count)
        k = (j+1)%count
        for i in range(len(path)-1):
            parts[mat].append(np.stack([v[i,j],v[i,k],v[i+1,k],v[i,j],v[i+1,k],v[i+1,j]],1).reshape(-1,6))
        for i,sign in [(0,-1),(-1,1)]:
            p = np.stack([np.tile(path[i],(count,1)),v[i,j,:3],v[i,k,:3]],1)
            p = p[:,::sign].reshape(-1,3)
            parts[mat].append(np.hstack([p,np.tile(sign*axis[i],(len(p),1))]))

    def rod(mat,a,b,r,count=12):
        tube(mat,[a,b],r,count)

    out,up,across = np.array([-1.,0,0]),np.array([0,1.,0]),np.array([0,0,1.])
    def cable(points):
        t = np.linspace(0,1,25)
        weights = np.stack([(1-t)**3,3*t*(1-t)**2,3*t*t*(1-t),t**3],1)
        tube('EndRubber',weights @ points,.012,12)

    def box(center,size,mat):
        c=np.asarray(center,float);h=np.asarray(size,float)/2
        corners=np.array([[c[0]+sx*h[0],c[1]+sy*h[1],c[2]+sz*h[2]]
            for sx,sy,sz in [(-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),
                             (-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]])
        faces=[(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]
        out=[]
        for face in faces:
            n=unit(np.cross(corners[face[1]]-corners[face[0]],corners[face[2]]-corners[face[0]])).reshape(3)
            for ix in ((0,1,2),(0,2,3)):
                for k in np.array(face)[list(ix)]:
                    out.append(np.r_[corners[k],n])
        parts[mat].append(np.array(out))

    # The photographed end is deliberately asymmetric: one high insulator
    # and two offset sockets on the equipment side; one small socket opposite.
    box([-10.632,2.690,1.105],[.068,.510,.365],'EndMount')
    for z in (1.025,1.185):
        for lo,hi,radius in [(2.40,2.49,.067),(2.49,2.88,.049),(2.88,2.97,.067)]:
            rod('EndCeramic',[-10.671,lo,z],[-10.671,hi,z],radius,16)
        for y in (2.465,2.915):
            rod('EndMount',[-10.682,y,z-.054],[-10.682,y,z+.054],.013,12)
    box([-10.668,2.384,1.105],[.112,.060,.425],'EndMount')
    box([-10.668,2.986,1.105],[.112,.060,.425],'EndMount')
    layouts = {
        -1:[(1.56,-1.06)],
        1:[(1.62,.78),(1.32,1.04)],
    }
    for side,positions in layouts.items():
        for index,(y,z) in enumerate(positions):
            wall = np.array([-10.592,y,z])
            for start,end,r,mat in [(0,.019,.094,'EndRing'),(.019,.034,.079,'EndRubber'),
                    (.034,.106,.077,'EndSocket'),(.106,.114,.078,'EndRing'),(.114,.144,.072,'EndSocket')]:
                rod(mat,wall+out*start,wall+out*end,r,20)
            pivot = wall+out*.121+up*.015
            hinge = pivot+up*.058
            rod('EndRing',hinge-across*.029,hinge+across*.029,.011)
            for s in (-1,1):
                lug = pivot+across*.072*s
                rod('EndRing',lug-across*.018,lug+across*.018,.012)
            # The two return bends are circular and tangent to the three
            # straight sections, all in the plane of the tilted bail.
            drop = unit(out*.70-up)
            radius = .019
            run = .176
            centers = []
            for sign in (-1,1):
                angle = np.linspace(0,np.pi/2,9)
                bend = (pivot + drop*(run-radius+radius*np.sin(angle[:,None]))
                        + across*sign*(.081-radius+radius*np.cos(angle[:,None])))
                leg = np.vstack((pivot+across*sign*.081,bend))
                centers.extend(leg[:: -sign])
            tube('EndSocket',centers,.006,10)

    # Short service leads follow the two distinct device groups; no loop
    # crosses the face and no pipe runs through the locomotive body.
    cable([[-10.646,1.62,.78],[-10.65,1.86,.80],[-10.65,2.10,.94],[-10.64,2.37,1.05]])
    cable([[-10.648,1.32,1.04],[-10.66,1.42,.98],[-10.65,1.53,.81],[-10.65,1.62,.78]])
    cable([[-10.648,1.56,-1.06],[-10.67,1.68,-1.10],
           [-10.69,1.70,-1.18],[-10.67,1.65,-1.24]])

    # Lower end skin stays turquoise. Put the small dark coupler box off
    # centre as in the photo, above the retained central knuckle casting.
    box([-10.697,.765,.73],[.194,.560,.820],'EndEquipmentBox')
    box([-10.804,.765,.73],[.026,.494,.744],'EndEquipmentFace')
    box([-10.69,.735,.23],[.165,.380,.315],'EndRing')
    rod('EndRing',[-10.77,.735,.23],[-10.99,.735,.23],.092,20)
    rod('EndSocket',[-10.99,.735,.23],[-11.055,.735,.23],.056,20)
    rod('EndRing',[-11.057,.735,.23],[-11.066,.735,.23],.068,20)
    for mat,groups in parts.items():
        f.mesh(f.root,'Rear'+mat,np.vstack(groups),mat)
    # The source underbody carries a coplanar dark end cap over the turquoise
    # end skin. Keep the longitudinal underfloor and remove only that cap.
    under = f.geometry('under').reshape(-1,3,6)
    end_cap = np.all(np.abs(under[:,:,0]+10.6)<.0002,axis=1)
    f.mesh(f.root,'under',under[~end_cap].reshape(-1,6))
    # The cap's cutback leaves a flat lower gap in the source shell. Extend
    # the turquoise end sheet down to the rounded bottom edge instead.
    profile = [(1.08,1.5680),(.94,1.5975),(.70,1.5880),
               (.45,1.5300),(.28,1.4300),(.20,1.3550)]
    tris = []
    for (y0,z0),(y1,z1) in zip(profile[:-1],profile[1:]):
        a=np.array([-10.600,y0,-z0])
        b=np.array([-10.600,y0,z0])
        c=np.array([-10.600,y1,z1])
        d=np.array([-10.600,y1,-z1])
        for tri in (np.array([a,b,c]),np.array([a,c,d])):
            n=unit(np.cross(tri[1]-tri[0],tri[2]-tri[0]))
            if n[0] > 0: tri=tri[::-1]
            tris.append(np.column_stack((tri,np.tile([-1.,0,0],(3,1)))))
    f.mesh(f.root,'RearLowerSkin',np.vstack(tris),'teal')


def smoothstep(t):
    t = np.clip(t,0,1)
    return t*t*(3-2*t)


def refine_roof(data):
    """Refit the cab crown as a symmetric radial surface in (station, angle).
    Sample its derivatives after subdividing, including the paint transition.
    """
    from numpy.polynomial import chebyshev as cheb
    src = data.reshape(-1,3,6).astype(float)
    x,y,_ = src[:,:,:3].mean(1).T
    patch = (x>4.165)&(x<6.88)&(y>3.055)
    tri = src[patch]
    pts = np.unique(tri[:,:,:3].reshape(-1,3),axis=0)
    x,y,z = pts.T
    theta = np.arctan2(z,y-2.60)
    take = (x>=4.179)&(x<=6.83)&(abs(theta)<1.224)
    u = (x[take]-5.5)/1.35
    v = 2*(theta[take]/1.23)**2-1
    design = cheb.chebvander2d(u,v,[6,6])
    coef = np.linalg.lstsq(design,np.hypot(y[take]-2.60,z[take]),rcond=None)[0].reshape(7,7)

    # Split the local shoulder twice, preserving winding and shared edges.
    for _ in range(2):
        a,b,c = tri.transpose(1,0,2)
        ab,bc,ca = (a+b)/2,(b+c)/2,(c+a)/2
        tri = np.stack((a,ab,ca,ab,b,bc,ca,bc,c,ab,bc,ca),1).reshape(-1,3,6)
    verts,indices = np.unique(tri.reshape(-1,6),axis=0,return_inverse=True)
    x,y,z = verts[:,:3].T
    angle = np.arctan2(z,y-2.60)
    u,v = (x-5.5)/1.35, 2*(angle/1.23)**2-1
    radius = cheb.chebval2d(u,v,coef)
    dx = cheb.chebval2d(u,v,cheb.chebder(coef,axis=0))/1.35
    da = cheb.chebval2d(u,v,cheb.chebder(coef,axis=1))*4*angle/1.23**2
    sin,cos = np.sin(angle),np.cos(angle)
    normal = unit(np.column_stack((-dx*radius,radius*cos+da*sin,radius*sin-da*cos)))
    # Lock the screen seat, flanks, and the final louvre at the aft end.
    weight = smoothstep((x-4.18)/.45)*smoothstep((6.56-x)/.35)*smoothstep((y-3.20)/.22)
    shift = weight*(radius-np.hypot(y-2.60,z))
    assert abs(shift).max()<.045
    verts[:,1] += shift*cos
    verts[:,2] += shift*sin
    w = weight[:,None]
    verts[:,3:] = unit((1-w)*verts[:,3:]+w*normal)
    result = verts[indices.ravel()].reshape(-1,3,6)
    print("Crown triangles",len(tri)//16,len(result),"peak adjustment mm",round(abs(shift).max()*1000,2))
    return np.concatenate((src[~patch],result)).reshape(-1,6).astype('<f4')


def join_sections(data):
    """Match the two different edge samplings at the nose/side station."""
    faces = data.reshape(-1,3,6)
    join = (np.abs(faces[:,:,0]-6.18)<.000003)&(faces[:,:,1]>2.0)
    # The two shoulder profiles can sample the same height a fraction
    # of a millimetre apart, in reverse order along the arc. Weld these
    # pairs before inserting the intermediate points, avoiding folded slivers.
    for sign in (-1, 1):
        on_side = join & (faces[:, :, 2]*sign > 1.2)
        rows, ids = np.unique(faces[on_side], axis=0, return_inverse=True)
        rows = rows.copy()
        for i in np.flatnonzero(np.diff(rows[:, 1]) < .0001):
            pair = rows[i:i+2]
            if np.linalg.norm(pair[0, :3]-pair[1, :3]) < .0005:
                pair[:] = pair.mean(0)
                pair[:, 3:] = unit(pair[:, 3:])
        faces[on_side] = rows[ids.ravel()]
    split = join.sum(1)==2
    pieces = [faces[~split]]
    for sign in (-1,1):
        side = faces[split & (faces[:,:,2].mean(1)*sign>0)]
        edge = side.reshape(-1,6)
        edge = edge[np.abs(edge[:,0]-6.18)<.000003]
        edge = np.unique(edge,axis=0)
        edge = edge[edge[:,1].argsort()]
        for tri in side:
            tip = np.argmax(abs(tri[:,0]-6.18))
            c,a,b = np.roll(tri,-tip,axis=0)
            lo,hi = sorted([a[1],b[1]])
            between = edge[(edge[:,1]>lo+1e-6)&(edge[:,1]<hi-1e-6)]
            if a[1]>b[1]:
                between = between[::-1]
            chain = np.vstack([a,between,b])
            chain = chain[np.r_[True,abs(np.diff(chain[:,1]))>1e-7]]
            pieces.append(np.stack((np.broadcast_to(c,chain[:-1].shape),chain[:-1],chain[1:]),1))
    return np.concatenate(pieces).reshape(-1,6)


def window_fit(data):
    # Side elevation from the supplied museum views: the forward jamb rakes
    # back at the sill, the rear jamb is almost vertical. Keep the seal and
    # both faces of the glass on the very same aperture.
    x,y,z = data[:,:3].T
    mask = (x>5.28)&(x<6.36)&(y>2.26)&(y<3.20)&(abs(z)>1.32)
    x,y,z = data[mask,:3].T
    x = np.array(x,copy=True)
    height = np.clip((y-2.46)/.652,0,1)
    front = smoothstep((x-5.56)/.42)
    falloff = (smoothstep((6.1799-x)/.091)*smoothstep((x-5.28)/.19)*
               smoothstep((y-2.26)/.19))
    delta = -.095*front*(1-height)*falloff
    data[mask,0] = x + delta
    data[mask,2] -= np.sign(z)*(delta*(.13+.075*height))
    return data


def window_latch(wall):
    """Small round fastener on the skin instead of the source diamond."""
    tri = wall.reshape(-1,3,6)
    x,y,z = tri[:,:,:3].mean(1).T
    tri = tri[(x>5.55)&(x<6.66)&(z>1.2)&(y>2.15)&(y<3.26)].astype(float)
    m = (tri[:,1:,:2]-tri[:,:1,:2])
    good = abs(np.linalg.det(m))>1.e-10
    tri,inv = tri[good],np.linalg.inv(m[good])

    def seat(xy,depth):
        q = np.einsum('ijk,jkl->ijl',xy[:,None,:]-tri[None,:,0,:2],inv)
        bary = np.concatenate((1-q.sum(2,keepdims=True),q),2)
        j = bary.min(2).argmax(1)
        w = bary[np.arange(len(xy)),j]
        assert w.min()>-.001,xy[w.min(1).argmin()]
        p = np.einsum('ij,ijk->ik',w,tri[j])
        p[:,3:] = unit(p[:,3:])
        p[:,2] += depth
        return p

    angles = np.linspace(0,np.pi*2,21)
    circle = np.column_stack((np.cos(angles),np.sin(angles)))
    center = np.array([6.128,2.822])
    p = seat(center+circle*.010,.001)
    q = seat(center+circle*.007,.003)
    rim = np.stack((p[:-1],p[1:],q[1:],p[:-1],q[1:],q[:-1]),1)
    cap = np.stack((q[:-1],q[1:],np.tile(seat(center[None],.003),(20,1))),1)
    patch = np.vstack((rim.reshape(-1,3,6),cap))
    return np.vstack((patch,patch[:,::-1]*[1,1,-1,1,1,-1])).reshape(-1,6)


def fit_cab(doc,blocks):
    f = Assembly(doc,blocks)
    for name,code,rough,metal in [
        ('PantoSteel','39474b',.33,.78),('PantoAlloy','a6afb0',.28,.76),
        ('PantoCeramic','c9cec4',.26,.15),('PantoBushing','293337',.52,.06),
        ('EndSocket','bb261a',.28,.23),('EndRing','92928c',.30,.76),
        ('EndRubber','202322',.66,.03),('EndCeramic','cdd2ce',.30,.2),
        ('GangwayRubber','141617',.70,.02),('GangwayRib','252728',.60,.03),
        ('EndDoorPanel','606a6d',.63,.06),('EndDoorKick','08778b',.52,.18),
        ('DoorEdge','555d60',.46,.35),('EndMount','858a8a',.55,.32),
        ('EndEquipmentBox','202322',.73,.04),
        ('EndEquipmentFace','111415',.78,.02)]:
        rgb = np.frombuffer(bytes.fromhex(code),dtype=np.uint8).astype(float)/255
        linear = np.where(rgb<.04045,rgb/12.92,((rgb+.055)/1.055)**2.4)
        f.material(dict(name=name,pbrMetallicRoughness=dict(
            baseColorFactor=linear.tolist()+[1.],roughnessFactor=rough,metallicFactor=metal)))
    with np.load(HERE/'star_surfaces.npz') as surfaces:
        shell(f,surfaces)
        rounded_door(f)
        logo(f,surfaces['body'])
        collector(f)
        end_fittings(f)
        f.textures([('DJJ2_perforation',surfaces['perforation'].tobytes()),
                    ('RoofSlots',slots()),('StarLogo',(HERE/'china_star.png').read_bytes())])
