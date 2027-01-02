"""Offline replacement parts for the QJ locomotive (metres, +X forward)."""
from math import pi, tau
import numpy as np

X, Y, Z = np.eye(3)


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def faces(p, normal):
    """Orient both handed versions against the intended exterior, before export."""
    p = np.asarray(p).reshape(-1, 3, 3)
    n = np.broadcast_to(normal, p.shape)
    out = np.concatenate([p, n], axis=2).astype('<f4')
    cross = np.cross(p[:, 1]-p[:, 0], p[:, 2]-p[:, 0])
    flip = (cross*n.mean(1)).sum(1) < 0
    out[flip] = out[flip, ::-1]
    return out


def strip(a, b, na, nb=None):
    def triangles(u, v):
        return np.stack([u[:-1], u[1:], v[1:], u[:-1], v[1:], v[:-1]], 1).reshape(-1, 3, 3)
    normals = na if np.ndim(na) == 1 else triangles(na, na if nb is None else nb)
    return faces(triangles(a, b), normals)


def fan(center, loop, normal):
    return faces(np.stack([np.broadcast_to(center, loop[:-1].shape), loop[:-1], loop[1:]], 1), normal)


def polar(angles, u=X, v=Y):
    return np.outer(np.cos(angles), u) + np.outer(np.sin(angles), v)


def circle(k, u=X, v=Y):
    d = polar(np.linspace(0, tau, k+1), u, v)
    d[-1] = d[0]
    return d


def lathe(origin, axis, radial, profile):
    # (axial position, radius) ordered from rear to front along the outside.
    rows = []
    for (a, r), (b, s) in zip(profile, profile[1:]):
        left, right = origin+a*axis, origin+b*axis
        if not r:
            rows.append(fan(left, right+s*radial, -axis))
        elif not s:
            rows.append(fan(right, left+r*radial, axis))
        else:
            rows.append(strip(left+r*radial, right+s*radial, unit((b-a)*radial-(s-r)*axis)))
    return np.concatenate(rows)


def handrail(points, radius, bend, sides, steps):
    """Circular tangent fillets and parallel-transported rings, no internal caps."""
    path = np.array(points, float)
    directions = unit(np.diff(path, axis=0))
    rings = [(path[0], directions[0])]
    for p, a, b in zip(path[1:-1], directions[:-1], directions[1:]):
        angle = np.arccos(np.clip(a @ b, -1, 1))
        tangent = p - bend*np.tan(angle/2)*a
        assert (tangent-rings[-1][0]) @ a > 0 and bend > radius
        inward = unit(b-a*(a @ b))
        for t in np.linspace(0, angle, steps+1):
            center = tangent+bend*(np.sin(t)*a+(1-np.cos(t))*inward)
            rings.append((center, np.cos(t)*a+np.sin(t)*inward))
    assert (path[-1]-rings[-1][0]) @ directions[-1] > 0
    rings.append((path[-1], directions[-1]))
    prev = directions[0]
    u = unit(np.cross(prev, np.eye(3)[np.argmin(abs(prev))]))
    parts = []
    for i, (center, axis) in enumerate(rings):
        u = unit(u - (u @ axis)/(1 + prev @ axis)*(prev + axis))
        n = circle(sides, u, np.cross(axis, u))
        loop = center + radius*n
        parts.append(strip(last, loop, normals, n) if i else fan(center, loop, -axis))
        last, normals, prev = loop, n, axis
    parts.append(fan(center, loop, axis))
    return np.concatenate(parts)


