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
        for key,vec in (('POSITION',data[:,:3]), ('NORMAL',data[:,3:6]),
                        ('TEXCOORD_0',data[:,6:8]), ('TANGENT',data[:,8:12])):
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
            # The grey strips hovering over the skirt are replaced by the
            # paint's normal map, not another layer of coplanar geometry.
            skirt = (p[:,:,1].max(1)<.96) & (abs(p[:,:,2]).min(1)>1.4)
            data = p[~(flank | end_cap | skirt)].reshape(-1,pwidth)
            if not len(data):
                f.remove((name,))
                continue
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


# Station in the fitted shell; +Z is right as seen looking at the rear.
END_X = -10.60
BELT = 1.38
SILL = 1.015
CROWN = 3.595
COUPLER_Y = .82
POCKET_BOTTOM = .535
POCKET_HALF = .51


def gangway(parts):
    """Sweep a continuous section from the wall over the bead to the jamb."""
    # Each ring is a parallel offset of the same rounded rectangle. The
    # outer and inner returns land at the wall/leaf, not out in free air.
    radius = .195
    half = .64
    arc = np.linspace(0, np.pi/2, 10)
    centers, radial = [], []
    for i, (y, z) in enumerate([(CROWN-radius, half-radius), (CROWN-radius, radius-half),
                                (SILL+radius, radius-half), (SILL+radius, half-radius)]):
        t = arc+i*np.pi/2
        centers.extend([(y, z)]*len(t))
        radial.extend(zip(np.sin(t), np.cos(t)))
    radial = np.array(radial)
    # (projection, inset), from the outer bead to the inside return.
    section = np.array([
        (0, .012), (.13, .012), (.145, .018), (.16, .018), (.18, .004),
        (.205, 0), (.24, .004), (.26, .014), (.275, .034), (.28, .059),
        (.28, .093), (.276, .108), (.264, .118), (.251, .119),
        (.242, .125), (.237, .139), (.222, .15), (.20, .155), (.01, .155)])
    normals = unit(np.diff(section, axis=0))
    normals = unit(np.vstack((normals[0], normals[:-1]+normals[1:], normals[-1])))
    rings = []
    for (depth, inset), (dx, dr) in zip(section, normals):
        rings.append(np.column_stack((np.full(len(radial), END_X-depth),
                                      centers+(radius-inset)*radial,
                                      np.full(len(radial), -dr), dx*radial)))
    j = np.arange(len(radial))
    k = (j+1) % len(j)
    for i,(a,b) in enumerate(zip(rings, rings[1:])):
        mat = 'GangwayRib' if section[i,1] >= .118 else 'GangwayRubber'
        parts[mat].append(np.stack((a[j],a[k],b[k],a[j],b[k],b[j]),1).reshape(-1,6))


def rounded_door(f):
    """Plain recessed vestibule leaf behind the flexible frame."""
    f.remove(('bellows','diaphragm','clearPane','rubber','endDoor','underframe','knuckle'))

    def panel(name, depth, lo, hi, left, right, material):
        p = np.array([[END_X-depth, y, z, -1., 0, 0]
                      for y,z in [(lo,left),(lo,right),(hi,right),(hi,left)]])
        f.mesh(f.root, name, p[[0,1,2,0,2,3]], material)

    panel('VestibuleDoor', .010, SILL+.12, CROWN-.12, -.52, .52, 'EndDoorPanel')
    panel('VestibuleKick', .012, SILL+.12, BELT, -.52, .52, 'EndDoorKick')
    panel('VestibuleSlideSeam', .012, BELT, CROWN-.12, .423, .428, 'DoorEdge')


