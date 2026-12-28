"""Buildings, landmarks, relics and resources. props.py <out_dir> <work_dir> <name|all> [preview]
Everything here uses vertex colours: crisp at any distance, almost no memory."""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
import bpy, bmesh
import numpy as np
from mathutils import Vector, noise

OUT, WORK, WHICH = sys.argv[1], sys.argv[2], sys.argv[3]
PREVIEW = len(sys.argv) > 4
os.makedirs(WORK, exist_ok=True)

WHITE = (0.86, 0.87, 0.88); LIGHT = (0.70, 0.72, 0.74); GREY = (0.42, 0.44, 0.47); DARK = (0.13, 0.14, 0.16); ORANGE = (0.93, 0.42, 0.08)
CONCRETE = (0.60, 0.59, 0.57); ASPHALT = (0.23, 0.235, 0.245); GOLD = (0.85, 0.62, 0.22); STEEL = (0.62, 0.64, 0.67); GLASS = (0.05, 0.08, 0.11)
SOLAR = (0.05, 0.08, 0.20); RED = (0.75, 0.10, 0.07); BLUE = (0.10, 0.25, 0.60); FOIL = (0.80, 0.55, 0.20)
COOL = (0.75, 0.90, 1.0); WARM = (1.0, 0.72, 0.40); CYAN = (0.25, 0.85, 1.0)


def V(ob, rgb, rough=0.6, metal=0.0, emit=0.0, fn=None):
    return paint(ob, rgb, rough, metal, emit, fn)


def up(ob):
    """Open surfaces have no inside: make sure they face the sky."""
    a = sum(p.normal.z * p.area for p in ob.data.polygons)
    if a < 0:
        ob.data.flip_normals()
    return ob


def window_band(name, size, loc, n, lit=0.5, rot=0.0, seed=1):
    """A row of windows, some lit."""
    r = random.Random(seed); out = []
    w = size[0] / n
    for i in range(n):
        x = -size[0] / 2 + w * (i + 0.5)
        b = box(name, (w * 0.86, size[1], size[2]), (0, 0, 0), 0.01, 1)
        on = r.random() < lit
        V(b, WARM if on else GLASS, 0.08, 0.0 if on else 0.4, 0.9 if on else 0.0)
        xform(b, loc=(x, 0, 0)); xform(b, rot=(0, 0, rot), loc=loc)
        out.append(b)
    return out


def rough_ground_slab(name, r, h, color, n=64, seg=5):
    rings = [r * (i / seg) for i in range(1, seg + 1)]
    return V(lathe(name, [(0, h)] + [(x, h) for x in rings] + [(r + 0.25, h - 0.18), (r + 0.4, -0.9)], n, 'Z'), color, 0.9)


# ================================================================== Adelaide Base
def base_pad():
    """Launch pad 32 m across, with markings, edge lights, blast channel and service tower."""
    ps = [V(up(lathe('slab', [(0, .0), (3.5, .0), (7, .0), (10.5, .0), (13.2, .0), (15.4, .0), (16.0, -.06), (16.25, -.35), (16.4, -1.8)], 72, 'Z')), CONCRETE, 0.88)]
    def ring(r0, r1, z, col, n=72, a0=0, a1=TAU, em=0.0):
        v, f = [], []
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n
            v += [(math.cos(a) * r0, math.sin(a) * r0, z), (math.cos(a) * r1, math.sin(a) * r1, z)]
        for i in range(n):
            f.append((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2))
        return V(new_obj('ring', v, f, False), col, 0.75, 0.0, em)
    ps += [ring(0, 11.0, 0.012, ASPHALT), ring(10.4, 10.9, 0.022, ORANGE), ring(4.6, 4.85, 0.022, WHITE), ring(13.9, 14.15, 0.012, WHITE)]
    # H and approach arrow
    for x, y, w, h in ((-1.5, 0, 0.7, 4.6), (1.5, 0, 0.7, 4.6), (0, 0, 2.6, 0.7)):
        ps.append(V(new_obj('h', [(x - w / 2, y - h / 2, .024), (x + w / 2, y - h / 2, .024), (x + w / 2, y + h / 2, .024), (x - w / 2, y + h / 2, .024)], [(0, 1, 2, 3)], False), WHITE, 0.7))
    for i in range(4):
        a = i * TAU / 4 + TAU / 8
        for k in range(3):
            c = Vector((math.cos(a), math.sin(a), 0)) * (6.2 + k * 1.3); t = Vector((-math.sin(a), math.cos(a), 0)); d = Vector((math.cos(a), math.sin(a), 0))
            tip = c - d * 0.75; z = Vector((0, 0, .024))
            ps.append(V(new_obj('arrow', [tip + z, c + t * .8 + d * .1 + z, c + t * .8 + d * .5 + z, c - d * .3 + z, c - t * .8 + d * .5 + z, c - t * .8 + d * .1 + z], [(0, 1, 2, 3), (0, 3, 4, 5)], False), ORANGE, 0.7))
            fix_normals(ps[-1]) if ps[-1].data.polygons[0].normal.z > 0 else ps[-1].data.flip_normals()
    for i in range(24):
        a = TAU * i / 24
        x, y = math.cos(a) * 15.2, math.sin(a) * 15.2
        ps.append(V(cyl('l', 0.16, 0.10, (x, y, 0.05), 'Z', 12, 0.02), GREY, 0.5, 0.7))
        ps.append(V(sphere('b', 0.10, (x, y, 0.11), 10, 6), COOL if i % 3 else ORANGE, 0.3, 0, 1.6))
    for a in (0.5, 2.1, 3.7, 5.2):        # drains and hatches
        ps.append(V(box('drain', (1.8, 0.5, 0.05), (math.cos(a) * 12.4, math.sin(a) * 12.4, 0.01), 0.01, 1, rot=(0, 0, a + math.pi / 2)), DARK, 0.6, 0.6))
    return ps


def base_tower():
    """Control tower, 24 m."""
    ps = [V(lathe('shaft', [(3.4, -1.5), (3.4, 0.2), (2.5, 1.0), (2.05, 5), (1.95, 14.5), (2.6, 16.6), (4.3, 17.8), (4.5, 18.0)], 32, 'Z', sharp=25), LIGHT, 0.65)]
    ps.append(V(lathe('deck', [(4.5, 18.0), (4.75, 18.1), (4.75, 18.45), (4.45, 18.55)], 32, 'Z', sharp=30), ORANGE, 0.5))
    ps.append(V(lathe('glass', [(4.2, 18.5), (4.85, 20.9)], 32, 'Z', sharp=5), GLASS, 0.06, 0.5))
    for i in range(16):
        a = TAU * i / 16
        ps.append(V(tube('mull', [(math.cos(a) * 4.22, math.sin(a) * 4.22, 18.5), (math.cos(a) * 4.88, math.sin(a) * 4.88, 20.9)], 0.07, 6), WHITE, 0.5))
    ps.append(V(lathe('inner', [(0, 18.6), (3.6, 18.6), (3.7, 19.1), (0, 19.1)], 24, 'Z'), WARM, 0.5, 0, 0.35))
    ps.append(V(lathe('roof', [(4.9, 20.9), (5.2, 21.0), (5.2, 21.3), (4.2, 21.7), (1.2, 22.1), (0, 22.1)], 32, 'Z', sharp=30), WHITE, 0.5))
    ps.append(V(cyl('mast', 0.12, 5.0, (0, 0, 24.4), 'Z', 10), STEEL, 0.4, 0.9))
    ps.append(V(sphere('beacon', 0.26, (0, 0, 27.0), 12, 8), RED, 0.3, 0, 3.0))
    ps.append(V(lathe('radar', [(0, 0), (0.7, 0.1), (1.4, 0.45), (1.42, 0.40), (0.7, 0.02), (0, -0.1)], 24, 'Y', (2.2, 0.6, 23.0)), LIGHT, 0.5))
    ps.append(V(cyl('rm', 0.10, 1.4, (2.2, 0.3, 22.4), 'Z', 10), STEEL, 0.4, 0.8))
    for z in (4.5, 8.0, 11.5):
        ps += window_band('w', (1.6, 0.12, 0.8), (0, -2.06, z), 2, 0.7, seed=int(z))
        ps.append(V(lathe('band', [(2.12, z - 1.35), (2.17, z - 1.35), (2.17, z - 1.15), (2.10, z - 1.15)], 32, 'Z'), ORANGE, 0.5))
    ps.append(V(box('door', (1.4, 0.3, 2.3), (0, -2.75, 1.0), 0.05, 2), DARK, 0.4, 0.5))
    return ps