def rails(level):
    # Original anchor centres. Sink the lower feet into the beam, and return
    # the short outer grabs into the deflector edge rather than stopping shy.
    sides, steps = [(16, 10), (10, 6), (6, 3)][level]
    paths = [([(6.64,2.41,.56), (6.72,2.41,.53), (6.72,2.41,-.53),
               (6.64,2.41,-.56)], .018, .042)]
    for s in (-1, 1):
        paths.extend([
            ([(6.58,3.058,1.027*s), (7.39,2.34,1.15*s), (7.39,1.42,1.15*s),
              (7.43,1.31,1.04*s), (7.43,1.21,1.04*s)], .024, .094),
            ([(7.405,1.41,1.576*s), (7.51,1.41,1.55*s), (7.51,2.53,1.55*s),
              (7.405,2.53,1.576*s)], .022, .068),
            ([(-8.535,3.35,1.55*s), (-8.63,3.28,1.59*s), (-8.63,2,1.59*s),
              (-8.53,1.3,1.56*s), (-8.47,1.12,1.52*s)], .021, .075),
            ([(1.02,3.82,.86*s), (1.02,4.1,.66*s), (1.02,4.62,.55*s),
              (1.02,4.68,.42*s)], .021, .076),
            ([(-6.09,3.8513,.8593*s), (3.97,3.8513,.8593*s)], .022, .06),
        ])
    return np.concatenate([handrail(p, r, bend, sides, steps) for p, r, bend in paths])


