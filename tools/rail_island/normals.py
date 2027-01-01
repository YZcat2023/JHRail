"""Rebuild split normals without welding positions, changing paint or joining rigs."""
from collections import defaultdict

import numpy as np


SKIN = set("""band body silver white blue red orange gold stripe yellow navy teal
roofG roof paint mask cabMask canopy chin chinG lower skirtG dark surround
screenGlass screen cabGlass clearPane lens lampLens lampCover seam seamThin
seamSoft darkSeam gunmetal trim screenRim""".split())


def fair_skin(faces, normals, skin, fan, split, flat, new, area):
    """Fit a local normal field across nonmatching ribbon tessellations.
    Area quadrature downweights narrow paint slivers. Reject samples on
    another plane, beyond a crease or outside the local curvature patch.
    """
    tri = faces[skin]
    samples = (tri + tri.mean(axis=1, keepdims=True))*.5
    samples = samples.reshape(-1, 3)
    ns = np.repeat(normals[skin], 3, axis=0)
    scale = np.repeat(np.minimum(.12, area[skin,0]), 3)
    bins = defaultdict(list)
    for i, cell in enumerate(np.floor(samples/.48).astype(int).tolist()):
        bins[tuple(cell)].append(i)
    pts = faces.reshape(-1, 3)
    jobs = defaultdict(list)
    for idx in np.unique(fan[np.repeat(skin,3)]).tolist():
        if split[idx] or pts[idx,1] < 1.05:
            continue
        jobs[tuple(np.floor(pts[idx]/.48).astype(int))].append(idx)
    field = new.copy()
    for (x,y,z), indices in jobs.items():
        nearby = [i for a in (-1,0,1) for b in (-1,0,1) for c in (-1,0,1)
                  for i in bins.get((x+a,y+b,z+c), ())]
        if not nearby:
            continue
        n, p, s = ns[nearby], samples[nearby], scale[nearby]
        for start in range(0, len(indices), 64):
            idx = indices[start:start+64]
            delta = p[None,:,:] - pts[idx,None,:]
            d2 = np.einsum("ijk,ijk->ij",delta,delta)
            off = np.einsum("ijk,jk->ij",delta,n)
            cos = np.einsum("ik,jk->ij",new[idx],n)
            w = s * np.exp(-d2/.068 - (off/.042)**2 - (1-cos)*11)
            w[(cos<.87)|(d2>.48**2)] = 0
            fit = np.einsum("ij,jk->ik",w,n) + .004*new[idx]
            field[idx] = fit / np.linalg.norm(fit,axis=1,keepdims=True)
    proposal = field[fan]
    reject = np.unique(fan[(proposal*flat).sum(axis=1)<.65])
    keep = ~np.isin(fan, reject) & ~split[fan]
    new[keep] = proposal[keep]


