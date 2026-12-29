"""Large shapes for the middle distance: rock carved into fins by the wind, steps of basalt columns, slabs of ice pushed up
on end. Made as solids (inside is less than zero), turned into meshes, thinned out, and lit once for the hollows.

usage: python outcrops.py <out_dir> <work_dir> [preview]

assets/scatter/outcrops.glb   fin0..2, ledge0..2, slab0..2, each also as _lo. In metres, standing on y = 0, some of it below.
data/outcrops.json            how big each of them is, and the boxes one runs into: middle and half the size, in the game's axes
Vertex colour: R = the second material (hard layers of a fin, rust on a column, a fresh break in the ice), A = ambient occlusion.
shaders/outcrop.gdshader paints them with the ground they stand on.
"""
import sys, os, math, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import cv2
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from scipy import ndimage as ndi
from scipy.spatial import Voronoi
import lib


# ------------------------------------------------------------------ solids on a grid
class Grid:
    def __init__(g, lo, hi, step):
        g.lo, g.step = np.array(lo, float), step
        g.n = tuple(int(math.ceil((b - a) / step)) + 1 for a, b in zip(lo, hi))
        ax = [a + np.arange(n) * step for a, n in zip(lo, g.n)]
        g.x, g.y, g.z = np.meshgrid(*ax, indexing='ij')

    def noise(g, size, seed, stretch=(1, 1, 1)):
        """Smooth, about 1 up and down, with features of this many metres."""
        r = np.random.default_rng(seed)
        s = [max(size * k / g.step / 2.6, .6) for k in stretch]
        a = ndi.gaussian_filter(r.standard_normal(g.n), s, mode='reflect')
        return a / a.std()

    def mesh(g, f):
        """Naive surface nets: one point in every cell the surface runs through."""
        s = f < 0
        nx, ny, nz = (k - 1 for k in g.n)
        cs = np.zeros((nx, ny, nz), np.int8)
        for i in (0, 1):
            for j in (0, 1):
                for k in (0, 1):
                    cs += s[i:i + nx, j:j + ny, k:k + nz]
        act = (cs > 0) & (cs < 8)
        ids = -np.ones((nx, ny, nz), np.int64); ids[act] = np.arange(act.sum())
        c = np.argwhere(act)
        acc = np.zeros((len(c), 3)); cnt = np.zeros(len(c))
        for ax in range(3):
            o = [a for a in range(3) if a != ax]
            for p in (0, 1):
                for q in (0, 1):
                    a = c.copy(); a[:, o[0]] += p; a[:, o[1]] += q
                    b = a.copy(); b[:, ax] += 1
                    fa, fb = f[tuple(a.T)], f[tuple(b.T)]
                    m = (fa < 0) != (fb < 0)
                    t = np.where(m, fa / np.where(m, fa - fb, 1), 0)
                    v = (a - c).astype(float); v[:, ax] += t
                    acc[m] += v[m]; cnt[m] += 1
        v = (c + acc / cnt[:, None]) * g.step + g.lo
        quads = []
        for ax in range(3):
            o = [(ax + 1) % 3, (ax + 2) % 3]
            hi = [slice(None)] * 3; lo_ = [slice(None)] * 3
            hi[ax] = slice(1, None); lo_[ax] = slice(None, -1)
            a, b = s[tuple(lo_)], s[tuple(hi)]
            e = np.argwhere(a != b)
            ok = np.all([(e[:, k] > 0) & (e[:, k] < g.n[k] - 1) for k in o], 0)
            e = e[ok]
            out = a[tuple(e.T)]
            q = []
            for d0, d1 in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
                k = e.copy(); k[:, o[0]] += d0; k[:, o[1]] += d1
                q.append(ids[tuple(k.T)])
            q = np.stack(q, 1)
            q[~out] = q[~out][:, ::-1]
            quads.append(q)
        q = np.vstack(quads)
        return v, q[(q >= 0).all(1)]

    def at(g, a, p):
        return ndi.map_coordinates(a, ((p - g.lo) / g.step).T, order=1, mode='nearest')

    def normals(g, f, p):
        e = g.step * .8
        n = np.stack([g.at(f, p + d * e) - g.at(f, p - d * e) for d in np.eye(3)], 1)
        return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-9)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ carved by wind: long, blunt towards it, cut in below