def end_fittings(f):
    parts = defaultdict(list)
    gangway(parts)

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
        t = np.linspace(0,1,19)
        weights = np.stack([(1-t)**3,3*t*(1-t)**2,3*t*t*(1-t),t**3],1)
        segments = [weights @ points[i:i+4] for i in range(0,len(points)-1,3)]
        path = np.vstack([segments[0]]+[seg[1:] for seg in segments[1:]])
        tube('EndRubber',path,.012)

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

    # Locate the equipment on its *wall* flanges, not the apparent ends of
    # the projecting plugs in the oblique photograph. Both outboard flanges
    # share a datum. The low inboard bail just clears the turquoise belt.
    left = (BELT+.355, -1.18)
    inner = (BELT+.175, .90)
    outer = (left[0], 1.185)
    for y,z in (left, inner, outer):
        wall = np.array([END_X,y,z])
        for start,end,r,mat in [(0,.020,.094,'EndRing'),(.020,.034,.079,'EndRubber'),
                                (.034,.106,.077,'EndSocket'),(.106,.114,.078,'EndRing'),
                                (.114,.144,.072,'EndSocket')]:
            rod(mat,wall+out*start,wall+out*end,r,20)
        pivot = wall+out*.121+up*.015
        hinge = pivot+up*.058
        rod('EndRing',hinge-across*.029,hinge+across*.029,.011)
        for s in (-1,1):
            lug = pivot+across*.072*s
            rod('EndRing',lug-across*.018,lug+across*.018,.012)
        # Two tangent quarter turns, in the plane of the tilted bail.
        drop = unit(out*.70-up)
        centers = []
        for sign in (-1,1):
            angle = np.linspace(0,np.pi/2,9)
            bend = (pivot + drop*(.157+.019*np.sin(angle[:,None]))
                    + across*sign*(.062+.019*np.cos(angle[:,None])))
            leg = np.vstack((pivot+across*sign*.081,bend))
            centers.extend(leg[::-sign])
        tube('EndSocket',centers,.006,10)

    # The porcelain assembly straddles the blue/white paint break. Both
    # mounting shoes bear on the end sheet, independent of the cable cleat.
    post_z = 1.065
    box([-10.695,2.495,post_z],[.190,.220,.305],'EndMount')
    box([-10.710,2.620,post_z],[.220,.040,.345],'EndCeramic')
    box([-10.690,3.440,post_z],[.180,.100,.256],'EndMount')
    for z in (post_z-.071,post_z+.071):
        rod('EndMount',[-10.724,2.634,z],[-10.724,3.436,z],.028)
        rod('EndCeramic',[-10.724,2.704,z],[-10.724,3.360,z],.056,20)
        for y in (2.706,3.354):
            rod('EndCeramic',[-10.724,y-.017,z],[-10.724,y+.017,z],.063,20)
        rod('EndMount',[-10.712,3.46,z],[-10.712,3.552,z],.022)
    for y in (2.45,2.54):
        for z in (post_z-.096,post_z+.096):
            rod('EndRing',[-10.79,y,z],[-10.81,y,z],.017)

    # Separate wall cleats below the upper assembly. The two branches
    # leave the right cleat together, one returning under the outer plug.
    for sign in (-1,1):
        a = np.array([END_X,2.21,sign*1.231])
        b = np.array([-10.671,2.052,sign*1.231])
        rod('EndCeramic',a,b,.047)
        box([-10.644,2.043,sign*1.231],[.088,.028,.162],'EndMount')
    cable([[-10.645,*left],[-10.66,1.94,-1.18],[-10.66,1.97,-1.224],[-10.66,2.045,-1.224]])
    cable([[-10.646,*inner],[-10.664,1.94,.94],[-10.656,2.032,1.01],[-10.65,2.043,1.18]])
    cable([[-10.66,2.042,1.268],[-10.669,1.915,1.271],[-10.68,1.875,1.405],
           [-10.68,1.681,1.352],[-10.68,1.487,1.299],[-10.67,1.425,1.176],[-10.65,1.49,1.105],
           [-10.63,1.555,1.034],[-10.645,1.603,1.166],[-10.645,*outer]])

    # The projecting coupler shares the vestibule centre plane. The yoke
    # sits in the pocket, with the top of the casting clear of the sill.
    axis = np.array([END_X,COUPLER_Y,0.])
    box(axis-out*.156,[.132,.312,.374],'EndEquipmentBox')
    rod('EndRing',axis-out*.10,axis+out*.295,.108,20)
    box(axis+out*.294,[.085,.256,.258],'EndRing')
    for start,end,r in [(.335,.379,.101),(.379,.444,.073),(.444,.466,.060)]:
        rod('EndRing',axis+out*start,axis+out*end,r,20)
    for sign in (-1,1):
        for side in (-1,1):
            p = axis+out*.335+up*.092*sign+across*.092*side
            rod('EndRing',p,p+out*.028,.020)

    for mat,groups in parts.items():
        f.mesh(f.root,'Rear'+mat,np.vstack(groups),mat)


