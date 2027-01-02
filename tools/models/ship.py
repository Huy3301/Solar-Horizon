"""The player's ship, S.V. Horizon. ship.py <out_dir> <work_dir> [preview|bake]"""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
from baker import Kit
import bpy, bmesh
import numpy as np
from mathutils import Vector

OUT, WORK, MODE = sys.argv[1], sys.argv[2], (sys.argv[3] if len(sys.argv) > 3 else 'preview')
os.makedirs(WORK, exist_ok=True)
sc = reset()
SLOTS = ['white', 'dark', 'orange', 'metal', 'gun', 'glass', 'lamp']
KIT = Kit(SLOTS, WORK)


def mats(ob, default='white', fn=None):
    return KIT.assign(ob, default, fn)


parts = []
P = parts.append
flight_surfaces = []                    # also visible through the cockpit side windows
W = flight_surfaces.append

# ------------------------------------------------------------------ fuselage
hull_keys = [
    # y, half width, top, bottom, exp top, exp bottom, x0, z0
    (-6.3, 1.35, 0.85, 0.62, 3.2, 4.0, 0, 0.12),
    (-5.6, 1.62, 1.02, 0.74, 3.0, 4.0, 0, 0.10),
    (-3.0, 1.80, 1.14, 0.86, 3.1, 4.2, 0, 0.04),
    (0.0, 1.78, 1.16, 0.90, 2.5, 4.2, 0, 0.0),
    (2.4, 1.62, 1.41, 0.88, 2.5, 4.0, 0, 0.0),
    (4.0, 1.42, 1.36, 0.80, 2.45, 3.6, 0, 0.0),
    (5.4, 1.14, 0.80, 0.68, 2.1, 3.0, 0, -0.04),
    (6.8, 0.86, 0.39, 0.50, 2.6, 2.5, 0, -0.10),
    (7.9, 0.48, 0.20, 0.27, 2.35, 2.1, 0, -0.17),
    (8.45, 0.10, 0.05, 0.07, 2.0, 2.0, 0, -0.22)]
frames = [2.55, 2.63, 3.55, 3.61, 4.62, 4.68, 5.72, 5.80]
ys = sorted(set(list(np.linspace(-6.3, 2.4, 26)) + frames + list(np.linspace(2.75, 5.6, 10)) + list(np.linspace(6.0, 8.45, 14))))
hull = loft('hull', hull_keys, n=56, ys=ys)


NSEG = 56