def strata(z, seed, thick=(.28, .85)):
    """Layers, hard ones standing out: about -1 to 1, flat on top and rounded below."""
    r = np.random.default_rng(seed)
    out = np.zeros_like(z); hard = np.zeros_like(z)
    a = -3.0
    while a < 12:
        t = r.uniform(*thick)
        k = (z >= a) & (z < a + t)
        u = (z[k] - a) / t
        h = r.uniform(-1, 1)
        out[k] = h * .75 + .35 * np.sqrt(np.clip(1 - (1 - u) ** 2, 0, 1)) - .15
        hard[k] = h
        a += t
    return out, hard


def fin(kind, seed):
    L, W, H = ((15.0, 4.2, 5.4), (6.4, 4.6, 6.4), (12.0, 3.6, 3.6))[kind]
    g = Grid((-L * .5 - .8, -W * .5 - 1.2, -.7), (L * .5 + .8, W * .5 + 1.2, H + .7), (.13, .11, .115)[kind])
    t = np.clip(g.x / L + .5, 0, 1)                                    # 0 at the blunt end the wind meets
    bend = .35 * np.sin(g.x * .33 + seed)
    y = g.y - bend * (kind != 1)
    lay, hard = strata(g.z + .05 * g.x + .06 * g.noise(3.5, seed + 1), seed)
    plan = np.clip(t / .16, 0, 1) ** .55 * np.clip((1 - t) / .75, 0, 1) ** .75
    if kind == 1:                                                      # a block on a neck
        r = np.hypot(g.x / (L * .5), g.y / (W * .5))
        neck = 1 - .52 * np.exp(-((g.z - 1.9) / 1.15) ** 2) - .14 * np.exp(-((g.z - 4.3) / .35) ** 2)
        neck *= 1 - .75 * smooth(4.9, 6.5, g.z) ** 1.5
        neck *= 1 + .25 * smooth(.7, -.4, g.z)
        f = (r - neck - .055 * lay * smooth(.2, .9, g.z)) * W * .42
        f = np.maximum(f, g.z - H + .25 * g.noise(1.6, seed + 2))
    else:
        top = H * (np.clip(t / .20, 0, 1) ** .6 * (1 - .62 * smooth(.25, 1.0, t))) * (1 + .07 * g.noise(3.0, seed + 3))
        if kind == 2:                                                  # worn through in the middle
            top -= 1.9 * np.exp(-((g.x - .8) / .75) ** 2)
        up = np.clip(g.z / np.maximum(top, .3), 0, 1.2)
        w = W * .5 * plan * (1 - .42 * up ** 1.8)
        w *= 1 - .24 * np.exp(-((g.z - .55) / .5) ** 2) + .16 * smooth(.35, -.5, g.z)
        w += .20 * lay * smooth(.1, .8, g.z) * np.clip(plan * 1.6, 0, 1)
        f = np.maximum((np.abs(y) - w) * .85, (g.z - top) * .7)
    f = f + .085 * g.noise(.9, seed + 4, (2.6, .8, .55)) + .035 * g.noise(.42, seed + 5)
    return g, f, smooth(.1, .75, hard)


# ------------------------------------------------------------------ basalt: columns side by side, broken off at all heights
def cells(p):
    """The polygon of every point that is closed, corners in turn."""
    vo = Voronoi(p)
    out = {}
    for i, r in enumerate(vo.point_region):
        c = vo.regions[r]
        if c and -1 not in c:
            q = vo.vertices[c]
            m = q.mean(0)
            q = q[np.argsort(np.arctan2(*(q - m).T[::-1]))]
            keep = np.hypot(*(q - np.roll(q, 1, 0)).T) > .10             # no corners closer than that
            if keep.sum() > 3:
                out[i] = q[keep]
    return out