def smooth_fans(faces, original, cutoff, skin):
    """Use welded IDs only to find oppositely traversed manifold edges.
    Separate normal fans at sharp corners; use corner angles, not triangle
    counts, so clipping the skin into different coloured ribbons is neutral.
    """
    count = len(faces)
    ids = np.unique(np.round(faces.reshape(-1, 3), 5), axis=0,
                    return_inverse=True)[1].reshape(count, 3)
    v = np.roll(faces, -1, axis=1) - faces
    u = np.roll(faces, 1, axis=1) - faces
    cross = np.cross(v, u)
    area = np.linalg.norm(cross, axis=2)
    angles = np.arctan2(area, (u*v).sum(axis=2))
    norms = original[:, 0].copy()
    norms /= np.linalg.norm(norms, axis=1, keepdims=True)
    assert np.isfinite(norms).all()
    links = defaultdict(list)
    for i, tri in enumerate(ids.tolist()):
        for k in range(3):
            a, b = tri[k], tri[(k+1) % 3]
            if a != b:
                links[min(a,b), max(a,b)].append((i, k, a < b))
    parent = list(range(3*count))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    sharp = []
    limit = np.cos(np.radians(cutoff))
    for adjacent in links.values():
        if len(adjacent) != 2:
            continue
        (i, p, fwd), (j, q, rev) = adjacent
        if rev == fwd:
            continue
        dot = norms[i] @ norms[j]
        if dot < limit:
            sharp.extend([(3*i+p, 3*j+(q+1)%3), (3*i+(p+1)%3, 3*j+q)])
            continue
        for a, b in ((3*i+p, 3*j+(q+1)%3), (3*i+(p+1)%3, 3*j+q)):
            parent[root(a)] = root(b)
    # The original paint cutter emits T junctions and tiny sliver triangles.
    # Match adjacent paint corners within 0.25 mm, not just identical edges.
    # Never join two points on opposing sides of a sharp edge.
    buckets = defaultdict(list)
    for i in np.flatnonzero(skin).tolist():
        for k in range(3):
            corner = 3*i+k
            buckets[tuple(np.rint(faces[i,k]*4000).astype(int))].append(corner)
    for group in buckets.values():
        for index, a in enumerate(group):
            for b in group[:index]:
                if root(a) != root(b) and norms[a//3] @ norms[b//3] > .91:
                    parent[root(a)] = root(b)
    fan = np.array([root(i) for i in range(3*count)])
    weights = (norms[:, None, :] * angles[:, :, None]).reshape(-1, 3)
    sums = np.zeros_like(weights)
    np.add.at(sums, fan, weights)
    new = sums[fan]
    mag = np.linalg.norm(new, axis=1)
    assert np.all(mag > 1e-10)
    new /= mag[:, None]
    # Never let a smooth fan wrap past a crease or into a back-facing normal.
    flat = np.repeat(norms, 3, axis=0)
    split = np.zeros(len(new), bool)
    for a, b in sharp:
        if fan[a] == fan[b]:
            split[fan[a]] = True
    split[fan[(new * flat).sum(axis=1) < .65]] = True
    new[split[fan]] = flat[split[fan]]
    if skin.any():
        fair_skin(faces, norms, skin, fan, split, flat, new, area)
    assert np.all((new*flat).sum(axis=1) > .64)
    return new.reshape(faces.shape).astype("<f4")


def smooth(d, blocks, model):
    # Each parent (body, door, pantograph link or bogie) is a separate
    # coordinate space. Do NOT smooth against a coincident moving part.
    for parent in d["nodes"]:
        arrays, skin = [], []
        for child in parent.get("children", []):
            n = d["nodes"][child]
            if "mesh" not in n:
                continue
            assert not set(n).intersection(("rotation","translation","scale","matrix"))
            p, = d["meshes"][n["mesh"]]["primitives"]
            attrs = p["attributes"]
            arrays.append((attrs["POSITION"], attrs["NORMAL"]))
            surfaces = SKIN
            if model == "cr450af":
                surfaces = SKIN | {"silverShade", "frameSilver", "paneRim", "crownLamp"}
            elif model in ("crh3c","crh380d"):
                surfaces = SKIN | {"collar", "hatchSeam", "darkField", "border", "seamDark"}
            on_skin = parent["name"].startswith("proc-") and n["name"] in surfaces
            skin.extend([on_skin]*(d["accessors"][attrs["POSITION"]]["count"]//3))
        if not arrays:
            continue

        def gather(k):
            data = [np.frombuffer(blocks[a[k]], "<f4") for a in arrays]
            return np.concatenate(data).reshape(-1,3,3).astype(float)

        pos, old = gather(0), gather(1)
        # Preserve the folded panels of the wagon; 8-sided cylinders on
        # the running gear need a wider crease threshold than sheet metal.
        cutoff = 52 if parent["name"].startswith("bogie") else (32 if model=="c70-wagon" else 41)
        new = smooth_fans(pos, old, cutoff, np.array(skin)).reshape(-1, 3)
        start = 0
        for _, ai in arrays:
            a = d["accessors"][ai]
            vec = new[start:start+a["count"]]
            a.update(min=vec.min(0).tolist(), max=vec.max(0).tolist())
            blocks[ai] = vec.tobytes()
            start += len(vec)
        assert start == len(new)