def skirt_normals():
    """Tangent-space gradients of recessed joints, with no colour stripe."""
    # A 512 texel/m atlas spans the centre skirt. Clamped U continues the
    # horizontal joint over the wheel wells without repeating vertical ones.
    u = (np.arange(4096,dtype=np.float32)+.5)/512 - 5.10
    v = (np.arange(640,dtype=np.float32)+.5)/512 - 1.42

    def valley(d, halfwidth, depth):
        t = np.pi*np.clip(d/halfwidth,-1,1)
        return -depth*.5*(1+np.cos(t))

    vertical = sum(valley(u-x,.007,.003) for x in (-2.12,-.62,.88))
    horizontal = valley(v+.950,.008,.0035)
    fade = smoothstep((-v-.295)/.012)*smoothstep((v+.951)/.011)
    h = horizontal[:,None]+fade[:,None]*vertical
    dv,du = np.gradient(h,1/512)
    normal = unit(np.stack((-du,-dv,np.ones_like(h)),axis=-1))
    rgb = np.rint(127.5*(normal+1)).astype(np.uint8)
    stream = BytesIO()
    Image.fromarray(rgb).save(stream,format='PNG')
    return stream.getvalue()


def skirt_band(f):
    """Carry the cab's lower side section through to the rear end sheet."""
    # The old strips met at y=1.08 but at two different half widths
    # (1.568 and 1.5984 m). Replace both and their old transverse caps;
    # leave the steps, bogie openings and the skirt below the lip intact.
    teal = f.geometry('teal').reshape(-1,3,6)
    x,y,z = teal[:,:,:3].transpose(2,0,1)
    band = ((y.min(1) >= .94) & (y.max(1) > .941) & (y.max(1) <= BELT)
            & (abs(z).max(1) > 1.58))
    old = band & (x.max(1) <= 4.18)
    cab = teal[band & ~old].reshape(-1,6)
    front = np.unique(cab[np.isclose(cab[:,0],4.18) & (cab[:,2] > 1.58)],axis=0)
    assert old.sum() == 198 and len(front) == 6
    rear = front.copy()
    rear[:,0] = END_X
    rear[:,3] = 0
    rear[:,3:] = unit(rear[:,3:])
    rear[0,2] = 1.5975
    # Match each wheel-well corner on the lower edge and use the single
    # long edge of the white wall above. No dangling or overlapping faces.
    middle = ((x.min(1) >= -4.88) & (x.max(1) <= 2.26) & (y.max(1) <= .94)
              & (y.min(1) < .94) & (abs(z).min(1) > 1.35))
    assert middle.sum() == 16
    lower = teal[~old].reshape(-1,6)
    lip = np.unique(lower[(lower[:,0] < 4.179) & np.isclose(lower[:,1],.94)
                          & np.isclose(lower[:,2],rear[0,2]),0])
    assert np.allclose(lip, [END_X,-8.82,-4.88,2.26])
    bottom = np.repeat(rear[:1],len(lip)+1,axis=0)
    bottom[:-1,0] = lip
    bottom[-1] = front[0]
    tris = [[a,b,front[1]] for a,b in zip(bottom[:-1],bottom[1:])]
    tris.append([rear[0],front[1],rear[1]])
    for i in range(1,len(front)-1):
        tris.extend([[rear[i],front[i],front[i+1]],[rear[i],front[i+1],rear[i+1]]])
    side = np.asarray(tris)
    mirror = side[:,::-1]*[1,1,-1,1,1,-1]
    rim = teal[~(old | middle)].reshape(-1,6)
    joint = np.isclose(rim[:,0],4.18) & np.isclose(abs(rim[:,2]),rear[0,2])
    rim[joint,2] = np.sign(rim[joint,2])*front[0,2]
    f.mesh(f.root,'teal',rim)
    painted = np.vstack((side,mirror,teal[middle])).reshape(-1,6)
    uv = np.column_stack(((painted[:,0]+5.10)/8, (1.42-painted[:,1])/1.25))
    # U follows the train, V runs down. Supply the actual tangent frame:
    # the runtime GLB loader's default tangent can point down the side.
    n = painted[:,3:6]
    tangent = unit([1,0,0]-n*n[:,:1])
    f.material(dict(f.d['materials'][f.materials['teal']],name='SkirtEnamel',
                    normalTexture=dict(index=3)))
    f.mesh(f.root,'SkirtPanels',np.column_stack((painted,uv,tangent,-np.sign(n[:,2]))),'SkirtEnamel')

    # The paint boundary is not a crease. Use the same position and
    # smooth normal on both colours, keeping the transverse end face hard.
    body = f.geometry('body')
    for edge in (rear[-1],front[-1]):
        for sign in (-1,1):
            mask = (np.isclose(body[:,0],edge[0]) & np.isclose(body[:,1],BELT)
                    & (body[:,2]*sign > 1.59))
            match = edge*[1,1,sign,1,1,sign]
            body[mask,:3] = match[:3]
            body[mask & (body[:,5]*sign > .5),3:] = match[3:]
    f.mesh(f.root,'body',body)
    return rear[::-1,1:3]