def shrink(q, by):
    """Every side moved inwards."""
    n = len(q)
    e = np.roll(q, -1, 0) - q
    t = np.stack([-e[:, 1], e[:, 0]], 1) / np.hypot(*e.T)[:, None]       # to the inside
    o = q + t * by
    out = []
    for i in range(n):
        j = (i - 1) % n
        m = np.array([e[j], -e[i]]).T
        if abs(np.linalg.det(m)) < 1e-6:
            out.append(o[i])
        else:
            out.append(o[j] + e[j] * np.linalg.solve(m, o[i] - o[j])[0])
    return np.array(out)


def ledge(kind, seed):
    A, B, H = ((8.4, 4.6, 2.3), (4.8, 4.2, 1.6), (6.4, 3.0, 3.4))[kind]
    size = (1.06, .92, .84)[kind]
    r = np.random.default_rng(seed)
    p = np.array([((i + .5 * (j % 2)) * size - A * .75, j * size * .87 - B * .75) for j in range(int(B * 1.5 / size / .87) + 2) for i in range(int(A * 1.5 / size) + 2)])
    p = p + r.normal(0, size * .15, (len(p), 2))
    u = np.hypot(p[:, 0] / (A * .5), p[:, 1] / (B * .5))
    v = p[:, 1] / (B * .5)
    if kind == 0:                                                      # steps down to one side
        h = H * np.clip(1.05 - .55 * (v + .45) - .35 * np.abs(p[:, 0] / (A * .5)) ** 2, .10, 1)
    elif kind == 1:
        h = H * np.clip(1.1 - .85 * u ** 1.5, .10, 1)
    else:                                                              # a wall
        h = H * np.clip(1.0 - .85 * np.abs(v) ** 1.6 - .25 * (p[:, 0] / (A * .5)) ** 2, .10, 1)
    h = np.round(h / (H * .16)) * H * .16 + r.normal(0, .08, len(p))
    on = u < 1.0 + r.uniform(-.12, .06, len(p))
    lean = np.array([.03, .16 if kind == 2 else .04])
    hi, lo = [], []                                                     # corners, faces, second colour
    for i, q in cells(p).items():
        if not on[i] or np.hypot(*(q - p[i]).T).max() > size * 1.4:
            continue
        tilt = r.normal(0, .10, 2)
        rust = float(smooth(.62, .95, r.random()))
        z = lambda c: h[i] + (c - p[i]) @ tilt
        wide = shrink(q, .018); cap = shrink(q, .018 + r.uniform(.045, .085))
        low = -.8
        for want, rings in ((hi, [(wide, None), (wide, .062), (cap, 0.)]), (lo, [(wide, None), (wide, 0.)])):
            rows = [np.column_stack([c, np.full(len(c), low) if d is None else z(c) - d]) for c, d in rings]
            n = len(q)
            vs = np.vstack(rows)
            vs[:, :2] += lean * vs[:, 2:3]
            fs = [(k * n + a, k * n + (a + 1) % n, (k + 1) * n + (a + 1) % n, (k + 1) * n + a) for k in range(len(rows) - 1) for a in range(n)]
            fs.append(tuple((len(rows) - 1) * n + a for a in range(n)))
            want.append((vs, fs, rust))
    return hi, lo