def lamps(level):
    # Revolve about the actual lamp axis, not the locomotive's origin.
    k = (80, 48, 24)[level]
    c = 3.41*Y
    radial = circle(k, Y, Z)
    shell = lathe(c, X, radial, [(6.89,0), (6.89,.135), (6.93,.187), (6.99,.2115),
                                 (7.22,.21825), (7.235,.24), (7.265,.24525)])
    rim = lathe(c, X, radial, [(7.265,.24525), (7.296,.241), (7.31,.2295),
                               (7.314,.221), (7.314,.205), (7.31,.198), (7.30,.196)])
    liner = lathe(c, X, radial, [(7.30,.196), (7.294,.181), (7.294,.157), (7.30,.153)])
    # Shallow convex lens, analytic tangent at each concentric ring.
    lens = []
    last = c + 7.30*X + .153*radial
    normal = unit(X+.36*radial)
    for t in np.linspace(1, 0, (10, 6, 3)[level]+1)[1:]:
        center = c+(7.30+.02754*(1-t*t))*X
        ring = center+.153*t*radial
        n = unit(X+.36*t*radial)
        if t:
            lens.append(strip(last, ring, normal, n))
        else:
            ns = np.stack([normal[:-1], normal[1:], n[:-1]], 1)
            lens.append(faces(np.stack([last[:-1], last[1:], ring[:-1]], 1), ns))
        last, normal = ring, n
    marks, bezels = [], []
    for side in (-1, 1):
        base = 1.09*Y+side*1.36*Z
        ring = circle(k//2, Y, Z)
        bezels.append(lathe(base, X, ring, [(7.466,.082), (7.477,.082), (7.485,.076),
                                            (7.485,.056), (7.479,.052)]))
        marks.append(lathe(base, X, ring, [(7.479,.052), (7.484,.04), (7.487,0)]))
    return shell, rim, liner, np.concatenate(lens), np.concatenate(bezels), *marks


def web(radius, axis, k):
    """Eight elliptical apertures; join each bore to its own 45 degree sector."""
    inner, outer, width = {.75:(.255,.63,.10499), .46:(.207,.3404,.04399),
                           .56:(.224,.4256,.05593)}[radius]
    half, mid = (outer-inner)/2, (inner+outer)/2
    steps = k//8
    t = np.linspace(0, tau, 4*steps+1)
    result = []
    for i in range(8):
        a = (i+.5)*pi/4
        u, v = polar([a, a+pi/2])
        hole = np.outer(mid-half*np.cos(t), u) + np.outer(width*np.sin(t), v)
        toward = np.outer(np.cos(t)/half, u)-np.outer(np.sin(t)/width, v)
        sector = polar(np.linspace(i*pi/4, (i+1)*pi/4, steps+1))
        r = np.linspace(.14 if radius == .75 else .12, radius-.058, steps+1)
        h = steps//2
        frame = np.vstack((sector[h:]*r[0], np.outer(r[1:],sector[-1]),
                           sector[-2::-1]*r[-1], np.outer(r[-2::-1],sector[0]),
                           sector[1:h+1]*r[0]))
        frame[abs(frame)<1e-12] = 0
        hole[-1] = hole[0]
        result.append(strip(frame+.795*axis, hole+.795*axis, axis))
        result.append(strip(hole+.795*axis, hole+.709*axis, unit(toward)))
    return np.concatenate(result)


def balance(axis, angle, span, steps):
    arc = polar(np.linspace(angle-span/2, angle+span/2, steps+1))
    a, b = .745*axis+.68*arc, .835*axis+.68*arc
    chord = unit(arc[0]+arc[-1])
    return np.concatenate([fan(b[0], b[1:], axis), fan(a[0], a[1:], -axis),
                           strip(a, b, arc), strip(a[::steps], b[::steps], -chord)])


def wheelset(number, level, original_steel):
    radius = {1:.46, 7:.56}.get(number, .75)
    driver = radius == .75
    k = (96, 48, 32)[level] if driver else (80, 48, 32)[level]
    radial, small = circle(k), circle(k//2)
    hub = .15 if driver else .13
    steel = [lathe(0*X, Z, small, [(-.684,.085), (.684,.085)])]
    wheel, tread, tyre, caps, back = [], [], [], [], []
    for side in (1, -1):
        axis = Z*side
        tread.append(lathe(0*X, axis, radial, [(.68,radius), (.807,radius), (.815,radius-.008)]))
        tyre.append(lathe(0*X, axis, radial, [(.815,radius-.008), (.815,radius-.06),
                                             (.81,radius-.065), (.68,radius-.065)]))
        back.append(fan(.71*axis, .71*axis+radial*(radius-.065), axis))
        wheel.extend([web(radius, axis, k), fan(.68*axis, .68*axis+radius*radial, -axis),
                      lathe(0*X, axis, small, [(.689,hub), (.853,hub), (.86,hub-.006), (.86,0)])])
        caps.append(lathe(0*X, axis, small, [(.859,hub*.90), (.864,hub*.90),
                                             (.868,hub*.85), (.868,0)]))
        if driver:
            # Preserve the quartering and larger middle driver's balance weight.
            phase = .60840734641 + (pi/2 if side < 0 else 0)
            crank = -.36*polar([phase])[0]
            wheel.extend([balance(axis, phase, 2.5 if number == 4 else 1.9, k//3),
                          lathe(crank, axis, small, [(.709,.13), (.875,.13), (.885,.12), (.885,0)])])
            stop = 1.025 if number == 4 else .959
            steel.append(lathe(crank, axis, circle(k//4), [(.878,.05), (stop,.05), (stop,0)]))
    if number == 4:
        # Keep eccentric arms and return crank hardware; only replace the pins.
        assert len(original_steel) == 200
        steel.extend([original_steel[28:106], original_steel[122:]])
    return dict(wheel=np.concatenate(wheel), steel=np.concatenate(steel), hub=np.concatenate(caps),
                coal=np.concatenate(back), tread=np.concatenate(tread), tyre=np.concatenate(tyre))



def rod_eyes(name, rod, steel, level):
    # Keep shanks and linkage transforms. Rotate the bearing shoulders about
    # the existing crank centres in each rod's own moving coordinate system.
    axis = Z if name.endswith('right') else -Z
    radial = circle((48, 24, 12)[level])
    if name.startswith('main-'):
        assert (len(rod), len(steel)) == (46, 16)
        eye = lathe(0*X, axis, radial, [(.955,0), (.955,.12), (1.011,.12), (1.017,.114), (1.017,0)])
        cap = lathe(0*X, axis, radial, [(1.016,.054), (1.021,.054), (1.021,0)])
        return dict(rod=np.concatenate([rod[:6],eye,rod[34:]]), steel=np.concatenate([cap,steel[4:]]))
    assert (len(rod), len(steel)) == (164, 16)
    eyes, caps = [rod[:24]], []
    for i in range(5):
        center = i*1.6*X
        r = .15 if i in (0,4) else .13
        eyes.append(lathe(center, axis, radial, [(.889,0), (.889,r), (.946,r), (.953,r-.007), (.953,0)]))
        if i != 2:
            caps.append(lathe(center, axis, radial, [(.952,r*.45), (.958,r*.45), (.961,r*.42), (.961,0)]))
    return dict(rod=np.concatenate(eyes), steel=np.concatenate(caps))


def rebuild(d, blocks):
    """Emit three meshes per moving part. The packer folds them into index LODs."""
    nodes = d['nodes']

    def read(node):
        prim, = d['meshes'][node['mesh']]['primitives']
        return np.concatenate([np.frombuffer(blocks[prim['attributes'][key]], '<f4').reshape(-1,3,3)
                               for key in ('POSITION','NORMAL')], axis=2)

    def bake(parent, names, levels):
        for name in levels[0]:
            node = names[name]
            prim, = d['meshes'][node['mesh']]['primitives']
            counts = []
            for level, parts in enumerate(levels):
                rows = parts[name]
                counts.append(len(rows))
                p, n = rows[:,:,:3], rows[:,:,3:]
                cross = np.cross(p[:,1]-p[:,0], p[:,2]-p[:,0])
                assert np.allclose(np.linalg.norm(n,axis=2),1,atol=2e-5)
                assert np.all((cross*n.mean(1)).sum(1)>0), (name,level)
                attrs = prim['attributes'] if not level else {}
                for key, array in [('POSITION',p), ('NORMAL',n)]:
                    if level:
                        attrs[key] = len(blocks)
                        d['accessors'].append(dict(bufferView=len(blocks),componentType=5126,type='VEC3'))
                        d['bufferViews'].append(dict(buffer=0,byteStride=12,target=34962))
                        blocks.append(None)
                    idx = attrs[key]
                    values = array.reshape(-1,3).astype('<f4')
                    d['accessors'][idx].update(count=len(values), min=values.min(0).tolist(), max=values.max(0).tolist())
                    blocks[idx] = values.tobytes()
                if level:
                    parent['children'].append(len(nodes))
                    nodes.append(dict(name=f'Detail{level}_{name}', mesh=len(d['meshes'])))
                    d['meshes'].append(dict(primitives=[dict(mode=4, attributes=attrs, material=prim['material'])]))
            assert counts[0] > counts[1] > counts[2], (name, counts)
        print(parent['name'], [sum(map(len, parts.values())) for parts in levels])

    for parent in nodes.copy():
        name = parent['name']
        children = {nodes[i]['name']:nodes[i] for i in parent.get('children',[])}
        if name == 'body':
            white, black, steel, dark = [read(children[m]) for m in ('white','black','steel','dark')]
            assert (len(white),len(black),len(steel),len(dark)) == (494,428,100,68)
            # After the artwork cut, retain deflector edge trims and running boards.
            trim = white[np.r_[84:96,132:144,350:398]]
            assert np.allclose(white[294:350,:,0],7.476)
            levels = []
            for level in range(3):
                case, rim, liner, lens, markers, left, right = lamps(level)
                levels.append(dict(white=np.concatenate([trim,rails(level),markers]),
                                   black=np.concatenate([black[:128],black[224:],case]),
                                   steel=np.concatenate([steel[:48],steel[76:],liner]),
                                   dark=np.concatenate([dark[:12],dark[24:],left]),
                                   lampHead=lens, lampRim=rim, marker=right))
            bake(parent, children, levels)
        elif name.startswith('wheelset-'):
            steel = read(children['steel'])
            bake(parent, children, [wheelset(int(name.split('-')[1]), i, steel) for i in range(3)])
        elif name.startswith(('coupling-rod-', 'main-rod-')):
            rod, steel = read(children['rod']), read(children['steel'])
            bake(parent, children, [rod_eyes(name, rod, steel, i) for i in range(3)])
        elif name in ('bogie0','bogie2'):
            # The stationary inner backing rings were independently faceted.
            r = .452 if name == 'bogie0' else .552
            levels = []
            for k in (80,48,32):
                ring = circle(k)
                levels.append(dict(tread=np.concatenate([
                    strip(.009*Y+.678*s*Z+r*ring, .009*Y+.678*s*Z+(r-.062)*ring, -s*Z)
                    for s in (-1,1)])))
            bake(parent, children, levels)