def base_hangar():
    """Arched hangar 26 x 30 m with open doors and a lit interior."""
    ps = []
    W, L, H = 12.5, 28.0, 10.5
    n = 28
    def arch(k, z0=0.0):
        pts = []
        for i in range(n + 1):
            a = math.pi * i / n
            e = 2.6
            c, s = math.cos(a), math.sin(a)
            r = (abs(c) ** e + abs(s) ** e) ** (-1 / e)
            pts.append((c * r * W * k, max(s * r * H * k, 0) + z0))
        return pts
    for k0, k1, col, inner in ((1.0, 1.0, WHITE, False), (0.965, 0.965, LIGHT, True)):
        v, f = [], []
        st = 15
        for j in range(st):
            y = -L / 2 + L * j / (st - 1)
            rib = 1.0 if j % 2 or inner else 1.018
            for (x, z) in arch(k0 * rib): v.append((x, y, z))
        m = n + 1
        for j in range(st - 1):
            for i in range(n):
                a = j * m + i; q = (a, a + m, a + m + 1, a + 1)
                f.append(tuple(reversed(q)) if inner else q)
        o = new_obj('shell', v, f); auto_smooth(o, 25)
        ps.append(V(o, col, 0.55, 0.1, fn=(lambda c, nn: ORANGE if (abs(c.y + L / 2) < 1.2) else WHITE) if not inner else None))
    # front rim and back wall
    v, f = [], []
    a, b = arch(1.02), arch(0.965)
    for (p, q) in zip(a, b): v += [(p[0], -L / 2 - 0.05, p[1]), (q[0], -L / 2 - 0.05, q[1])]
    for i in range(n): f.append((2 * i, 2 * i + 2, 2 * i + 3, 2 * i + 1))
    ps.append(V(new_obj('rim', v, f, False), ORANGE, 0.5))
    pts = arch(1.0)
    ps.append(V(new_obj('back', [(x, L / 2, z) for x, z in pts], [tuple(range(len(pts)))], False), LIGHT, 0.6))
    ps.append(V(new_obj('backi', [(x, L / 2 - 0.3, z) for x, z in arch(0.965)], [tuple(reversed(range(len(pts))))], False), GREY, 0.6))
    ps.append(V(box('floor', (W * 1.96, L, 0.3), (0, 0, -0.08), 0.02, 1), CONCRETE, 0.55))
    for x in (-5.5, 0, 5.5):
        for y in (-9, -3, 3, 9):
            z = 9.4 if x == 0 else 8.4
            ps.append(V(box('lampb', (0.5, 3.0, 0.12), (x, y, z), 0.02, 1), COOL, 0.3, 0, 2.2))
    # outer frame: ribs, stringers, plinth, windows and roof vents break up the big white shell
    for j in range(8):
        y = -L / 2 + 1.7 + j * (L - 2.4) / 7
        ps.append(V(tube('rib', [(x, y, z) for x, z in arch(1.022)], 0.20, 6, caps=False), LIGHT if j % 2 else GREY, 0.45, 0.4))
    for i in (4, 8, 11, 17, 20, 24):
        x, z = arch(1.012)[i]
        ps.append(V(tube('str', [(x, -L / 2 + 0.6, z), (x, L / 2 - 0.2, z)], 0.09, 5), GREY, 0.5, 0.4))
    rw = random.Random(8)
    for sx in (-1, 1):
        ps.append(V(box('plinth', (0.7, L, 1.1), (sx * (W + 0.10), 0, 0.35), 0.06, 2), CONCRETE, 0.85))
        for j in range(7):
            y = -L / 2 + 3.6 + j * (L - 2.4) / 7
            if sx < 0 and -3.5 < y < 11.5: continue               # behind the annex
            on = rw.random() < 0.6
            ps.append(V(box('win', (0.22, 2.3, 0.95), (sx * (W * 1.0), y, 4.1), 0.05, 2), DARK, 0.4, 0.5))
            ps.append(V(box('wing', (0.26, 2.0, 0.70), (sx * (W * 1.002), y, 4.1), 0.02, 1), WARM if on else GLASS, 0.08, 0.0 if on else 0.4, 0.8 if on else 0.0))
    for y in (-8.0, -1.0, 6.0):
        ps.append(V(lathe('vent', [(0.75, 0), (0.75, 0.55), (0.95, 0.6), (0.95, 0.85), (0, 1.0)], 20, 'Z', (0, y, H * 1.01), sharp=30), GREY, 0.45, 0.6))
    for (y, w) in ((-11.0, 1.5), (-8.8, 1.1)):
        ps.append(V(box('unit', (1.3, w, 1.7), (W + 1.1, y, 0.85), 0.08, 2), LIGHT, 0.5, 0.2))
        ps.append(V(cyl('fan', 0.42, 0.10, (W + 1.77, y, 1.0), 'X', 20, 0.02), DARK, 0.5, 0.6))
    # doors slid open to both sides, side annex, crates, tanks
    for sx in (-1, 1):
        ps.append(V(box('dooro', (6.2, 0.3, 7.6), (sx * 15.6, -L / 2 + 0.2, 3.8), 0.05, 2), LIGHT, 0.5, 0.3))
        for i in range(4): ps.append(V(box('dr', (0.12, 0.1, 7.2), (sx * (13.4 + i * 1.5), -L / 2 + 0.02, 3.8), 0.02, 1), GREY, 0.5, 0.5))
    ps.append(V(box('annex', (7.0, 14.0, 5.0), (-15.6, 4.0, 2.4), 0.15, 3), WHITE, 0.55, fn=lambda c, nn: ORANGE if c.z > 4.55 else WHITE))
    ps += window_band('aw', (11.0, 0.12, 1.0), (-19.12, 4.0, 3.0), 7, 0.6, rot=math.pi / 2, seed=4)
    ps.append(V(box('adoor', (1.6, 0.2, 2.4), (-15.6, -3.05, 1.2), 0.04, 2), DARK, 0.4, 0.5))
    r = random.Random(3)
    for i in range(12):
        s = r.uniform(0.8, 1.5); x = r.choice((-1, 1)) * r.uniform(7.0, 10.0); y = r.uniform(-8, 12)
        ps.append(V(box('crate', (s, s * 1.2, s), (x, y, s / 2 + 0.07), 0.05, 2, rot=(0, 0, r.uniform(-.3, .3))), r.choice((ORANGE, GREY, WHITE, BLUE)), 0.6))
    for i in range(3):
        ps.append(V(lathe('tank', [(0, 0), (1.1, 0.0), (1.3, 0.35), (1.3, 3.6), (1.0, 4.2), (0, 4.4)], 24, 'Z', (16.4, -4 + i * 3.4, 0), sharp=40), WHITE, 0.35, 0.1, fn=lambda c, nn: ORANGE if 2.7 < c.z < 3.2 else WHITE))
        ps.append(V(tube('pipe', [(16.4, -4 + i * 3.4, 0.5), (14.8, -4 + i * 3.4, 0.5), (13.0, -4 + i * 3.4, 0.5)], 0.12, 8), STEEL, 0.35, 0.9))
    return ps


def base_dome():
    """Research dome with corridor stubs."""
    ps = []
    R = 9.0
    v, f = [], []
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=3, radius=R)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, 0.6), plane_no=(0, 0, 1), clear_inner=True)
    me = bpy.data.meshes.new('dome'); bm.to_mesh(me); bm.free()
    d = bpy.data.objects.new('dome', me); bpy.context.collection.objects.link(d)
    for p in me.polygons: p.use_smooth = False
    edges = [(tuple(me.vertices[a].co), tuple(me.vertices[b].co)) for a, b in (e.vertices for e in me.edges)]
    ps.append(V(d, GLASS, 0.05, 0.55))
    for a, b in edges:
        ps.append(V(tube('strut', [a, b], 0.085, 5, caps=False), WHITE, 0.5))
    ps.append(V(lathe('foot', [(R + 1.1, -1.4), (R + 1.1, 0.45), (R + 0.7, 0.9), (R - 0.15, 0.9), (R - 0.3, 0.4)], 56, 'Z', sharp=30), WHITE, 0.6, fn=lambda c, n: ORANGE if n.z > 0.8 else WHITE))
    ps.append(V(up(lathe('floor', [(R - 0.2, 0.3), (0, 0.3)], 40, 'Z')), (0.20, 0.30, 0.13), 0.9))
    r = random.Random(5)
    for i in range(26):           # garden inside
        a, q = r.uniform(0, TAU), math.sqrt(r.random()) * 7.0
        h = r.uniform(1.2, 3.6); x, y = math.cos(a) * q, math.sin(a) * q
        if math.hypot(x, y) + 1 > 8 or h + 1 > math.sqrt(max(0, R * R - q * q)): h *= 0.5
        ps.append(V(tube('trunk', [(x, y, 0.3), (x + r.uniform(-.2, .2), y, h)], 0.07, 5), (0.25, 0.17, 0.10), 0.9))
        ps.append(V(sphere('crown', r.uniform(0.5, 0.95), (x, y, h), 8, 5, (1, 1, 0.8)), (0.12 + r.random() * .1, 0.30 + r.random() * .15, 0.10), 0.9))
    for i in range(6):
        a = TAU * i / 6
        ps.append(V(sphere('il', 0.16, (math.cos(a) * 7.8, math.sin(a) * 7.8, 1.0), 8, 5), WARM, 0.3, 0, 2.4))
    ps.append(V(loft('cor', [(R - 1, 1.8, 1.6, 1.2, 3, 4, 0, 1.3), (R + 9, 1.8, 1.6, 1.2, 3, 4, 0, 1.3)], n=24, steps=8), WHITE, 0.55, fn=lambda c, n: ORANGE if int((c.y - R) * 1.1) % 4 == 0 else WHITE))
    for k in range(5):            # corridor: frames, portholes and an airlock at the end
        y = R + 1.2 + k * 1.9
        ps.append(V(loft('fr', [(y - 0.13, 1.92, 1.72, 1.32, 3, 4, 0, 1.3), (y + 0.13, 1.92, 1.72, 1.32, 3, 4, 0, 1.3)], n=28, steps=1), GREY, 0.45, 0.4))
    for k in range(4):
        y = R + 2.15 + k * 1.9
        for sx in (-1, 1):
            ps.append(V(cyl('port', 0.46, 0.14, (sx * 1.80, y, 1.75), 'X', 20, 0.03), GREY, 0.4, 0.6))
            ps.append(V(cyl('portg', 0.34, 0.18, (sx * 1.80, y, 1.75), 'X', 18, 0.01), WARM if (k + sx) % 3 else GLASS, 0.1, 0, 0.7 if (k + sx) % 3 else 0.0))
    E = R + 9.05
    ps.append(V(box('lockf', (2.5, 0.35, 2.75), (0, E, 1.28), 0.10, 3), GREY, 0.45, 0.5))
    ps.append(V(box('lock', (1.75, 0.45, 2.25), (0, E, 1.15), 0.08, 3), DARK, 0.4, 0.5))
    ps.append(V(box('lockw', (0.75, 0.55, 0.45), (0, E, 1.80), 0.04, 2), COOL, 0.1, 0, 0.8))
    ps.append(V(box('locks', (1.75, 0.50, 0.14), (0, E, 0.95), 0.02, 1), ORANGE, 0.5))
    ps.append(V(sphere('lockl', 0.13, (0, E + 0.22, 2.78), 10, 6), ORANGE, 0.3, 0, 2.2))
    ps.append(V(box('ramp', (2.3, 1.9, 0.16), (0, E + 0.95, 0.02), 0.03, 2, rot=(-0.07, 0, 0)), CONCRETE, 0.8))
    return ps