def build_columns(name, parts):
    obs = []
    for lod, cols in enumerate(parts):
        vs, fs, rs, k = [], [], [], 0
        for v, f, rust in cols:
            vs.append(v); fs += [tuple(a + k for a in t) for t in f]; rs.append(np.full(len(v), rust)); k += len(v)
        v, rust = np.vstack(vs), np.concatenate(rs)
        ob = lib.new_obj(name + ('_lo' if lod else ''), v, fs, False)
        md = ob.modifiers.new('t', 'TRIANGULATE')
        lib.modifier_apply(ob, md)
        me = ob.data
        t = np.array([list(w.vertices) for w in me.polygons])
        nl = np.array([w.normal for w in me.polygons]); mid = np.array([w.center for w in me.polygons])
        # light and rust per corner: the faces are flat
        at = np.repeat(v[t] * .72 + mid[:, None] * .28, 1, 0).reshape(-1, 3)
        ao = occlusion(at, np.repeat(nl, 3, 0), t, v, 40, 3.0)
        c = me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER')
        c.data.foreach_set('color', np.stack([rust[t.ravel()], np.zeros(len(ao)), np.zeros(len(ao)), ao], 1).astype(np.float32).ravel())
        me.color_attributes.active_color = c
        obs.append(ob)
    print(f'{name}: {np.ptp(v[:, 0]):.1f} x {np.ptp(v[:, 1]):.1f} x {v[:, 2].max():.1f} m, {len(parts[0])} columns, {[lib.tris(o) for o in obs]} triangles', flush=True)
    return obs


# ------------------------------------------------------------------ ice: plates on end, leaning on each other
def slab(kind, seed):
    r = np.random.default_rng(seed)
    #        x    y    turn tilt  long wide thick up
    plates = ([(-.7, .1, 12, 52, 6.4, 4.6, 1.05, 1.1), (1.7, -.4, -24, 31, 5.0, 3.6, .85, .55), (-.2, -2.0, 70, 18, 2.8, 2.2, .6, .1)],
              [(0, 0, 0, 38, 5.6, 4.4, 1.15, .75), (1.9, 1.3, 55, 14, 2.2, 1.9, .55, .1)],
              [(-1.3, .5, 20, 33, 2.9, 2.3, .55, .45), (.7, -.6, -40, 47, 3.1, 2.1, .5, .6), (1.6, 1.2, 100, 24, 2.4, 1.8, .5, .3), (-.5, -1.7, 200, 40, 2.0, 1.6, .42, .35)])[kind]
    lim = (4.4, 3.6, 3.2)[kind]
    g = Grid((-lim, -lim, -.7), (lim, lim, (5.4, 3.9, 3.1)[kind]), (.12, .095, .085)[kind])
    f = np.full(g.n, 9.0); fresh = np.zeros(g.n)
    for i, (px, py, turn, tilt, long, wide, thick, up) in enumerate(plates):
        a, b = math.radians(turn), math.radians(tilt)
        ex = np.array([math.cos(a) * math.cos(b), math.sin(a) * math.cos(b), math.sin(b)])
        ey = np.array([-math.sin(a), math.cos(a), 0])
        ez = np.cross(ex, ey)
        q = [g.x - px, g.y - py, g.z - up]
        u, v, w = (sum(q[k] * e[k] for k in range(3)) for e in (ex, ey, ez))
        w = w + .10 * g.noise(2.6, seed + 11 + i) + .015 * u * u / long
        n = r.integers(5, 8)
        ang = np.sort((np.arange(n) + r.uniform(-.30, .30, n)) / n * 2 * math.pi)
        s = np.full(g.n, -9.0)
        for t in ang:
            lean = r.uniform(-.28, .28)
            c, si = math.cos(t), math.sin(t)
            reach = 1 / math.hypot(c / (long * .5), si / (wide * .5)) * r.uniform(.80, 1.04)
            s = np.maximum(s, (u * c + v * si - reach + w * lean) / math.hypot(1, lean))
        s = s + .05 * g.noise(.7, seed + 31 + i, (1, 1, .5))
        flat = np.abs(w) - thick * .5
        solid = np.maximum(s, flat)
        solid = np.maximum(solid, (s + flat + .11) * .707)                 # the edge has chipped off
        near = solid < f
        f = np.where(near, solid, f)
        fresh = np.where(near, smooth(-.07, .05, s - flat) + (w < 0) * .55, fresh)
    f = f + .018 * g.noise(.5, seed + 50)
    return g, f, np.clip(fresh, 0, 1)