def coupler_pocket(f, belt_profile):
    """Cut the pocket out of the lower end sheet and return all four edges."""
    import shapely as sh
    under = f.geometry('under').reshape(-1,3,6)
    end_cap = np.all(np.abs(under[:,:,0]-END_X)<.0002,axis=1)
    f.mesh(f.root,'under',under[~end_cap].reshape(-1,6))

    profile = belt_profile.tolist()+[(.70,1.5880),(.45,1.5300),(.28,1.4300),(.20,1.3550)]
    sheet = sh.Polygon(profile+[(y,-z) for y,z in reversed(profile)])
    r = .043
    opening = sh.box(POCKET_BOTTOM+r, -POCKET_HALF+r, SILL-r, POCKET_HALF-r).buffer(r,quad_segs=4)
    back = END_X+.218

    def panel(shape,x):
        yz = sh.get_coordinates(sh.constrained_delaunay_triangles(shape)).reshape(-1,4,2)[:,:3]
        p = np.insert(yz,0,x,axis=2)
        flip = np.cross(p[:,1]-p[:,0],p[:,2]-p[:,0])[:,0] > 0
        p[flip] = p[flip,::-1]
        return np.column_stack((p.reshape(-1,3),np.tile([-1.,0.,0.],(len(p)*3,1))))

    f.mesh(f.root,'RearLowerSkin',panel(sheet-opening,END_X),'teal')
    yz = np.array(sh.orient_polygons(opening).exterior.coords)
    a,b = (np.column_stack((np.full(len(yz),x),yz)) for x in (END_X,back))
    tris = np.stack((a[:-1],b[:-1],b[1:],a[:-1],b[1:],a[1:]),1).reshape(-1,3,3)
    normal = unit(np.cross(tris[:,1]-tris[:,0],tris[:,2]-tris[:,0]))
    sides = np.column_stack((tris.reshape(-1,3),normal.repeat(3,axis=0)))
    f.mesh(f.root,'RearEndEquipmentFace',np.vstack((panel(opening,back),sides)),'EndEquipmentFace')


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
        coupler_pocket(f, skirt_band(f))
        end_fittings(f)
        f.textures([('DJJ2_perforation',surfaces['perforation'].tobytes()),
                    ('RoofSlots',slots()),('StarLogo',(HERE/'china_star.png').read_bytes()),
                    ('SkirtRecessNormal',skirt_normals())])