def base_dish():
    """The 20 m antenna that hears the Signal. Dish and yoke are separate objects."""
    ped = [V(lathe('ped', [(4.2, -1.5), (4.2, 0.3), (3.2, 0.9), (2.4, 5.5), (2.4, 6.4), (3.0, 6.6), (3.0, 7.1), (0, 7.1)], 32, 'Z', sharp=30), WHITE, 0.6, fn=lambda c, n: ORANGE if 5.5 < c.z < 6.4 else WHITE)]
    ped.append(V(box('d', (1.3, 0.3, 2.2), (0, -3.05, 1.7), 0.05, 2), DARK, 0.4, 0.5))
    ped.append(V(tube('stair', [(2.6, -2.2, 0.4), (3.0, -0.4, 2.4), (2.7, 1.2, 4.4), (1.6, 2.4, 6.5)], 0.16, 6), STEEL, 0.4, 0.8))
    A = join(ped, 'Dish')
    R = 9.6
    q = []
    prof = [(0.0, 0.0)] + [(R * i / 14, 3.0 * (i / 14) ** 2) for i in range(1, 15)]
    front = lathe('face', prof, 56, 'Z', sharp=180); q.append(V(front, WHITE, 0.45, 0.1))
    back = lathe('backs', [(r, z - 0.14) for r, z in prof], 56, 'Z', sharp=180)
    for p in back.data.polygons: pass
    back.data.flip_normals() if back.data.polygons[len(back.data.polygons) // 2].normal.z > 0 else None
    front.data.flip_normals() if front.data.polygons[len(front.data.polygons) // 2].normal.z < 0 else None
    q.append(V(back, LIGHT, 0.5, 0.2))
    q.append(V(lathe('lip', [(R - 0.02, 2.95), (R + 0.12, 2.98), (R + 0.12, 2.82), (R - 0.02, 2.80)], 56, 'Z', sharp=180), ORANGE, 0.5))
    for i in range(16):
        a = TAU * i / 16
        q.append(V(tube('rib', [(math.cos(a) * r, math.sin(a) * r, 3.0 * (r / R) ** 2 - 0.45 + 0.25 * (r / R)) for r in (1.2, 4, 7, 9.5)], [0.14, 0.12, 0.09, 0.05], 5), GREY, 0.5, 0.5))
    q.append(V(lathe('hub', [(1.7, -1.7), (1.9, -1.5), (1.9, -0.3), (0.9, 0.1)], 24, 'Z', sharp=30), GREY, 0.5, 0.4))
    for i in range(4):
        a = TAU * i / 4 + 0.4
        q.append(V(tube('leg', [(math.cos(a) * 6.2, math.sin(a) * 6.2, 1.3), (math.cos(a) * 0.5, math.sin(a) * 0.5, 7.6)], 0.10, 6), STEEL, 0.4, 0.8))
    q.append(V(lathe('feed', [(0, 6.8), (0.35, 6.9), (0.7, 7.6), (0.7, 8.2), (0, 8.4)], 20, 'Z', sharp=30), WHITE, 0.5))
    q.append(V(sphere('fl', 0.16, (0, 0, 8.55), 10, 6), RED, 0.4, 0, 2.5))
    B = join(q, 'DishHead')
    B.location = (0, 0, 9.4)
    y = [V(box('arm', (0.7, 1.4, 4.2), (sx * 2.35, 0, 8.6), 0.12, 2), WHITE, 0.6) for sx in (-1, 1)] + [V(cyl('axle', 0.4, 5.6, (0, 0, 9.4), 'X', 20), STEEL, 0.35, 0.9)]
    A = join([A] + y, 'Dish')
    return [A, B]


def solar_array():
    ps = [V(cyl('post', 0.12, 2.4, (0, 0, 0.6), 'Z', 12), STEEL, 0.4, 0.8), V(cyl('ft', 0.5, 0.5, (0, 0, -0.2), 'Z', 16), CONCRETE, 0.9)]
    f = V(box('frame', (5.0, 2.8, 0.08), (0, 0, 0), 0.02, 1), STEEL, 0.4, 0.8)
    cells = []
    for i in range(6):
        for j in range(3):
            c = V(box('cell', (0.78, 0.86, 0.02), (-2.05 + i * 0.82, -0.9 + j * 0.9, 0.05), 0.004, 1), SOLAR, 0.12, 0.6); cells.append(c)
    p = join([f] + cells, 'p'); xform(p, rot=(math.radians(-28), 0, 0), loc=(0, 0, 1.9))
    return ps + [p]


def light_mast():
    return [V(cyl('m', 0.10, 7.0, (0, 0, 3.0), 'Z', 10), STEEL, 0.4, 0.8), V(cyl('f', 0.45, 0.6, (0, 0, -0.2), 'Z', 14), CONCRETE, 0.9),
            V(box('h', (1.6, 0.25, 0.35), (0, 0, 6.6), 0.04, 2), GREY, 0.5, 0.5), V(box('l1', (0.6, 0.06, 0.24), (-0.4, -0.13, 6.58), 0.02, 1), COOL, 0.3, 0, 3.0), V(box('l2', (0.6, 0.06, 0.24), (0.4, -0.13, 6.58), 0.02, 1), COOL, 0.3, 0, 3.0)]


def container():
    ps = [V(box('c', (2.4, 6.0, 2.6), (0, 0, 1.3), 0.05, 2), ORANGE, 0.6)]
    for sx in (-1, 1):
        for i in range(13): ps.append(V(box('r', (0.05, 0.18, 2.2), (sx * 1.215, -2.7 + i * 0.45, 1.3), 0.012, 1), (0.85, 0.36, 0.06), 0.6))
    for x in (-0.55, 0.55): ps.append(V(box('d', (1.05, 0.06, 2.3), (x, -3.02, 1.3), 0.02, 1), (0.80, 0.34, 0.06), 0.6))
    return ps


# ================================================================== alien relics
OBS = (0.035, 0.04, 0.05)


def shard():
    """A Horizon Shard: a floating splinter that hums. Emissive veins are vertex-coded."""
    r = random.Random(11)
    v, f = [], []
    n = 7; rows = [(-1.0, 0.0), (-0.72, 0.20), (-0.1, 0.33), (0.42, 0.24), (1.0, 0.0)]
    for j, (z, q) in enumerate(rows):
        for i in range(n):
            a = TAU * i / n + j * 0.22; k = q * r.uniform(0.82, 1.18)
            v.append((math.cos(a) * k, math.sin(a) * k * 0.72, z))
    for j in range(len(rows) - 1):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f += [(a, b, b + n), (a, b + n, a + n)]
    o = new_obj('Shard', v, f, False); merge(o, 1e-4); fix_normals(o)
    for p in o.data.polygons: p.use_smooth = False
    V(o, OBS, 0.10, 0.6)
    core = V(sphere('core', 0.13, (0, 0, 0.05), 12, 8, (0.8, 0.6, 3.4)), CYAN, 0.3, 0, 3.0)
    bits = []
    for i in range(9):
        a = TAU * i / 9; b = sphere('bit', r.uniform(0.03, 0.07), (math.cos(a) * r.uniform(.5, .7), math.sin(a) * r.uniform(.5, .7), r.uniform(-.7, .7)), 5, 3)
        for p in b.data.polygons: p.use_smooth = False
        bits.append(V(b, OBS, 0.15, 0.6))
    A = o; B = join([core], 'ShardCore'); C = join(bits, 'ShardBits')
    return [A, B, C]


def monolith():
    """Relay: a leaning black slab with glowing script that marks each shard site."""
    ps = [V(box('m', (2.2, 0.55, 9.0), (0, 0, 3.6), 0.05, 2, taper=(0.72, 0.8)), OBS, 0.12, 0.5)]
    r = random.Random(21)
    for side in (-1, 1):
        for row in range(15):
            z = 0.8 + row * 0.47
            w = 2.2 * (1 - 0.28 * (z + 0.9) / 9.0) - 0.5
            x = -w / 2
            while x < w / 2 - 0.1:
                l = r.choice((0.10, 0.18, 0.32, 0.5))
                if r.random() < 0.72 and x + l < w / 2:
                    y = 0.275 * (1 - 0.2 * (z + 0.9) / 9.0) + 0.012
                    ps.append(V(box('g', (l, 0.02, 0.055), (x + l / 2, side * y, z), 0.0, 1), CYAN, 0.3, 0, 1.8))
                    if r.random() < 0.35: ps.append(V(box('g', (0.055, 0.02, 0.24), (x + l / 2, side * y, z + 0.12), 0.0, 1), CYAN, 0.3, 0, 1.8))
                x += l + 0.09
    m = join(ps, 'Monolith'); xform(m, rot=(math.radians(4), math.radians(5), 0))
    rock = []
    for i in range(9):
        a = TAU * i / 9 + r.uniform(-.2, .2); s = r.uniform(0.4, 1.1)
        b = box('s', (s, s * 0.7, s * r.uniform(1.2, 3.0)), (math.cos(a) * r.uniform(1.6, 3.2), math.sin(a) * r.uniform(1.4, 2.8), 0.1), 0.03, 1, rot=(r.uniform(-.5, .5), r.uniform(-.5, .5), a))
        rock.append(V(b, OBS, 0.18, 0.5))
    return [join([m] + rock, 'Monolith')]


def gate():
    """The Horizon Gate: a 60 m broken ring standing in Pluto's ice."""
    ps = []
    R = 30.0; seg = 28
    r = random.Random(8)
    for i in range(seg):
        a0 = TAU * i / seg; a1 = TAU * (i + 0.93) / seg
        off = r.uniform(-0.5, 0.5)
        v, f = [], []
        m = 5
        for k in range(m + 1):
            a = a0 + (a1 - a0) * k / m
            c, s = math.cos(a), math.sin(a)
            for (dr, dy) in ((-1.9, -1.2), (-1.2, -1.9), (1.6, -1.7), (2.4, -0.9), (2.4, 0.9), (1.6, 1.7), (-1.2, 1.9), (-1.9, 1.2)):
                rr = R + dr + off
                v.append((c * rr, dy, s * rr))
        q = 8
        for k in range(m):
            for j in range(q):
                a = k * q + j; b = k * q + (j + 1) % q
                f.append((a, a + q, b + q, b))
        f.append(tuple(range(q))); f.append(tuple(reversed(range(m * q, m * q + q))))
        o = new_obj('seg', v, f); fix_normals(o)
        bmm = o.modifiers.new('b', 'BEVEL'); bmm.width = 0.12; bmm.segments = 1; bmm.limit_method = 'ANGLE'; modifier_apply(o, bmm)
        auto_smooth(o, 30)
        ps.append(V(o, OBS, 0.13, 0.55))
        am = (a0 + a1) / 2
        for side in (-1, 1):
            for t in range(3):
                aa = a0 + (a1 - a0) * (0.22 + 0.28 * t); rr = R + off + 0.1
                g = box('gl', (0.16, 0.05, r.choice((1.2, 1.9, 2.4))), (0, 0, 0), 0.0, 1); V(g, CYAN, 0.3, 0, 2.2)
                xform(g, rot=(0, math.pi / 2 - aa, 0)); xform(g, loc=(math.cos(aa) * rr, side * 1.93, math.sin(aa) * rr)); ps.append(g)
        g = box('gi', (1.6, 0.5, 0.06), (0, 0, 0), 0.0, 1); V(g, CYAN, 0.3, 0, 2.6)
        xform(g, rot=(0, math.pi / 2 - am, 0)); xform(g, loc=(math.cos(am) * (R - 1.93 + off), 0, math.sin(am) * (R - 1.93 + off))); ps.append(g)
    ring = join(ps, 'Gate')
    xform(ring, loc=(0, 0, 25.5))
    b = []
    for sx in (-1, 1):
        for i in range(5):
            s = 5.5 - i * 0.9
            b.append(V(box('b', (s, s * 1.1, 2.6), (sx * (17.5 - i * 1.2), 0, 0.4 + i * 2.1), 0.15, 2, rot=(0, 0, 0.12 * i * sx)), OBS, 0.16, 0.5))
    st = V(up(lathe('stage', [(0, 0.35), (6, 0.35), (6.0, 0.22), (11, 0.2), (11.2, 0.0), (15, -0.05), (15.3, -1.4)], 48, 'Z', sharp=20)), (0.05, 0.055, 0.065), 0.22, 0.4)
    b.append(st)
    for i in range(24):
        a = TAU * i / 24
        b.append(V(box('sg', (0.9 if i % 2 else 1.8, 0.12, 0.03), (math.cos(a) * 8.6, math.sin(a) * 8.6, 0.215), 0, 1, rot=(0, 0, a)), CYAN, 0.3, 0, 1.6))
    return [ring, join(b, 'GateBase')]


def crystal(name, col, glow, seed, spikes=9, tall=1.0, rough=0.10):
    r = random.Random(seed); ps = []
    for i in range(spikes):
        a = TAU * i / spikes + r.uniform(-.3, .3); lean = r.uniform(0.08, 0.62) if i else 0.05; h = (r.uniform(0.5, 1.15) if i else 1.45) * tall; w = r.uniform(0.10, 0.20) if i else 0.24
        n = r.choice((5, 6, 6)); v = []; f = []
        for j, (z, k) in enumerate(((-0.25, 0.75), (h * 0.72, 1.0), (h, 0.0))):
            for q in range(n if k else 1):
                t = TAU * q / n + i
                v.append((math.cos(t) * w * k, math.sin(t) * w * k * 0.85, z) if k else (w * 0.18, 0, h))
        for q in range(n):
            f.append((q, (q + 1) % n, n + (q + 1) % n, n + q)); f.append((n + q, n + (q + 1) % n, 2 * n))
        o = new_obj('c', v, f, False); fix_normals(o)
        for p in o.data.polygons: p.use_smooth = False
        rad = r.uniform(0.10, 0.55) if i else 0
        xform(o, rot=(0, lean, 0)); xform(o, rot=(0, 0, a), loc=(math.cos(a) * rad, math.sin(a) * rad, 0))
        k = r.uniform(0.75, 1.15)
        ps.append(V(o, tuple(min(1, c * k) for c in col), rough, 0.0, glow))
    return [join(ps, name)]


def ore(name, col, seed, metal):
    """Lumpy outcrop with metallic nuggets."""
    r = random.Random(seed); ps = []
    for i in range(6):
        s = r.uniform(0.28, 0.62); a = TAU * i / 6; q = r.uniform(0.0, 0.62)
        bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=2, radius=s)
        off = Vector((seed * 3.1 + i, i * 7.7, 1))
        for v in bm.verts:
            n1 = noise.noise(v.co * 2.2 + off); v.co *= 1 + 0.42 * n1 + 0.15 * noise.noise(v.co * 6 + off)
            v.co.z *= 0.8
        me = bpy.data.meshes.new('o'); bm.to_mesh(me); bm.free()
        o = bpy.data.objects.new('o', me); bpy.context.collection.objects.link(o); auto_smooth(o, 28)
        xform(o, loc=(math.cos(a) * q, math.sin(a) * q, s * 0.35))
        ps.append(V(o, col, 0.55, 0.1, fn=lambda c, n, o=off: tuple(x * (0.75 + 0.5 * (noise.noise(c * 5 + o) + 0.5)) for x in col)))
    for i in range(16):
        a = r.uniform(0, TAU); q = r.uniform(0.15, 0.75); s = r.uniform(0.06, 0.13)
        b = sphere('n', s, (math.cos(a) * q, math.sin(a) * q, r.uniform(0.25, 0.62) * (1.1 - q)), 6, 4)
        for p in b.data.polygons: p.use_smooth = False
        ps.append(V(b, metal, 0.22, 1.0))
    return [join(ps, name)]


# ================================================================== real spacecraft at real places
def apollo():
    """Eagle's descent stage, as it still stands at Tranquility Base, with flag and footprints' worth of gear."""
    ps = []
    octo = [(2.1 * math.cos(TAU * (i + .5) / 8), 2.1 * math.sin(TAU * (i + .5) / 8)) for i in range(8)]
    ps.append(V(prism('body', octo, 1.65, (0, 0, 2.35), 0.06, 'Z'), FOIL, 0.38, 0.9, fn=lambda c, n: (0.12, 0.12, 0.13) if (int(math.degrees(math.atan2(c.y, c.x)) // 45) % 3 == 0 and abs(n.z) < .5) else (FOIL if abs(n.z) < 0.5 else GREY)))
    ps.append(V(cyl('top', 1.2, 0.25, (0, 0, 3.25), 'Z', 24), GREY, 0.5, 0.6))
    ps.append(V(lathe('bell', [(0.28, 1.5), (0.42, 1.2), (0.70, 0.75), (0.68, 0.75), (0.38, 1.2), (0, 1.45)], 24, 'Z'), DARK, 0.5, 0.6))
    for i in range(4):
        a = TAU * i / 4; c, s = math.cos(a), math.sin(a)
        foot = Vector((c * 4.4, s * 4.4, 0.12)); knee = Vector((c * 2.9, s * 2.9, 2.0)); tan = Vector((-s, c, 0))
        ps.append(V(tube('pl', [(c * 2.0, s * 2.0, 2.95), tuple(knee), tuple(foot)], [0.11, 0.11, 0.08], 10), FOIL, 0.4, 0.8))
        for k in (-1, 1):
            ps.append(V(tube('br', [tuple(Vector((c * 1.95, s * 1.95, 1.7)) + tan * k * 0.8), tuple(knee * 0.6 + foot * 0.4)], 0.06, 8), FOIL, 0.4, 0.8))
        ps.append(V(lathe('pad', [(0, 0.02), (0.36, 0.02), (0.47, 0.16), (0.45, 0.16), (0.34, 0.06), (0, 0.06)], 20, 'Z', (foot.x, foot.y, -0.03)), GOLD, 0.45, 0.8))
    for k in (-1, 1): ps.append(V(tube('lad', [(0.22 * k, -2.25, 2.9), (0.22 * k, -3.85, 0.75)], 0.03, 6), STEEL, 0.4, 0.9))
    for i in range(9):
        t = i / 8; ps.append(V(tube('rung', [(-0.22, -2.25 - 1.6 * t, 2.9 - 2.15 * t), (0.22, -2.25 - 1.6 * t, 2.9 - 2.15 * t)], 0.02, 5), STEEL, 0.4, 0.9))
    # flag on its wire frame
    ps.append(V(tube('pole', [(5.4, -4.2, -0.2), (5.4, -4.2, 2.35)], 0.022, 8), STEEL, 0.3, 0.9))
    v, f = [], []
    for j in range(8):
        for i in range(13):
            x = i / 12 * 1.45; v.append((5.42 + x, -4.2 + 0.05 * math.sin(x * 7 + j * .4), 2.33 - j / 7 * 0.88))
    for j in range(7):
        for i in range(12): a = j * 13 + i; f.append((a, a + 1, a + 14, a + 13))
    fl = new_obj('flag', v, f)
    def fc(c, n):
        u, w = (c.x - 5.42) / 1.45, (2.33 - c.z) / 0.88
        if u < 0.42 and w < 0.54: return (0.10, 0.13, 0.36)
        return (0.62, 0.10, 0.12) if int(w * 13) % 2 == 0 else (0.88, 0.88, 0.86)
    V(fl, WHITE, 0.8, fn=fc); fb = dup(fl); fb.data.flip_normals(); ps += [fl, fb]
    # seismometer and reflector
    ps.append(V(box('ref', (0.62, 0.62, 0.12), (-6.5, 5.2, 0.28), 0.02, 1, rot=(0.35, 0, 0.4)), STEEL, 0.15, 0.9))
    ps.append(V(cyl('sei', 0.28, 0.35, (-8.0, 3.4, 0.15), 'Z', 16), GOLD, 0.4, 0.8)); ps.append(V(box('seip', (1.3, 0.05, 0.5), (-8.0, 3.4, 0.62), 0.01, 1), SOLAR, 0.15, 0.6))
    return [join(ps, 'Apollo')]


def perseverance():
    ps = [V(box('body', (1.65, 2.2, 0.55), (0, 0, 1.05), 0.05, 2), WHITE, 0.5), V(box('deck', (1.7, 2.3, 0.06), (0, 0, 1.35), 0.015, 1), LIGHT, 0.5),
          V(box('belly', (1.2, 1.8, 0.2), (0, 0, 0.72), 0.04, 1), GREY, 0.5, 0.4)]
    for sx in (-1, 1):
        for y in (-1.25, 0.05, 1.3):
            ps.append(V(lathe('wh', [(0.0, -0.05), (0.10, -0.05), (0.22, -0.17), (0.262, -0.19), (0.262, 0.19), (0.22, 0.17), (0.10, 0.05), (0, 0.05)], 24, 'X', (sx * 1.18, y, 0.262), sharp=30), GREY, 0.4, 0.85))
            for i in range(24):
                a = TAU * i / 24; ps.append(V(box('tr', (0.36, 0.02, 0.014), (sx * 1.18, y + math.cos(a) * 0.266, 0.262 + math.sin(a) * 0.266), 0, 1, rot=(a + math.pi / 2, 0, 0)), DARK, 0.5, 0.6))
        ps.append(V(tube('rk', [(sx * 0.95, 1.3, 0.62), (sx * 0.95, 0.75, 0.98), (sx * 0.95, -0.55, 0.80), (sx * 0.95, -1.25, 0.62)], 0.05, 8), STEEL, 0.4, 0.8))
        ps.append(V(tube('rk2', [(sx * 0.95, 0.05, 0.62), (sx * 0.95, -0.55, 0.80)], 0.05, 8), STEEL, 0.4, 0.8))
        for y, z in ((1.3, .62), (.05, .62), (-1.25, .62)): ps.append(V(tube('st', [(sx * 0.95, y, z), (sx * 1.0, y, 0.3), (sx * 1.1, y, 0.262)], 0.035, 6), STEEL, 0.4, 0.8))
    ps.append(V(cyl('mast', 0.05, 1.0, (0.55, 0.85, 1.85), 'Z', 12), WHITE, 0.5)); ps.append(V(box('head', (0.42, 0.26, 0.24), (0.55, 0.87, 2.42), 0.04, 2), WHITE, 0.5))
    ps.append(V(cyl('eye', 0.075, 0.03, (0.55, 1.01, 2.45), 'Y', 18), GLASS, 0.05, 0.5))
    for x in (-0.13, 0.13): ps.append(V(cyl('e2', 0.03, 0.03, (0.55 + x, 1.01, 2.37), 'Y', 12), GLASS, 0.05, 0.5))
    ps.append(V(cyl('rtg', 0.20, 0.62, (0, -1.42, 1.18), 'Y', 18), WHITE, 0.5))
    for i in range(8):
        a = TAU * i / 8; ps.append(V(box('fin', (0.02, 0.56, 0.18), (math.cos(a) * 0.27, -1.42, 1.18 + math.sin(a) * 0.27), 0, 1, rot=(0, math.pi / 2 - a, 0)), LIGHT, 0.5))
    ps.append(V(tube('arm', [(-0.3, 1.1, 0.95), (-0.75, 1.55, 1.15), (0.15, 2.0, 0.95)], 0.06, 10), WHITE, 0.5)); ps.append(V(cyl('tur', 0.2, 0.26, (0.2, 2.08, 0.85), 'Z', 18), GREY, 0.4, 0.7))
    ps.append(V(lathe('hga', [(0, 0), (0.28, 0.03), (0.30, 0.06), (0, 0.05)], 8, 'Z', (-0.45, -0.55, 1.62)), GREY, 0.4, 0.5)); ps.append(V(cyl('hp', 0.03, 0.25, (-0.45, -0.55, 1.48), 'Z', 8), STEEL, 0.4, 0.8))
    # Ingenuity stands nearby
    c = (3.6, 1.8, 0)
    ps.append(V(box('ib', (0.14, 0.14, 0.18), (c[0], c[1], 0.22), 0.01, 1), GREY, 0.5)); ps.append(V(cyl('im', 0.012, 0.36, (c[0], c[1], 0.40), 'Z', 8), STEEL, 0.4, 0.8))
    for z, a in ((0.42, 0.5), (0.52, 1.9)): ps.append(V(box('bl', (1.2, 0.07, 0.008), (c[0], c[1], z), 0, 1, rot=(0, 0, a)), DARK, 0.5))
    ps.append(V(box('isp', (0.42, 0.16, 0.01), (c[0], c[1], 0.60), 0, 1), SOLAR, 0.2, 0.5))
    for i in range(4): a = TAU * i / 4 + 0.8; ps.append(V(tube('il', [(c[0], c[1], 0.22), (c[0] + math.cos(a) * 0.36, c[1] + math.sin(a) * 0.36, 0.01)], 0.008, 5), STEEL, 0.4, 0.6))
    return [join(ps, 'Perseverance')]


def huygens():
    ps = [V(lathe('b', [(0, 0.02), (0.35, 0.04), (0.58, 0.16), (0.65, 0.26), (0.65, 0.32), (0.55, 0.36), (0.5, 0.52), (0.3, 0.58), (0, 0.58)], 32, 'Z', sharp=30), GOLD, 0.4, 0.8, fn=lambda c, n: LIGHT if c.z > 0.36 else GOLD)]
    for i in range(12): a = TAU * i / 12; ps.append(V(box('v', (0.10, 0.02, 0.06), (math.cos(a) * 0.66, math.sin(a) * 0.66, 0.28), 0, 1, rot=(0, 0, a + 0.6)), STEEL, 0.4, 0.8))
    for i in range(4): a = TAU * i / 4; ps.append(V(tube('an', [(math.cos(a) * 0.4, math.sin(a) * 0.4, 0.55), (math.cos(a) * 0.45, math.sin(a) * 0.45, 0.85)], 0.01, 5), STEEL, 0.4, 0.8))
    # collapsed parachute
    v, f = [], []
    for j in range(9):
        for i in range(28):
            a = TAU * i / 28; q = j / 8 * 2.6 * (1 + 0.10 * math.sin(a * 5 + j)); v.append((5.0 + math.cos(a) * q * 1.3, 2.2 + math.sin(a) * q, 0.06 + 0.22 * abs(math.sin(a * 7 + j * 0.9)) * (j / 8) * (1.2 - j / 8) * 2))
    for j in range(8):
        for i in range(28): a = j * 28 + i; b = j * 28 + (i + 1) % 28; f.append((a, a + 28, b + 28, b))
    ch = new_obj('chute', v, f); merge(ch); fix_normals(ch); V(ch, WHITE, 0.85, fn=lambda c, n: ORANGE if int((math.atan2(c.y - 2.2, c.x - 5) / TAU + 1) * 14) % 2 else WHITE); ps.append(ch)
    for k in range(5): ps.append(V(tube('ln', [(0.2, 0.1, 0.55), (1.6, 0.5 + 0.2 * k, 0.05), (3.2, 1.2 + 0.4 * k, 0.05)], 0.008, 4), LIGHT, 0.8))
    return [join(ps, 'Huygens')]


def newhorizons():
    ps = [V(prism('body', [(-1.05, -0.75), (1.05, -0.75), (0.55, 0.95), (-0.55, 0.95)], 0.68, (0, 0, 1.0), 0.04, 'Z'), GOLD, 0.4, 0.8)]
    ps.append(V(lathe('dish', [(0, 0), (0.5, 0.05), (1.05, 0.28), (1.05, 0.25), (0.5, 0.01), (0, -0.05)], 32, 'Z', (0, 0, 1.45)), WHITE, 0.5)); ps.append(V(cyl('col', 0.35, 0.3, (0, 0, 1.38), 'Z', 20), GOLD, 0.4, 0.8))
    for i in range(3): a = TAU * i / 3; ps.append(V(tube('t', [(math.cos(a) * 0.7, math.sin(a) * 0.7, 1.58), (0, 0, 2.15)], 0.015, 5), STEEL, 0.4, 0.8))
    ps.append(V(cyl('f', 0.12, 0.10, (0, 0, 2.15), 'Z', 14), WHITE, 0.5))
    ps.append(V(cyl('rtg', 0.21, 1.1, (0, 1.65, 0.95), 'Y', 18), DARK, 0.6, 0.4))
    for i in range(8): a = TAU * i / 8; ps.append(V(box('fin', (0.02, 1.0, 0.20), (math.cos(a) * 0.29, 1.65, 0.95 + math.sin(a) * 0.29), 0, 1, rot=(0, math.pi / 2 - a, 0)), DARK, 0.6, 0.3))
    ps.append(V(cyl('lorri', 0.15, 0.4, (-1.0, -0.2, 1.0), 'X', 18), GOLD, 0.4, 0.8)); ps.append(V(cyl('ralph', 0.12, 0.3, (0.95, 0.1, 1.05), 'X', 16), GOLD, 0.4, 0.8))
    return [join(ps, 'NewHorizons')]


def beacon():
    """Deployable survey beacon the player leaves at discoveries."""
    ps = [V(cyl('p', 0.035, 1.5, (0, 0, 0.75), 'Z', 10), STEEL, 0.4, 0.8), V(lathe('h', [(0, 1.42), (0.10, 1.45), (0.13, 1.55), (0.13, 1.75), (0.08, 1.85), (0, 1.86)], 16, 'Z', sharp=30), WHITE, 0.5), V(lathe('g', [(0.135, 1.60), (0.14, 1.60), (0.14, 1.70), (0.135, 1.70)], 16, 'Z'), ORANGE, 0.3, 0, 2.5)]
    for i in range(3): a = TAU * i / 3; ps.append(V(tube('l', [(0, 0, 0.55), (math.cos(a) * 0.45, math.sin(a) * 0.45, 0.0)], 0.02, 6), STEEL, 0.4, 0.8))
    return [join(ps, 'Beacon')]


def drill():
    """Automatic drill head for lava, ice and tholin outposts: abandoned survey rig."""
    ps = [V(box('deck', (3.2, 3.2, 0.25), (0, 0, 1.6), 0.04, 2), LIGHT, 0.5)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            ps.append(V(tube('leg', [(sx * 1.3, sy * 1.3, 1.6), (sx * 2.1, sy * 2.1, 0.0)], 0.10, 10), ORANGE, 0.5)); ps.append(V(cyl('pad', 0.36, 0.12, (sx * 2.1, sy * 2.1, 0.03), 'Z', 18), GREY, 0.5, 0.5))
            ps.append(V(tube('mst', [(sx * 0.5, sy * 0.5, 1.7), (sx * 0.28, sy * 0.28, 6.2)], 0.06, 8), WHITE, 0.5))
    for i in range(7):
        z = 2.1 + i * 0.6; k = 0.5 - 0.22 * (z - 1.7) / 4.5
        ps.append(V(tube('br', [(-k, -k, z), (k, -k, z + 0.3), (k, k, z), (-k, k, z + 0.3), (-k, -k, z)], 0.03, 5), WHITE, 0.5))
    ps.append(V(cyl('string', 0.13, 6.0, (0, 0, 3.0), 'Z', 14), STEEL, 0.35, 0.9)); ps.append(V(lathe('auger', [(0.13, 0.9), (0.34, 0.6), (0.13, 0.45), (0.30, 0.2), (0, -0.4)], 14, 'Z', sharp=20), DARK, 0.4, 0.8))
    ps.append(V(box('cab', (1.2, 1.4, 1.1), (1.0, 0.7, 2.25), 0.08, 2), ORANGE, 0.5)); ps.append(V(box('scr', (0.6, 0.02, 0.4), (1.0, -0.02, 2.35), 0.0, 1), CYAN, 0.3, 0, 1.4))
    ps.append(V(sphere('lt', 0.14, (0, 0, 6.35), 10, 6), ORANGE, 0.4, 0, 2.5))
    return [join(ps, 'Drill')]


def flower():
    """Small extras for Earth: eucalyptus tree."""
    return None


def tree(seed=1, h=9.0):
    r = random.Random(seed); ps = []
    pts = [(0, 0, -0.4)]; x = y = 0
    for i in range(1, 7):
        x += r.uniform(-.28, .28); y += r.uniform(-.28, .28); pts.append((x, y, h * 0.62 * i / 6))
    ps.append(V(tube('trunk', pts, [0.30, 0.24, 0.20, 0.17, 0.14, 0.11, 0.08], 8), (0.62, 0.56, 0.48), 0.85))
    tips = []
    for i in range(9):
        a = TAU * i / 9 + r.uniform(-.3, .3); b = Vector(pts[r.choice((3, 4, 5, 6))]); L = r.uniform(1.4, 3.0)
        e = b + Vector((math.cos(a) * L, math.sin(a) * L, r.uniform(0.9, 2.6)))
        ps.append(V(tube('br', [tuple(b), tuple((b + e) / 2 + Vector((0, 0, 0.25))), tuple(e)], [0.09, 0.06, 0.03], 5), (0.58, 0.52, 0.44), 0.85)); tips.append(e)
    tips.append(Vector(pts[-1]) + Vector((0, 0, 1.0)))
    for t in tips:
        for k in range(3):
            c = t + Vector((r.uniform(-.7, .7), r.uniform(-.7, .7), r.uniform(-.35, .55))); s = r.uniform(0.75, 1.35)
            bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=1, radius=s)
            for v in bm.verts: v.co *= 1 + 0.55 * noise.noise(v.co * 1.7 + c); v.co.z *= 0.62
            me = bpy.data.meshes.new('l'); bm.to_mesh(me); bm.free(); o = bpy.data.objects.new('l', me); bpy.context.collection.objects.link(o)
            xform(o, loc=tuple(c)); auto_smooth(o, 180)
            g = r.uniform(0.8, 1.2); ps.append(V(o, (0.30 * g, 0.36 * g, 0.20 * g), 0.9, fn=lambda c2, n, g=g: tuple(x * g * (0.72 + 0.35 * max(n.z, -0.6)) for x in (0.30, 0.36, 0.20))))
    return [join(ps, 'Tree%d' % seed)]


def flat_ring(r0, r1, z, col, n=72, a0=0, a1=TAU, em=0.0, rough=0.75):
    v, f = [], []
    for i in range(n + 1):
        a = a0 + (a1 - a0) * i / n
        v += [(math.cos(a) * r0, math.sin(a) * r0, z), (math.cos(a) * r1, math.sin(a) * r1, z)]
    for i in range(n):
        f.append((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2))
    return V(new_obj('ring', v, f, False), col, rough, 0.0, em)


def station():
    """A deck 88 m across that floats over the clouds of a giant: a ring of warm hydrogen carries it, fans keep it in place.
    Middle of the deck at the origin. The landing pad is a model of its own and stands south of it."""
    ps = []
    R = 44.0
    def at(a, r, z=0.0):
        return (math.cos(a) * r, math.sin(a) * r, z)
    # ---- deck: plates between ribs, a kerb, and a rail to lean on
    ps.append(V(up(lathe('deck', [(0, 0), (9, 0), (18, 0), (27, 0), (35, 0), (40.5, 0), (R, 0)], 96, 'Z')), CONCRETE, 0.86,
                fn=lambda c, n: [k * (0.93 + 0.10 * ((int((math.atan2(c.y, c.x) + math.pi) / TAU * 48) * 7 + int(c.length / 9) * 5) % 5) / 4) for k in (0.56, 0.565, 0.57)]))
    for r in (18.0, 27.0, 35.0):
        ps.append(flat_ring(r - 0.05, r + 0.05, 0.012, DARK, 96))
    for i in range(24):
        a = TAU * i / 24
        d = Vector((math.cos(a), math.sin(a), 0)); t = Vector((-math.sin(a), math.cos(a), 0)) * 0.05
        ps.append(V(new_obj('seam', [d * 18 - t + Vector((0, 0, .012)), d * 40.5 - t + Vector((0, 0, .012)), d * 40.5 + t + Vector((0, 0, .012)), d * 18 + t + Vector((0, 0, .012))], [(0, 1, 2, 3)], False), DARK, 0.7))
    ps.append(flat_ring(40.6, 41.4, 0.016, ORANGE, 96))
    ps.append(V(lathe('kerb', [(43.3, 0.0), (43.3, 0.32), (44.1, 0.32), (44.35, 0.1), (44.35, -1.3), (43.2, -1.9), (40.0, -2.0), (0, -2.0)], 96, 'Z', sharp=25), LIGHT, 0.55, 0.1))
    ps.append(V(lathe('stripe', [(44.36, -0.95), (44.40, -0.90), (44.40, -0.45), (44.36, -0.40)], 96, 'Z', sharp=25), ORANGE, 0.5))
    n = 96
    for i in range(n):
        a = TAU * i / n
        if i % 2 == 0:
            ps.append(V(cyl('post', 0.05, 1.05, at(a, 43.7, 0.80), 'Z', 6, 0), STEEL, 0.35, 0.8))
    for z, r in ((0.75, 0.032), (1.32, 0.055)):
        ps.append(V(tube('rail', [at(TAU * i / n, 43.7, z) for i in range(n + 1)], r, 6, caps=False), STEEL, 0.35, 0.8))
    for i in range(24):
        ps.append(V(sphere('lamp', 0.11, at(TAU * (i + .5) / 24, 43.72, 0.42), 8, 5), COOL if i % 3 else ORANGE, 0.3, 0, 2.0))
    # ---- the house: a round core with the control room on top, and two long cabins
    cy = 29.0
    ps.append(V(lathe('core', [(5.4, 0), (5.4, 0.5), (5.0, 0.9), (5.0, 7.6), (5.5, 8.2), (5.5, 8.7)], 40, 'Z', (0, cy, 0), sharp=25), WHITE, 0.55))
    ps.append(V(lathe('cband', [(5.06, 5.9), (5.1, 5.95), (5.1, 6.55), (5.06, 6.6)], 40, 'Z', (0, cy, 0), sharp=25), ORANGE, 0.5))
    ps.append(V(lathe('glass', [(5.35, 8.7), (6.0, 11.0)], 40, 'Z', (0, cy, 0), sharp=5), GLASS, 0.06, 0.5))
    ps.append(V(lathe('inner', [(0, 8.75), (4.8, 8.75), (4.9, 9.2), (0, 9.2)], 24, 'Z', (0, cy, 0)), WARM, 0.5, 0, 0.5))
    for i in range(20):
        a = TAU * i / 20
        ps.append(V(tube('mull', [(math.cos(a) * 5.38, cy + math.sin(a) * 5.38, 8.7), (math.cos(a) * 6.03, cy + math.sin(a) * 6.03, 11.0)], 0.07, 5), WHITE, 0.5))
    ps.append(V(lathe('roof', [(6.05, 11.0), (6.4, 11.1), (6.4, 11.45), (5.2, 11.9), (1.6, 12.3), (0, 12.3)], 40, 'Z', (0, cy, 0), sharp=30), WHITE, 0.5))
    ps.append(V(cyl('mast', 0.22, 9.0, (0, cy, 16.8), 'Z', 10, r2=0.10), STEEL, 0.4, 0.9))
    for z, w in ((15.0, 2.6), (17.4, 1.9), (19.6, 1.2)):
        ps.append(V(box('yard', (w * 2, 0.10, 0.10), (0, cy, z), 0.02, 1), STEEL, 0.4, 0.9))
        for sx in (-1, 1):
            ps.append(V(box('ant', (0.16, 0.5, 0.7), (sx * w, cy, z), 0.03, 1), WHITE, 0.5))
    ps.append(V(sphere('top', 0.24, (0, cy, 21.4), 12, 8), RED, 0.3, 0, 3.0))
    for sx in (-1, 1):
        cx = sx * 15.5; y = cy - 1.0
        ps.append(V(lathe('cabin', [(0, -8.0), (1.7, -7.9), (2.6, -7.2), (2.85, -6.4), (2.85, 6.4), (2.6, 7.2), (1.7, 7.9), (0, 8.0)], 32, 'X', (cx, y, 2.75), sharp=30), WHITE, 0.55))
        for k in (-4.6, -1.6, 1.6, 4.6):
            ps.append(V(lathe('hoop', [(2.88, k - 0.16), (2.97, k - 0.12), (2.97, k + 0.12), (2.88, k + 0.16)], 32, 'X', (cx, y, 2.75)), LIGHT, 0.5))
        ps += [V(box('sill', (15.2, 5.0, 0.9), (cx, y, 0.45), 0.1, 2), GREY, 0.6, 0.3)]
        ps += window_band('w', (11.4, 0.14, 0.95), (cx, y - 2.80, 3.2), 7, 0.75, seed=5 + sx)
        ps.append(V(cyl('tun', 1.5, 6.0, (sx * 6.6, y, 2.4), 'X', 20), LIGHT, 0.5))
        ps.append(V(box('stripe', (12.6, 0.16, 0.22), (cx, y - 2.76, 2.25), 0.02, 1), ORANGE, 0.5))
        for k in (-1, 1):
            ps.append(V(box('unit', (1.9, 1.5, 0.9), (cx + k * 3.4, y + 0.2, 5.75), 0.08, 1), GREY, 0.6, 0.3))
    ps.append(V(box('door', (1.7, 0.5, 2.5), (0, cy - 5.1, 1.25), 0.08, 2), DARK, 0.4, 0.5))
    ps.append(V(box('dlamp', (1.7, 0.16, 0.14), (0, cy - 5.42, 2.75), 0.02, 1), WARM, 0.4, 0, 2.2))
    for sx in (-1, 1):
        ps.append(V(box('hand', (0.08, 0.10, 1.0), (sx * 1.05, cy - 5.32, 1.4), 0.02, 1), ORANGE, 0.5))
    # ---- the refinery: what the air is sieved for, and where it is kept
    for i in range(4):
        x, y = 32.5 - abs(i - 1.5) * 1.5, 13.0 - i * 7.0
        ps.append(V(sphere('tank', 2.55, (x, y, 3.3), 28, 14), WHITE, 0.45))
        ps.append(V(lathe('belt', [(2.57, -0.22), (2.62, -0.18), (2.62, 0.18), (2.57, 0.22)], 28, 'Z', (x, y, 3.3)), ORANGE, 0.5))
        ps.append(V(lathe('foot', [(2.2, 0), (2.2, 0.35), (1.7, 0.7), (1.55, 1.7)], 24, 'Z', (x, y, 0), sharp=25), GREY, 0.6, 0.3))
        ps.append(V(cyl('neck', 0.35, 1.0, (x, y, 6.2), 'Z', 12), STEEL, 0.4, 0.8))
    ps.append(V(tube('pipe', [(31.4, 13, 6.6), (32.8, 9.5, 6.6), (33.2, 2.5, 6.6), (32.8, -4.5, 6.6), (31.4, -8, 6.6)], 0.16, 8), STEEL, 0.35, 0.9))
    ps.append(V(tube('pipe2', [(31.4, 13, 6.6), (27.5, 19.5, 6.6), (24.6, 23.6, 5.2), (23.4, 25.4, 3.4)], 0.16, 8), STEEL, 0.35, 0.9))
    # ---- a dish on the other side
    ps.append(V(lathe('dfoot', [(1.9, 0), (1.9, 0.4), (1.1, 1.0), (0.9, 5.2)], 24, 'Z', (-33, 6, 0), sharp=25), LIGHT, 0.6))
    dish = lathe('dish', [(0, 0), (1.6, 0.25), (3.2, 1.0), (4.6, 2.2), (4.66, 2.12), (3.2, 0.86), (1.6, 0.08), (0, -0.2)], 40, 'Z')
    V(dish, WHITE, 0.5); xform(dish, rot=(0.55, -0.75, 0.0), loc=(-33, 6, 5.6)); ps.append(dish)
    horn = cyl('horn', 0.26, 0.7, (0, 0, 3.6), 'Z', 12); V(horn, GREY, 0.5, 0.5); xform(horn, rot=(0.55, -0.75, 0.0), loc=(-33, 6, 5.6)); ps.append(horn)
    for i in range(3):
        a = TAU * i / 3
        st = tube('stay', [(math.cos(a) * 3.4, math.sin(a) * 3.4, 1.15), (math.cos(a) * 0.2, math.sin(a) * 0.2, 3.5)], 0.05, 5); V(st, STEEL, 0.4, 0.8)
        xform(st, rot=(0.55, -0.75, 0.0), loc=(-33, 6, 5.6)); ps.append(st)
    # ---- the ring that carries it all: 24 cells, a little bulged
    RR, rr, zc, N, M = 63.0, 12.0, -14.5, 144, 24
    v, f = [], []
    for i in range(N):
        a = TAU * i / N
        cell = abs(math.sin(a * 12.0)) ** 0.5
        k = rr * (0.955 + 0.045 * cell)
        for j in range(M):
            b = TAU * j / M
            v.append((math.cos(a) * (RR + math.cos(b) * k), math.sin(a) * (RR + math.cos(b) * k), zc + math.sin(b) * k * 0.92))
    for i in range(N):
        for j in range(M):
            f.append((i * M + j, ((i + 1) % N) * M + j, ((i + 1) % N) * M + (j + 1) % M, i * M + (j + 1) % M))
    ring = new_obj('envelope', v, f, True); fix_normals(ring); auto_smooth(ring, 60)
    def skin(c, n):
        r = math.hypot(c.x, c.y) - RR; z = c.z - zc
        b = math.degrees(math.atan2(z, r)) % 360
        cell = int((math.atan2(c.y, c.x) + math.pi) / TAU * 24 + 1e-3)
        if 14 < b < 30 or 345 < b < 352: return ORANGE
        if 200 < b < 340: return (0.52, 0.54, 0.58)
        return [k * (0.97 + 0.03 * (cell % 2)) for k in (0.87, 0.875, 0.88)]
    ps.append(V(ring, WHITE, 0.55, fn=skin))
    for i in range(24):                      # seams
        a = TAU * i / 24
        ps.append(V(tube('hoop', [(math.cos(a) * (RR + math.cos(TAU * j / 16) * rr * 0.965), math.sin(a) * (RR + math.cos(TAU * j / 16) * rr * 0.965), zc + math.sin(TAU * j / 16) * rr * 0.965 * 0.92) for j in range(17)], 0.16, 5, caps=False), GREY, 0.6))
    for i in range(12):                      # struts and cables
        a = TAU * (i + 0.5) / 12
        ps.append(V(tube('strut', [at(a, 41.5, -1.7), at(a, RR - rr * 0.86, zc + 3.6)], 0.55, 10), LIGHT, 0.5, 0.2))
        ps.append(V(tube('strut2', [at(a, 26.0, -2.0), at(a, RR - rr * 0.98, zc - 2.4)], 0.32, 8), STEEL, 0.4, 0.7))
        ps.append(V(lathe('shoe', [(0, 0), (1.7, 0.0), (1.3, 0.7), (0, 0.8)], 16, 'Z', (0, 0, 0)), GREY, 0.5, 0.4))
        xform(ps[-1], rot=(0, -math.pi / 2 - 0.35, a), loc=at(a, RR - rr * 0.90, zc + 3.4))
        for da in (-0.13, 0.13):
            ps.append(V(tube('cable', [at(a, 43.6, -1.4), at(a + da, RR - rr * 0.45, zc + rr * 0.80)], 0.07, 5), DARK, 0.5, 0.4))
    # ---- under the deck: ribs, machines and a keel that hangs down into the clouds
    for i in range(12):
        a = TAU * (i + 0.5) / 12
        ps.append(V(box('rib', (36.0, 0.5, 1.3), (0, 0, 0), 0.05, 1), GREY, 0.6, 0.4)); xform(ps[-1], loc=(25.0, 0, -2.6)); xform(ps[-1], rot=(0, 0, a))
    ps.append(V(lathe('hub', [(9.5, -2.0), (9.5, -7.5), (8.4, -9.0), (6.0, -9.8), (4.6, -13.0), (3.2, -19.0), (2.4, -24.0), (0, -24.5)], 40, 'Z', sharp=28), LIGHT, 0.55, 0.1))
    ps.append(V(lathe('hband', [(9.56, -5.6), (9.62, -5.5), (9.62, -4.5), (9.56, -4.4)], 40, 'Z'), ORANGE, 0.5))
    for i in range(10):
        a = TAU * i / 10
        ps.append(V(box('grille', (0.3, 3.0, 2.0), (0, 0, 0), 0.05, 1), DARK, 0.5, 0.5)); xform(ps[-1], loc=(9.5, 0, -7.0)); xform(ps[-1], rot=(0, 0, a))
    ps.append(V(cyl('boom', 0.5, 34, (0, 0, -41), 'Z', 12, r2=0.7), STEEL, 0.4, 0.8))
    for z in (-30, -38, -46, -54):
        ps.append(V(lathe('collar', [(0.6, -0.35), (1.15, -0.2), (1.15, 0.2), (0.6, 0.35)], 16, 'Z', (0, 0, z)), ORANGE if z in (-38, -54) else LIGHT, 0.5))
    ps.append(V(sphere('probe', 2.2, (0, 0, -59.5), 28, 14), WHITE, 0.45))
    ps.append(V(sphere('low', 0.30, (0, 0, -61.9), 12, 8), RED, 0.3, 0, 3.0))
    # ---- four fans against the wind
    for i in range(4):
        a = TAU * (i + 0.5) / 4
        parts = [V(lathe('duct', [(4.3, -1.7), (4.9, -1.5), (5.15, 0), (4.9, 1.6), (4.45, 1.9), (4.2, 1.6), (4.2, -1.4), (4.3, -1.7)], 36, 'Y', sharp=30), WHITE, 0.5),
                 V(lathe('lip', [(5.16, -0.35), (5.22, -0.3), (5.22, 0.3), (5.16, 0.35)], 36, 'Y'), ORANGE, 0.5),
                 V(lathe('nose', [(0, 1.6), (0.7, 1.2), (0.95, 0.2), (0.9, -1.0), (0.4, -1.9), (0, -2.0)], 20, 'Y'), GREY, 0.4, 0.6)]
        for k in range(9):
            b = TAU * k / 9
            bl = box('blade', (3.4, 0.10, 0.85), (0, 0, 0), 0.02, 1, rot=(0.55, 0, 0)); xform(bl, loc=(2.5, 0.2, 0)); xform(bl, rot=(0, b, 0)); parts.append(V(bl, DARK, 0.35, 0.7))
        for k in range(3):
            b = TAU * k / 3 + 0.5
            vn = box('vane', (3.6, 1.2, 0.14), (0, 0, 0), 0.02, 1); xform(vn, loc=(2.5, -1.0, 0)); xform(vn, rot=(0, b, 0)); parts.append(V(vn, LIGHT, 0.5))
        parts.append(V(tube('arm', [(-4.9, 0, 0), (-7.4, 0, -0.5)], 0.7, 10), LIGHT, 0.5))
        for o in parts:
            xform(o, loc=(RR + rr + 6.4, 0, zc + 1.5)); xform(o, rot=(0, 0, a)); ps.append(o)
        ps.append(V(sphere('nav', 0.34, at(a, RR + rr + 11.8, zc + 1.5), 10, 6), RED if i % 2 else CYAN, 0.3, 0, 3.0))
    for i in range(8):
        a = TAU * i / 8
        ps.append(V(sphere('nav', 0.30, at(a, RR, zc + rr * 0.92 + 0.15), 10, 6), RED, 0.3, 0, 2.6))
    return ps


def canister():
    """Helium-3 from the refinery, ready to be fetched: a bottle in a frame."""
    ps = [V(lathe('bottle', [(0, 0.16), (0.26, 0.17), (0.36, 0.26), (0.38, 0.36), (0.38, 1.12), (0.34, 1.26), (0.22, 1.35), (0.10, 1.38), (0.10, 1.46), (0, 1.47)], 28, 'Z', sharp=40), WHITE, 0.35, 0.1)]
    ps.append(V(lathe('glow', [(0.385, 0.62), (0.40, 0.64), (0.40, 0.90), (0.385, 0.92)], 28, 'Z', sharp=30), (1.0, 0.74, 0.25), 0.3, 0, 1.4))
    ps.append(V(lathe('band', [(0.385, 1.0), (0.395, 1.01), (0.395, 1.07), (0.385, 1.08)], 28, 'Z'), ORANGE, 0.5))
    ps.append(V(cyl('valve', 0.07, 0.14, (0, 0, 1.52), 'Z', 12, 0.01), STEEL, 0.3, 0.9))
    ps.append(V(box('base', (1.0, 1.0, 0.12), (0, 0, 0.08), 0.03, 2), GREY, 0.5, 0.5))
    for sx in (-1, 1):
        for sy in (-1, 1):
            ps.append(V(tube('post', [(sx * 0.44, sy * 0.44, 0.10), (sx * 0.44, sy * 0.44, 1.52)], 0.035, 8), STEEL, 0.35, 0.8))
    c = [(-0.44, -0.44, 1.52), (0.44, -0.44, 1.52), (0.44, 0.44, 1.52), (-0.44, 0.44, 1.52)]
    for i in range(4):
        ps.append(V(tube('top', [c[i], c[(i + 1) % 4]], 0.035, 8), STEEL, 0.35, 0.8))
    return ps


def venera():
    """Venera 13: a pressure ball on a ring, a drum above it, and the disc that braked its fall."""
    ps = [V(lathe('ringfoot', [(1.05, 0.02), (1.38, 0.0), (1.42, 0.12), (1.30, 0.30), (1.05, 0.30), (1.0, 0.15), (1.05, 0.02)], 40, 'Z', sharp=30), (0.62, 0.55, 0.45), 0.6, 0.4)]
    ps.append(V(sphere('ball', 0.70, (0, 0, 1.12), 32, 18), (0.66, 0.60, 0.50), 0.5, 0.35))
    for i in range(12):
        a = TAU * i / 12
        ps.append(V(tube('leg', [(math.cos(a) * 1.18, math.sin(a) * 1.18, 0.28), (math.cos(a) * 0.60, math.sin(a) * 0.60, 0.86)], 0.035, 6), STEEL, 0.4, 0.8))
    for i in range(24):                      # the teeth that kept it steady in the hot wind
        a = TAU * i / 24
        ps.append(V(box('tooth', (0.16, 0.03, 0.22), (0, 0, 0), 0.005, 1), LIGHT, 0.5, 0.5)); xform(ps[-1], loc=(1.44, 0, 0.12)); xform(ps[-1], rot=(0, 0, a))
    ps.append(V(lathe('drum', [(0.44, 1.72), (0.50, 1.78), (0.50, 2.42), (0.42, 2.50)], 28, 'Z', sharp=30), LIGHT, 0.5, 0.4))
    ps.append(V(lathe('disc', [(0.42, 2.44), (1.08, 2.50), (1.10, 2.54), (0.42, 2.56), (0.30, 2.62), (0, 2.62)], 40, 'Z', sharp=25), WHITE, 0.5, 0.2))
    ps.append(V(lathe('coil', [(0.30, 2.6), (0.34, 2.64), (0.34, 3.02), (0.28, 3.06), (0, 3.06)], 24, 'Z', sharp=30), GREY, 0.5, 0.5))
    for i in range(7):
        ps.append(V(lathe('wind', [(0.34, 2.67 + i * 0.05), (0.375, 2.69 + i * 0.05), (0.34, 2.71 + i * 0.05)], 24, 'Z'), (0.55, 0.36, 0.20), 0.4, 0.7))
    for sx in (-1, 1):                       # camera ports, and their caps on the ground
        ps.append(V(cyl('cam', 0.11, 0.24, (sx * 0.62, 0.30, 1.42), 'X', 14), DARK, 0.3, 0.6))
        ps.append(V(lathe('cap', [(0, 0.10), (0.09, 0.08), (0.12, 0.0)], 14, 'Z', (sx * 1.9, 0.75, 0.0)), LIGHT, 0.5, 0.4))
    ps.append(V(tube('arm', [(0.35, 1.05, 0.30), (0.42, 1.65, 0.38), (0.44, 1.98, 0.05)], 0.03, 6), STEEL, 0.4, 0.8))
    ps.append(V(box('foot', (0.16, 0.16, 0.05), (0.44, 1.98, 0.03), 0.01, 1), STEEL, 0.4, 0.8))
    for i in range(5):                       # colour chart
        ps.append(V(box('chart', (0.09, 0.02, 0.10), (-0.55 + i * 0.09, 1.36, 0.36), 0.002, 1), [(0.7, 0.2, 0.15), (0.2, 0.5, 0.25), (0.2, 0.3, 0.7), (0.8, 0.8, 0.78), (0.3, 0.3, 0.3)][i], 0.7))
    return ps


ALL = {
    'station': (station, 1), 'venera': (venera, 1), 'canister': (canister, 1),
    'base_pad': (base_pad, 1), 'base_tower': (base_tower, 1), 'base_hangar': (base_hangar, 1), 'base_dome': (base_dome, 1), 'base_dish': (base_dish, 0),
    'solar_array': (solar_array, 1), 'light_mast': (light_mast, 1), 'container': (container, 1),
    'shard': (shard, 0), 'monolith': (monolith, 1), 'gate': (gate, 0),
    'crystal_ice': (lambda: crystal('crystal_ice', (0.45, 0.80, 1.0), 0.35, 3), 1), 'crystal_helium': (lambda: crystal('crystal_helium', (1.0, 0.80, 0.30), 0.6, 5, 7, 0.9), 1),
    'crystal_sulfur': (lambda: crystal('crystal_sulfur', (0.95, 0.80, 0.10), 0.12, 7, 12, 0.7, 0.3), 1), 'crystal_tholin': (lambda: crystal('crystal_tholin', (0.95, 0.30, 0.10), 0.30, 9, 8, 0.8, 0.25), 1),
    'crystal_nitrogen': (lambda: crystal('crystal_nitrogen', (0.80, 0.72, 1.0), 0.45, 13, 9, 1.1), 1),
    'ore_iron': (lambda: ore('ore_iron', (0.34, 0.20, 0.15), 2, (0.75, 0.52, 0.40)), 1), 'ore_titanium': (lambda: ore('ore_titanium', (0.30, 0.31, 0.33), 4, (0.75, 0.80, 0.88)), 1),
    'ore_carbon': (lambda: ore('ore_carbon', (0.10, 0.10, 0.11), 6, (0.30, 0.31, 0.34)), 1),
    'apollo': (apollo, 1), 'perseverance': (perseverance, 1), 'huygens': (huygens, 1), 'newhorizons': (newhorizons, 1), 'beacon': (beacon, 1), 'drill': (drill, 1),
    'tree1': (lambda: tree(1, 9.0), 1), 'tree2': (lambda: tree(2, 7.0), 1),
}

names = list(ALL) if WHICH == 'all' else WHICH.split(',')
for nm in names:
    reset()
    fn, single = ALL[nm]
    obs = fn()
    if single and len(obs) > 1:
        obs = [join(obs, nm)]
    elif single:
        obs[0].name = nm
    for o in obs:
        merge(o, 1e-5) if False else None
        bake_vertex_ao(o, 32 if tris(o) > 20000 else 48, 1.5 if nm.startswith(('crystal', 'ore', 'shard')) else 5.0, 0.9, [x for x in obs if x is not o])
    export(os.path.join(OUT, nm + '.glb'), obs)
    if PREVIEW:
        lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
        for o in obs:
            for v in o.data.vertices:
                c = o.location + v.co
                for k in range(3): lo[k] = min(lo[k], c[k]); hi[k] = max(hi[k], c[k])
        preview(os.path.join(WORK, nm + '.png'), tuple((lo + hi) / 2), max((hi - lo).length * 1.25, 1.5), 28, 16, (560, 420), 14, 45, vcol=True, sun=(38, -40), ground=0.0 if lo.z < 0.05 else None)