# ------------------------------------------------------------------ meshes
def occlusion(v, n, tris_, verts, rays=56, far=5.0):
    tree = BVHTree.FromPolygons([tuple(p) for p in verts], [tuple(t) for t in tris_])
    r = np.random.default_rng(5)
    d = r.standard_normal((rays, 3)); d /= np.linalg.norm(d, axis=1, keepdims=True)
    out = np.zeros(len(v))
    for i in range(len(v)):
        o = Vector(v[i] + n[i] * .05)
        w = hit = 0.0
        for k in d:
            c = float(k @ n[i])
            if c <= 0:
                k, c = -k, -c
            w += c
            if o.z + k[2] * far < 0 and k[2] < 0:                       # the ground takes half of what comes from below
                hit += c * .5
                continue
            q = tree.ray_cast(o, Vector(k), far)
            if q[0] is not None:
                hit += c * (1 - .5 * q[3] / far)
        out[i] = 1 - hit / w
    return np.clip(out * 1.12, .12, 1)


def build(name, made, tris, crease):
    g, f, second = made
    v, q = g.mesh(f)
    dense = v
    obs = []
    for lod, count in ((0, tris[0]), (1, tris[1])):
        ob = lib.new_obj(name + ('_lo' if lod else ''), v, q, True)
        md = ob.modifiers.new('d', 'DECIMATE'); md.ratio = count / (2 * len(q)); md.use_collapse_triangulate = True
        lib.modifier_apply(ob, md)
        me = ob.data
        # nothing that lies wholly below the ground
        bm = bmesh.new(); bm.from_mesh(me)
        bmesh.ops.delete(bm, geom=[p for p in bm.faces if max(w.co.z for w in p.verts) < -.42], context='FACES')
        bmesh.ops.dissolve_degenerate(bm, dist=1e-3, edges=bm.edges)
        bm.to_mesh(me); bm.free(); me.validate()
        p = np.array([w.co for w in me.vertices])
        n = g.normals(f, p)
        t = np.array([list(w.vertices) for w in me.polygons])
        ao = occlusion(p, n, t, p)
        r = g.at(second, p)
        c = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT')
        c.data.foreach_set('color', np.stack([r, np.zeros(len(p)), np.zeros(len(p)), ao], 1).astype(np.float32).ravel())
        me.color_attributes.active_color = c
        for w in me.polygons:
            w.use_smooth = True
        if crease:                                                       # flat faces, sharp edges
            lib.auto_smooth(ob, crease)
        else:                                                            # what thinning has taken away stays in the normals
            me.normals_split_custom_set_from_vertices([tuple(k) for k in n])
        obs.append(ob)
    lo, hi = dense.min(0), dense.max(0)
    print(f'{name}: {hi[0] - lo[0]:.1f} x {hi[1] - lo[1]:.1f} x {hi[2]:.1f} m, {[lib.tris(o) for o in obs]} triangles', flush=True)
    return obs


