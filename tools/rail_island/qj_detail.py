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