def hull_faces(ob):
    """Canopy and tiles follow the hull's own grid, so every border is a clean line."""
    for idx, p in enumerate(ob.data.polygons):
        c = p.center
        slot = 'white'
        if idx < (len(ys) - 1) * NSEG:
            i = idx % NSEG
            i0 = 5 if c.y > 4.65 else (4 if c.y > 3.58 else 3)
            side = min(i, NSEG // 2 - 1 - i)
            if 2.54 < c.y < 5.81 and i < NSEG // 2 and side >= i0 - 1:
                ribs = any(a < c.y < b for a, b in ((2.5, 2.64), (3.54, 3.62), (4.61, 4.69), (5.71, 5.81)))
                slot = 'gun' if ribs or side == i0 - 1 else 'glass'
            elif i >= NSEG // 2 + 2 and i < NSEG - 2:
                slot = 'dark'
        if slot == 'white':
            if c.y > 7.35: slot = 'dark'
            elif 5.81 < c.y and c.z > 0.14 and abs(c.x) < 0.42: slot = 'orange'
            elif -5.55 < c.y < -4.6 and c.z > 0.1: slot = 'orange'
            elif -4.60 < c.y < -4.1 and c.z > 0.1: slot = 'dark'
        p.material_index = SLOTS.index(slot)


mats(hull)
hull_faces(hull)
# sink the panes a little so the frame stands proud
bm = bmesh.new(); bm.from_mesh(hull.data)
panes = [f for f in bm.faces if f.material_index == SLOTS.index('glass')]
r = bmesh.ops.inset_region(bm, faces=panes, thickness=0.035, depth=-0.035, use_even_offset=True)
for f in r['faces']:
    f.material_index = SLOTS.index('gun')
bm.to_mesh(hull.data); bm.free()
auto_smooth(hull, 32)
P(hull)

# dorsal spine with radiators
spine = loft('spine', [(-6.36, 0.26, 0.16, 0.4, 3.0, 4, 0, 0.92), (-5.9, 0.38, 0.36, 0.5, 2.8, 4, 0, 0.97), (-5.0, 0.44, 0.50, 0.6, 2.6, 4, 0, 0.98), (-1.0, 0.46, 0.44, 0.6, 2.6, 4, 0, 1.0), (1.4, 0.34, 0.26, 0.6, 2.4, 4, 0, 1.0), (2.45, 0.12, 0.06, 0.5, 2, 4, 0, 1.1)], n=28, steps=26)
P(mats(spine, 'dark', lambda c, n: 'orange' if c.z > 1.31 and abs(c.x) < 0.22 else None))
for sx in (-1, 1):
    for i in range(9):
        y = -4.4 + i * 0.52
        fin = box('fin', (0.62, 0.09, 0.31), (sx * 0.72, y, 1.10 - 0.012 * i), 0.018, 1, rot=(-0.4, sx * 0.42, 0))
        P(mats(fin, 'gun'))
    rail = box('rail', (0.07, 4.9, 0.10), (sx * 1.02, -2.25, 0.99), 0.02, 2, rot=(0, sx * 0.42, 0))
    P(mats(rail, 'metal'))


# ------------------------------------------------------------------ wings
def airfoil(chord, thick, n=9):
    pts = []
    for i in range(n + 1):
        t = 1 - math.cos(math.pi / 2 * i / n)
        z = thick * (1.75 * math.sqrt(t) - 1.0 * t - 0.75 * t * t)
        pts.append((t, max(z, 0.006 / chord)))
    top = [(-t * chord, z * chord) for t, z in pts]
    bot = [(-t * chord, -z * chord * 0.62) for t, z in reversed(pts)]
    return top + bot[:-1]


def wing(name, rows, n=9):
    """rows: (x, z, leading edge y, chord, thickness, twist up direction)"""
    v, f = [], []
    for x, z, le, ch, th, tilt in rows:
        ct, st = math.cos(tilt), math.sin(tilt)
        for (y, h) in airfoil(ch, th, n):
            v.append((x - h * st, le + y, z + h * ct))
    m = len(airfoil(1, 0.1, n))
    for j in range(len(rows) - 1):
        for i in range(m):
            a = j * m + i; b = j * m + (i + 1) % m
            f.append((a, b, b + m, a + m))
    f.append(tuple(reversed(range(m)))); f.append(tuple(range((len(rows) - 1) * m, len(rows) * m)))
    ob = new_obj(name, v, f)
    fix_normals(ob); auto_smooth(ob, 38)
    return ob


rows = []
for t in (0.0, 0.16, 0.3, 0.46, 0.55, 0.59, 0.66, 0.8, 0.86, 0.92, 1.0):
    x = 1.35 + t * 5.0
    le = 2.6 - 6.6 * t ** 0.92
    te = -5.9 - 0.75 * t
    rows.append((x, -0.30 - 0.25 * t, le, le - te, 0.075 - 0.012 * t, 0.0))
w = wing('wing', rows)
def wing_rule(c, n):
    span = (c.x - 1.35) / 5.0
    le = 2.6 - 6.6 * max(span, 0) ** 0.92
    if n.z < 0.02 or c.y > le - 0.22: return 'dark'
    if 0.55 < span < 0.59 or 0.8 < span < 0.86: return 'dark'
    if 0.59 < span < 0.8 or span > 0.92: return 'orange'
    return None
mats(w, 'white', wing_rule)
W(w); W(mirror_x(w))
# elevons: cut lines read as moving surfaces
for sx in (-1, 1):
    for x0, x1 in ((2.9 + 0.45, 4.5), (4.6, 6.1)):
        t0, t1 = (x0 - 1.35) / 5, (x1 - 1.35) / 5
        zc = -0.30 - 0.25 * (t0 + t1) / 2
        flap = box('flap', (x1 - x0, 0.95, 0.10), (sx * (x0 + x1) / 2, -6.35 - 0.75 * (t0 + t1) / 2, zc), 0.03, 2, rot=(0, sx * 0.05, 0))
        W(mats(flap, 'white', lambda c, n: 'dark' if n.z < -0.3 else ('orange' if n.y < -0.5 else None)))
# Swept tips. The dark spars are continuous with the wing leading edges.
tip = wing('tip', [
    (6.18, -0.54, -3.75, 3.04, 0.060, 0.12),
    (6.52, -0.50, -4.23, 2.65, 0.064, 0.36),
    (7.24, -0.13, -5.24, 1.80, 0.067, 0.55),
    (7.72,  0.17, -5.94, 1.16, 0.075, 0.55),
    (7.88,  0.27, -6.17, 0.96, 0.080, 0.55)], 6)
mats(tip, 'orange', lambda c, n: 'dark' if c.x > 7.72 or n.z < 0.1 or n.y > 0.2 else None)
W(tip); W(mirror_x(tip))

# Small forward planes at the cockpit sill. Leave the side hatch clear.
chine = wing('chine', [
    (0.86, -0.20, 6.44, 4.1, 0.072, 0.0),
    (1.54, -0.19, 5.08, 2.95, 0.076, 0.0),
    (2.31, -0.11, 3.59, 1.75, 0.078, 0.12),
    (2.55, -0.08, 3.12, 1.36, 0.083, 0.12),
    (2.89, -0.04, 2.43, 0.77, 0.087, 0.12)], 6)
mats(chine, 'white', lambda c, n: 'dark' if n.z < 0.0 or n.y > 0.18 else ('orange' if c.x > 2.31 else None))
W(chine); W(mirror_x(chine))

# ------------------------------------------------------------------ engines
NX, NZ = 2.62, 0.22
cowl = [(0.62, 0.02), (0.70, 0.22), (0.86, 0.34), (0.98, 0.24), (1.05, 0.0), (1.13, -0.6), (1.18, -1.6), (1.19, -2.5), (1.19, -2.67), (1.18, -3.0), (1.15, -3.90), (1.10, -4.4), (0.98, -5.3), (0.94, -5.42), (0.90, -5.42), (0.90, -5.30)]
nac = lathe('nacelle', cowl, 40, 'Y', (NX, -0.75, NZ), sx=1.0, sz=0.94)
def nac_rule(c, n):
    y = c.y + 0.75
    if y > 0.13: return 'metal'
    if -3.90 < y < -3.0 or -2.67 < y < -2.5: return 'orange'
    if -3.0 < y < -2.67 or -4.4 < y < -3.90: return 'dark'
    if c.z > 1.13 and y > -2.5: return 'gun'
    if n.z < -0.55: return 'dark'
    if y < -5.0: return 'gun'
    return None
mats(nac, 'white', nac_rule)
P(nac); P(mirror_x(nac))
intake = lathe('intake', [(0.0, 0.42), (0.16, 0.30), (0.24, 0.05), (0.26, -0.10), (0.64, -0.10), (0.64, 0.05)], 32, 'Y', (NX, -0.80, NZ), sz=0.94)
mats(intake, 'gun', lambda c, n: 'metal' if math.hypot(c.x - NX, c.z - NZ) < 0.27 else None)
P(intake); P(mirror_x(intake))
for i in range(12):
    a = TAU * i / 12
    b = box('blade', (0.07, 0.10, 0.42), (NX + math.cos(a) * 0.44, -0.78, NZ + math.sin(a) * 0.41), 0, 1, rot=(0, math.pi / 2 - a, 0))
    mats(b, 'metal'); P(b); P(mirror_x(b))
# nozzle: petals around a bell
bell = lathe('bell', [(0.80, -5.25), (0.86, -5.6), (0.80, -6.25), (0.74, -6.55), (0.70, -6.55), (0.72, -6.2), (0.66, -5.7), (0.50, -5.35), (0.0, -5.30)], 40, 'Y', (NX, -0.75, NZ), sz=0.97)
mats(bell, 'gun', lambda c, n: 'metal' if c.y < -6.9 else None)
P(bell); P(mirror_x(bell))
for i in range(16):
    a = TAU * (i + 0.5) / 16
    pet = box('petal', (0.305, 1.06, 0.09), (0, 0, 0), 0.024, 1)
    xform(pet, rot=(math.radians(9), 0, 0)); xform(pet, loc=(0, -6.72, 0.86)); xform(pet, rot=(0, math.pi / 2 - a, 0)); xform(pet, loc=(NX, 0, NZ), scale=(1, 1, 0.97))
    mats(pet, 'dark' if i % 4 == 0 else 'gun', lambda c, n: 'metal' if c.y < -7.12 else None)
    P(pet); P(mirror_x(pet))
# engine pylons blend the cowls into the body
py = loft('pylon', [(-5.2, 0.9, 0.22, 0.26, 3, 3, 1.75, 0.05), (-3.0, 1.0, 0.40, 0.36, 3, 3, 1.75, 0.06), (-1.0, 0.95, 0.30, 0.30, 3, 3, 1.75, 0.04), (0.3, 0.5, 0.05, 0.08, 2.5, 2.5, 1.65, 0.0)], n=24, steps=14)
mats(py, 'white', lambda c, n: 'dark' if n.z < -0.3 else None); P(py); P(mirror_x(py))

# The two canted stabilizers follow the nacelles. Broad bands read from the chase camera.
def stabilizer():
    rows = []
    for t in (0, 0.13, 0.26, 0.59, 0.70, 0.86, 0.94, 1):
        le = -2.30 - 3.92 * t
        te = -6.07 - 1.26 * t
        rows.append((NX + 0.18 + t * 1.32, 0.92 + 2.10 * t, le, le - te,
                     0.105 - 0.024 * t, math.atan2(2.1, 1.32)))
    def paint(c, n):
        t = (c.z - 0.92) / 2.1
        if c.y > -2.30 - 3.92 * t - 0.14 or t < 0.26 or t > 0.94:
            return 'dark'
        if 0.59 < t < 0.86:
            return 'orange'
        if c.y < -6.07 - 1.26 * t + 0.22:
            return 'gun'
    return mats(wing('stabilizer', rows, 7), 'white', paint)

stab = stabilizer()
P(stab); P(mirror_x(stab))
for sx in (-1, 1):
    # An armored rail and a recessed bank of gills on each engine shoulder.
    P(mats(box('rail', (0.40, 2.90, 0.18), (sx * 3.42, -3.45, 0.99),
               0.075, 2, rot=(0, sx * 0.7, 0), taper=(0.8, 0.82)), 'dark'))
    for i in range(5):
        P(mats(box('gill', (0.34, 0.115, 0.07), (sx * 3.49, -3.70 + 0.29 * i, 1.07),
                   0.015, 1, rot=(-0.35, sx * 0.7, 0)), 'metal'))
    P(mats(box('guide', (0.12, 0.75, 0.06), (sx * 3.49, -4.32, 1.07),
               0.02, 1, rot=(0, sx * 0.7, 0)), 'lamp'))

# ------------------------------------------------------------------ tail
# Stepped pressure door, flanked by recessed thrusters. Sunrise insignia in relief.
P(mats(box('tailplate', (2.48, 0.25, 1.32), (0, -6.30, 0.20), 0.11, 2), 'dark'))
P(mats(box('frame', (1.51, 0.16, 1.08), (0, -6.43, 0.20), 0.07, 2), 'orange'))
P(mats(box('door', (1.28, 0.10, 0.90), (0, -6.50, 0.20), 0.045, 2), 'gun'))
sun = cyl('sun', 0.275, 0.032, (0, -6.55, 0.24), 'Y', 24, 0.008)
for v in sun.data.vertices:
    if v.co.z < 0.24:
        v.co.z = 0.24 + (v.co.z - 0.24) * 0.12
P(mats(sun, 'orange'))
P(mats(box('horizon', (0.94, 0.035, 0.058), (0, -6.55, 0.13), 0.012, 1), 'lamp'))
for sx in (-1, 1):
    P(mats(box('hinge', (0.28, 0.15, 0.17), (sx * 0.38, -6.53, -0.28), 0.035), 'metal'))
    for z in (0.35, -0.05):
        apu = lathe('apu', [(0.19, 0.0), (0.17, -0.24), (0.12, -0.24), (0.08, -0.05), (0, -0.05)],
                    14, 'Y', (sx * 1.0, -6.39, z))
        P(mats(apu, 'gun', lambda c, n: 'metal' if c.y < -6.62 else None))
    P(mats(box('lampbar', (0.37, 0.075, 0.11), (sx * 0.99, -6.435, 0.66), 0.026), 'lamp'))

# ------------------------------------------------------------------ details
for sx in (-1, 1):
    # thruster quads fore and aft
    for (x, y, z, ry) in ((0.98, 6.0, -0.02, 0.9), (1.60, -5.1, 0.62, 0.7)):
        q = box('quad', (0.16, 0.52, 0.40), (sx * x, y, z), 0.04, 2, rot=(0, sx * (math.pi / 2 - ry) * 0.35, 0)); P(mats(q, 'gun'))
        for dy, dz in ((0.13, 0.09), (-0.13, 0.09), (0.13, -0.09), (-0.13, -0.09)):
            P(mats(cyl('rcs', 0.045, 0.12, (sx * (x + 0.10), y + dy, z + dz), 'X', 12, 0.0, 0.06 if sx > 0 else 0.03), 'metal'))
    # side hatches and handrails
    P(mats(box('hatch', (0.06, 1.15, 0.95), (sx * 1.73, 1.0, 0.12), 0.05, 3, rot=(0, sx * -0.05, 0)), 'white', lambda c, n: None))
    P(mats(tube('handrail', [(sx * 1.76, 0.30, 0.42), (sx * 1.86, 0.32, 0.44), (sx * 1.86, 0.32, -0.20), (sx * 1.76, 0.30, -0.22)], 0.022, 8), 'metal'))
    P(mats(box('strake', (0.09, 2.7, 0.10), (sx * 1.52, 3.55, -0.42), 0.03, 2, rot=(0, 0, sx * 0.125)), 'orange'))
    # belly lift jets
    for (x, y, r) in ((0.72, 5.0, 0.24), (3.7, -4.4, 0.34)):
        z = -0.66 if y > 0 else -0.60
        P(mats(lathe('lift', [(r * 1.25, 0.10), (r * 1.28, -0.02), (r * 1.15, -0.10), (r * 0.95, -0.10), (r * 0.72, 0.06), (0, 0.08)], 24, 'Z', (sx * x, y, z)), 'gun', lambda c, n: 'metal' if c.z < z - 0.05 else None))
    P(mats(box('pitot', (0.03, 0.9, 0.03), (sx * 0.34, 8.1, -0.2), 0.008, 1), 'metal'))
    W(mats(box('navl', (0.09, 0.52, 0.08), (sx * 7.89, -6.77, 0.27), 0.02, 2), 'lamp'))
# sensor turret under the chin
P(mats(sphere('sensor', 0.27, (0, 5.9, -0.68), 24, 12), 'gun', lambda c, n: 'glass' if n.y > 0.35 and abs(n.x) < 0.45 and n.z < 0.5 else None))
P(mats(cyl('collar', 0.32, 0.14, (0, 5.9, -0.54), 'Z', 24), 'metal'))
# Low-profile dorsal phased array. No dish obstructing the view along the spine.
P(mats(box('array', (0.86, 1.32, 0.34), (0, -5.33, 1.47), 0.10, 2,
           rot=(0.1, 0, 0), taper=(0.7, 0.8)), 'white', lambda c, n: 'glass' if n.z > 0.85 else None))
P(mats(box('tail lamp', (0.48, 0.075, 0.09), (0, -5.94, 1.41), 0.025, 1), 'lamp'))

body = join(parts, 'Ship')
wings = join(flight_surfaces, 'Wings')

# ------------------------------------------------------------------ landing gear (separate, animated)
def leg(name, x, y, top, foot, spread):
    ps = []
    ps.append(mats(tube(name + 's', [(0, 0, 0), (spread, 0, foot + 0.55)], 0.115, 16), 'white'))
    ps.append(mats(tube(name + 'i', [(spread * 0.75, 0, (foot + 0.55) * 0.75), (spread * 1.08, 0, foot + 0.14)], 0.075, 16), 'metal'))
    ps.append(mats(tube(name + 'b1', [(0, 0.55, 0.02), (spread * 0.7, 0.05, (foot + 0.55) * 0.72)], 0.045, 10), 'metal'))
    ps.append(mats(tube(name + 'b2', [(0, -0.55, 0.02), (spread * 0.7, -0.05, (foot + 0.55) * 0.72)], 0.045, 10), 'metal'))
    ps.append(mats(lathe(name + 'p', [(0, 0.16), (0.12, 0.16), (0.20, 0.08), (0.42, 0.05), (0.46, 0.0), (0.40, -0.05), (0, -0.05)], 24, 'Z', (spread * 1.1, 0, foot + 0.05)), 'gun', lambda c, n: 'orange' if n.z > 0.5 and math.hypot(c.x - spread * 1.1, c.y) > 0.24 else None))
    ps.append(mats(cyl(name + 'cuff', 0.139, 0.16, (spread, 0, foot + 0.6), 'Z', 14, 0.015), 'orange'))
    ps.append(mats(cyl(name + 'h', 0.17, 0.9, (0, 0, 0.0), 'Y', 18), 'gun'))
    o = join(ps, name)
    return o, (x, y, top)

GROUND = -2.05
legs = []
for nm, x, y, top, spread in (('GearF', 0.0, 4.2, -0.62, 0.0), ('GearL', -2.62, -3.6, -0.72, -0.35), ('GearR', 2.62, -3.6, -0.72, 0.35)):
    o, pos = leg(nm, x, y, top, GROUND - top, spread)
    legs.append((o, pos))

# engine glow discs (runtime shader), separate object
gl = []
for sx in (-1, 1):
    gl.append(lathe('g', [(0, 0.0), (0.35, 0.0), (0.66, 0.02)], 32, 'Y', (sx * NX, -0.75 - 5.95, NZ), sz=0.97))
glow = join(gl, 'Glow')
for o in (glow,):
    o.data.materials.clear()

print('ship tris', tris(body) + tris(wings), 'legs', [tris(l[0]) for l in legs])

# ------------------------------------------------------------------ materials
FONT = os.environ.get('SH_FONT') or os.path.abspath(os.path.join(
    os.path.dirname(__file__), '../../assets/ui/fonts/Figtree_600SemiBold.ttf'))


def decal_image():
    from PIL import Image, ImageDraw, ImageFont
    im = Image.new('L', (2048, 512), 0); d = ImageDraw.Draw(im)
    f = ImageFont.truetype(FONT, 338)
    d.pieslice((40, 132, 364, 456), 180, 360, fill=255)
    d.rectangle((16, 314, 388, 348), fill=255)
    d.text((435, 22), 'HORIZON', font=f, fill=255)
    f2 = ImageFont.truetype(FONT, 105)
    d.text((45, 372), 'S.V. HORIZON      SH-2048      ADELAIDE', font=f2, fill=200)
    p = os.path.join(WORK, 'decal.png'); im.save(p)
    return bpy.data.images.load(p)


KIT.decal = decal_image()


def ship_decals(m, dec, pos, nrm):
    """The name on both flanks, projected straight onto the hull."""
    side = m('GREATER_THAN', nrm[0], 0.4)
    sidel = m('LESS_THAN', nrm[0], -0.4)
    inb = m('MULTIPLY', m('GREATER_THAN', pos[1], 1.9), m('LESS_THAN', m('ABSOLUTE', pos[0]), 1.75))
    v = m('DIVIDE', m('ADD', pos[2], 0.145), 0.49)
    d1 = dec(m('DIVIDE', m('SUBTRACT', pos[1], 2.15), 2.4), v, m('MULTIPLY', side, inb))
    d2 = dec(m('DIVIDE', m('SUBTRACT', 4.55, pos[1]), 2.4), v, m('MULTIPLY', sidel, inb))
    return m('MAXIMUM', d1, d2)


def wing_decals(m, dec, pos, nrm):
    # Follow the chord inside each orange stripe, from the flap towards the bow.
    top = m('GREATER_THAN', nrm[2], 0.75)
    u = m('DIVIDE', m('ADD', pos[1], 5.94), 2.45)
    v = m('DIVIDE', m('SUBTRACT', 5.13, m('ABSOLUTE', pos[0])), 0.61)
    return m('MAXIMUM',
        dec(u, v, m('MULTIPLY', top, m('GREATER_THAN', pos[0], 4.3))),
        dec(m('SUBTRACT', 1.0, u), v, m('MULTIPLY', top, m('LESS_THAN', pos[0], -4.3))))


KIT.build('white', (0.72, 0.735, 0.75), 0.46, 0.0, var=0.09, decals=ship_decals)
KIT.build('dark', (0.015, 0.031, 0.062), 0.52, 0.0, panel=(0.62, 0.40), line=0.010, var=0.5, wear=0.35, dirt=0.25)
KIT.build('orange', (0.96, 0.16, 0.012), 0.42, 0.0, var=0.10, decals=wing_decals)
KIT.build('metal', (0.52, 0.53, 0.55), 0.34, 1.0, panel=(0.9, 0.6), line=0.006, var=0.12, wear=0.1, dirt=0.35, bump=0.15)
KIT.build('gun', (0.065, 0.10, 0.15), 0.48, 0.6, panel=(0.7, 0.45), line=0.008, var=0.3, wear=0.7, dirt=0.3, bump=0.25)
KIT.build('glass', (0.006, 0.03, 0.053), 0.06, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.03, bump=0.0)
KIT.build('lamp', (0.9, 0.35, 0.12), 0.4, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.0, bump=0.0, emit=(1.0, 0.28, 0.06))

if MODE == 'preview':
    for o, pos in legs:
        o.location = pos
    for i, (az, el, d) in enumerate(((18, 14, 30), (140, 10, 28))):
        preview(os.path.join(WORK, 'ship_%d.png' % i), (0, 0.4, 0.1), d, az, el, (960, 540), 16, 42, sun=(38, -60 + i * 20))
    sys.exit(0)

# ------------------------------------------------------------------ bake
obs = [body, wings] + [l[0] for l in legs]
KIT.unwrap(obs)
for o, pos in legs:           # gear casts no occlusion on the hull: it moves
    o.location = (pos[0], pos[1] + 60, pos[2])
KIT.bake(obs, int(os.environ.get('SH_SIZE', '2048')), OUT, 'ship')
for o, pos in legs:
    o.location = (0, 0, 0)
KIT.finish(obs, {'glass': (1, 0, 0), 'lamp': (0, 1, 0)})
for (o, pos) in legs:
    o.location = pos
export(os.path.join(OUT, 'ship.glb'), obs + [glow], tangents=True)