def solid(ob, cell=1.9):
    """What of it is in the way, as upright boxes on a grid. Where it is hollow below, one box for the foot and one for
    what hangs over it."""
    v = np.array([w.co for w in ob.data.vertices])
    tree = BVHTree.FromPolygons([tuple(p) for p in v], [tuple(w.vertices) for w in ob.data.polygons])
    (x0, y0), (x1, y1) = v[:, :2].min(0), v[:, :2].max(0)
    nx, ny = max(round((x1 - x0) / cell), 1), max(round((y1 - y0) / cell), 1)
    m = 7
    top, low, foot = (np.full((nx * m, ny * m), np.nan) for _ in range(3))
    for i in range(nx * m):
        for j in range(ny * m):
            x, y = x0 + (i + .5) / (nx * m) * (x1 - x0), y0 + (j + .5) / (ny * m) * (y1 - y0)
            z, faces = 30.0, []
            while len(faces) < 12:
                q = tree.ray_cast(Vector((x, y, z)), Vector((0, 0, -1)))
                if q[0] is None:
                    break
                faces.append((q[0].z, q[1].z > 0)); z = q[0].z - .02
            if not faces or faces[0][0] < .3:
                continue
            top[i, j] = faces[0][0]; low[i, j] = -.6; foot[i, j] = 0
            for (za, ua), (zb, ub) in zip(faces, faces[1:]):             # out at the bottom, in again further down
                if not ua and za > 1.6 and (ub or zb < 0) and za - zb > 1.2:
                    low[i, j], foot[i, j] = za, max(zb, 0)
            if len(faces) == 2 and not faces[1][1] and faces[1][0] > 1.6:
                low[i, j], foot[i, j] = faces[1][0], 0
    out = []

    def add(i, j, on, d, h):
        a, b = np.where(on)
        xa, xb = x0 + (i + a.min() / m) * (x1 - x0) / nx, x0 + (i + (a.max() + 1) / m) * (x1 - x0) / nx
        ya, yb = y0 + (j + b.min() / m) * (y1 - y0) / ny, y0 + (j + (b.max() + 1) / m) * (y1 - y0) / ny
        out.append([round(float(k), 2) for k in ((xa + xb) / 2, (h + d) / 2, -(ya + yb) / 2, (xb - xa) / 2, (h - d) / 2, (yb - ya) / 2)])

    for i in range(nx):
        for j in range(ny):
            t, l, f = (k[i * m:i * m + m, j * m:j * m + m] for k in (top, low, foot))
            on = ~np.isnan(t)
            if on.mean() < .3:
                continue
            h = float(np.percentile(t[on], 65))
            over = on & (l > 0)
            if over.sum() > .5 * on.sum():
                add(i, j, on, float(np.median(l[over])), h)
                under = on & ((l < 0) | (f > .3))
                if under.sum() > 2:
                    add(i, j, under, -.6, float(np.median(np.where(l < 0, 2.0, f)[under])))
            elif h > .3:
                add(i, j, on, -.6, h)
    return {'size': [round(float(k), 2) for k in (x1 - x0, v[:, 2].max(), y1 - y0)], 'solid': out}


def main():
    out, work = sys.argv[1:3]
    os.makedirs(work, exist_ok=True)
    lib.reset()
    obs = []
    for i in range(3):
        obs += build(f'fin{i}', fin(i, 21 + 7 * i), ((1500, 260), (1100, 220), (1100, 220))[i], 0)
    for i in range(3):
        obs += build_columns(f'ledge{i}', ledge(i, 60 + 5 * i))
    for i in range(3):
        obs += build(f'slab{i}', slab(i, 80 + 5 * i), ((900, 220), (600, 160), (900, 220))[i], 34)
    if 'preview' in sys.argv:
        for o in obs:
            o.hide_render = True
        for i, o in enumerate(obs):
            o.hide_render = False
            lib.preview(f'{work}/{o.name}.png', (0, 0, 1.6 if 'fin' in o.name else .9), 22 if 'fin' in o.name else 13, 30, 9, (520, 340), 12, 40, True, (28, -60), 0.0)
            o.hide_render = True
        for o in obs:
            o.hide_render = False
            o.data.materials.clear()
    lib.export(out + '/outcrops.glb', obs)
    with open(os.path.join(out, '../../data/outcrops.json'), 'w') as f:
        f.write('{\n' + ',\n'.join(f'  "{o.name}": {json.dumps(solid(o))}' for o in obs if not o.name.endswith('_lo')) + '\n}\n')


main()
