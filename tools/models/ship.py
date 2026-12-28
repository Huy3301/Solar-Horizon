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

# ------------------------------------------------------------------ fuselage
hull_keys = [
    # y, half width, top, bottom, exp top, exp bottom, x0, z0
    (-6.3, 1.35, 0.85, 0.62, 3.2, 4.0, 0, 0.12),
    (-5.6, 1.62, 1.02, 0.74, 3.0, 4.0, 0, 0.10),
    (-3.0, 1.80, 1.14, 0.86, 2.7, 4.2, 0, 0.04),
    (0.0, 1.78, 1.16, 0.90, 2.5, 4.2, 0, 0.0),
    (2.4, 1.62, 1.22, 0.88, 2.3, 4.0, 0, 0.0),
    (4.0, 1.42, 1.16, 0.80, 2.2, 3.6, 0, 0.0),
    (5.4, 1.14, 0.80, 0.68, 2.1, 3.0, 0, -0.04),
    (6.8, 0.78, 0.44, 0.50, 2.1, 2.5, 0, -0.10),
    (7.9, 0.40, 0.20, 0.27, 2.0, 2.1, 0, -0.17),
    (8.45, 0.10, 0.05, 0.07, 2.0, 2.0, 0, -0.22)]
frames = [2.55, 2.63, 3.55, 3.61, 4.62, 4.68, 5.72, 5.80]
ys = sorted(set(list(np.linspace(-6.3, 2.4, 26)) + frames + list(np.linspace(2.75, 5.6, 10)) + list(np.linspace(6.0, 8.45, 14))))
hull = loft('hull', hull_keys, n=56, ys=ys)


NSEG = 56


def hull_rule(c, n):
    return None


def hull_faces(ob):
    """Canopy and tiles follow the hull's own grid, so every border is a clean line."""
    for idx, p in enumerate(ob.data.polygons):
        c, nn = p.center, p.normal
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
            elif -4.55 < c.y < -4.1 and c.z > 0.1: slot = 'orange'
        p.material_index = SLOTS.index(slot)


mats(hull, 'white', hull_rule)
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
P(mats(spine, 'white', lambda c, n: 'orange' if -5.75 < c.y < -5.4 else ('gun' if n.y < -0.9 else None)))
for sx in (-1, 1):
    for i in range(13):
        y = -4.4 + i * 0.36
        fin = box('fin', (0.62, 0.045, 0.30), (sx * 0.72, y, 1.10 - 0.012 * i), 0.012, 1, rot=(0, sx * 0.42, 0))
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
for t in np.linspace(0, 1, 11):
    x = 1.35 + t * 5.0
    le = 2.6 - 6.6 * t ** 0.92
    te = -5.9 - 0.75 * t
    rows.append((x, -0.30 - 0.25 * t, le, le - te, 0.075 - 0.012 * t, 0.0))
w = wing('wing', rows)
def wing_rule(c, n):
    span = (c.x - 1.35) / 5.0
    le = 2.6 - 6.6 * max(span, 0) ** 0.92
    if n.z < 0.02 or c.y > le - 0.22: return 'dark'
    if 0.74 < span < 0.86: return 'orange'
    return None
mats(w, 'white', wing_rule)
P(w); P(mirror_x(w))
# elevons: cut lines read as moving surfaces
for sx in (-1, 1):
    for x0, x1 in ((2.9 + 0.45, 4.5), (4.6, 6.1)):
        t0, t1 = (x0 - 1.35) / 5, (x1 - 1.35) / 5
        zc = -0.30 - 0.25 * (t0 + t1) / 2
        flap = box('flap', (x1 - x0, 0.95, 0.10), (sx * (x0 + x1) / 2, -6.35 - 0.75 * (t0 + t1) / 2, zc), 0.03, 2, rot=(0, sx * 0.05, 0))
        P(mats(flap, 'white', lambda c, n: 'dark' if n.z < -0.3 else ('orange' if n.y < -0.5 else None)))
# winglets
for sx in (-1, 1):
    r2 = []
    for t in np.linspace(0, 1, 6):
        r2.append((6.25 + 0.75 * t, -0.52 + 1.75 * t, -3.55 - 2.15 * t, 3.0 - 1.55 * t, 0.055, math.radians(-68)))
    wl = wing('winglet', r2, 7)
    if sx < 0: xform(wl, scale=(-1, 1, 1))
    P(mats(wl, 'white', lambda c, n: 'orange' if c.z > 0.62 else ('dark' if c.y > -3.62 - (c.z + 0.52) / 1.75 * 2.15 - 0.16 else None)))

# ------------------------------------------------------------------ engines
NX, NZ = 2.62, 0.22
cowl = [(0.62, 0.02), (0.70, 0.22), (0.86, 0.34), (0.98, 0.24), (1.05, 0.0), (1.13, -0.6), (1.18, -1.6), (1.18, -3.0), (1.10, -4.4), (0.98, -5.3), (0.94, -5.42), (0.90, -5.42), (0.90, -5.30)]
nac = lathe('nacelle', cowl, 40, 'Y', (NX, -0.75, NZ), sx=1.0, sz=0.94)
def nac_rule(c, n):
    y = c.y + 0.75
    if y > 0.13: return 'metal'
    if -3.35 < y < -2.95: return 'orange'
    if n.z < -0.55: return 'dark'
    if y < -5.0: return 'gun'
    return None
mats(nac, 'white', nac_rule)
P(nac); P(mirror_x(nac))
intake = lathe('intake', [(0.0, 0.42), (0.16, 0.30), (0.24, 0.05), (0.26, -0.10), (0.64, -0.10), (0.64, 0.05)], 32, 'Y', (NX, -0.80, NZ), sz=0.94)
mats(intake, 'gun', lambda c, n: 'metal' if math.hypot(c.x - NX, c.z - NZ) < 0.27 else None)
P(intake); P(mirror_x(intake))
for i in range(14):
    a = TAU * i / 14
    b = box('blade', (0.07, 0.10, 0.42), (NX + math.cos(a) * 0.44, -0.78, NZ + math.sin(a) * 0.41), 0.01, 1, rot=(0, math.pi / 2 - a + 0.0, 0))
    mats(b, 'metal'); P(b); P(mirror_x(b))
# nozzle: petals around a bell
bell = lathe('bell', [(0.80, -5.25), (0.86, -5.6), (0.80, -6.25), (0.74, -6.55), (0.70, -6.55), (0.72, -6.2), (0.66, -5.7), (0.50, -5.35), (0.0, -5.30)], 40, 'Y', (NX, -0.75, NZ), sz=0.97)
mats(bell, 'gun', lambda c, n: 'metal' if c.y < -6.9 else None)
P(bell); P(mirror_x(bell))
for i in range(16):
    a = TAU * (i + 0.5) / 16
    pet = box('petal', (0.27, 1.02, 0.07), (0, 0, 0), 0.02, 2)
    xform(pet, rot=(math.radians(-7), 0, 0)); xform(pet, loc=(0, -6.72, 0.90)); xform(pet, rot=(0, math.pi / 2 - a, 0)); xform(pet, loc=(NX, 0, NZ), scale=(1, 1, 0.97))
    mats(pet, 'gun', lambda c, n: 'metal' if c.y < -6.98 else None)
    P(pet); P(mirror_x(pet))
# engine pylons blend the cowls into the body
py = loft('pylon', [(-5.2, 0.9, 0.22, 0.26, 3, 3, 1.75, 0.05), (-3.0, 1.0, 0.40, 0.36, 3, 3, 1.75, 0.06), (-1.0, 0.95, 0.30, 0.30, 3, 3, 1.75, 0.04), (0.3, 0.5, 0.05, 0.08, 2.5, 2.5, 1.65, 0.0)], n=24, steps=14)
mats(py, 'white', lambda c, n: 'dark' if n.z < -0.3 else None); P(py); P(mirror_x(py))

# ------------------------------------------------------------------ tail
tail = box('tailplate', (2.35, 0.14, 1.15), (0, -6.33, 0.20), 0.05, 2); P(mats(tail, 'gun'))
ramp_ = box('ramp', (1.35, 0.10, 0.92), (0, -6.42, 0.16), 0.05, 2); P(mats(ramp_, 'white', lambda c, n: 'orange' if abs(c.z - 0.6) < 0.09 else None))
for sx in (-1, 1):
    P(mats(box('hinge', (0.12, 0.14, 0.16), (sx * 0.45, -6.47, -0.26), 0.02), 'metal'))
    P(mats(cyl('apu', 0.16, 0.36, (sx * 0.98, -6.45, 0.52), 'Y', 18, 0.02, 0.12), 'metal'))
    P(mats(cyl('apu', 0.16, 0.36, (sx * 0.98, -6.45, 0.06), 'Y', 18, 0.02, 0.12), 'metal'))
    P(mats(box('lampbar', (0.05, 0.05, 0.70), (sx * 0.80, -6.44, 0.18), 0.012), 'lamp'))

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
    P(mats(box('navl', (0.06, 0.34, 0.06), (sx * 7.02, -6.35, 1.22), 0.02, 2), 'lamp'))
# sensor turret under the chin
P(mats(sphere('sensor', 0.27, (0, 5.9, -0.68), 24, 12), 'gun', lambda c, n: 'glass' if n.y > 0.35 and abs(n.x) < 0.45 and n.z < 0.5 else None))
P(mats(cyl('collar', 0.32, 0.14, (0, 5.9, -0.54), 'Z', 24), 'metal'))
# antennas
dish = lathe('dish', [(0.0, 0.0), (0.18, 0.02), (0.36, 0.09), (0.50, 0.20), (0.52, 0.20), (0.38, 0.06), (0.18, -0.02), (0.0, -0.05)], 28, 'Z', (0, 0, 0))
xform(dish, rot=(math.radians(-38), 0, 0)); xform(dish, loc=(0, -5.15, 1.86)); P(mats(dish, 'white'))
P(mats(tube('mast', [(0, -5.0, 1.40), (0, -5.1, 1.84)], 0.04, 10), 'metal'))
P(mats(tube('feed', [(0, -5.15, 1.86), (0, -5.39, 2.17)], 0.018, 8), 'metal'))
P(mats(tube('whip', [(0.22, -5.8, 1.25), (0.26, -6.1, 2.25)], [0.018, 0.006], 6), 'metal'))
P(mats(tube('whip', [(-0.22, -5.8, 1.25), (-0.26, -6.1, 1.95)], [0.018, 0.006], 6), 'metal'))

body = join(parts, 'Ship')

# ------------------------------------------------------------------ landing gear (separate, animated)
def leg(name, x, y, top, foot, spread):
    ps = []
    ps.append(mats(tube(name + 's', [(0, 0, 0), (spread, 0, foot + 0.55)], 0.115, 16), 'white'))
    ps.append(mats(tube(name + 'i', [(spread * 0.75, 0, (foot + 0.55) * 0.75), (spread * 1.08, 0, foot + 0.14)], 0.075, 16), 'metal'))
    ps.append(mats(tube(name + 'b1', [(0, 0.55, 0.02), (spread * 0.7, 0.05, (foot + 0.55) * 0.72)], 0.045, 10), 'metal'))
    ps.append(mats(tube(name + 'b2', [(0, -0.55, 0.02), (spread * 0.7, -0.05, (foot + 0.55) * 0.72)], 0.045, 10), 'metal'))
    ps.append(mats(lathe(name + 'p', [(0, 0.16), (0.12, 0.16), (0.20, 0.08), (0.42, 0.05), (0.46, 0.0), (0.40, -0.05), (0, -0.05)], 24, 'Z', (spread * 1.1, 0, foot + 0.05)), 'gun', lambda c, n: 'orange' if n.z > 0.5 and math.hypot(c.x - spread * 1.1, c.y) > 0.24 else None))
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

print('ship tris', tris(body), 'legs', [tris(l[0]) for l in legs])

# ------------------------------------------------------------------ materials
FONT = os.environ.get('SH_FONT', '')


def decal_image():
    from PIL import Image, ImageDraw, ImageFont
    im = Image.new('L', (2048, 512), 0); d = ImageDraw.Draw(im)
    f = ImageFont.truetype(FONT, 300) if FONT else ImageFont.load_default()
    d.text((40, 60), 'HORIZON', font=f, fill=255)
    f2 = ImageFont.truetype(FONT, 88) if FONT else f
    d.text((52, 392), 'S.V. HORIZON   REG SH-2048   ADELAIDE', font=f2, fill=200)
    p = os.path.join(WORK, 'decal.png'); im.save(p)
    return bpy.data.images.load(p)


KIT.decal = decal_image()


def ship_decals(m, dec, pos, nrm):
    """The name on both flanks and on the wing tops, projected straight onto the hull."""
    side = m('GREATER_THAN', nrm[0], 0.4)
    sidel = m('LESS_THAN', nrm[0], -0.4)
    inb = m('MULTIPLY', m('GREATER_THAN', pos[1], 1.9), m('LESS_THAN', m('ABSOLUTE', pos[0]), 1.75))
    v = m('DIVIDE', m('ADD', pos[2], 0.30), 0.60)
    d1 = dec(m('DIVIDE', m('SUBTRACT', pos[1], 2.15), 2.4), v, m('MULTIPLY', side, inb))
    d2 = dec(m('DIVIDE', m('SUBTRACT', 4.55, pos[1]), 2.4), v, m('MULTIPLY', sidel, inb))
    top = m('GREATER_THAN', nrm[2], 0.6)
    wr = m('MULTIPLY', top, m('GREATER_THAN', m('ABSOLUTE', pos[0]), 3.2))
    wv = m('DIVIDE', m('ADD', pos[1], 5.15), 0.44)
    d3 = dec(m('DIVIDE', m('SUBTRACT', pos[0], 3.95), 1.75), wv, wr)
    d4 = dec(m('DIVIDE', m('ADD', pos[0], 5.70), 1.75), wv, wr)
    return m('MAXIMUM', m('MAXIMUM', d1, d2), m('MAXIMUM', d3, d4))


KIT.build('white', (0.72, 0.735, 0.75), 0.46, 0.0, var=0.13, decals=ship_decals)
KIT.build('dark', (0.030, 0.033, 0.038), 0.62, 0.0, panel=(0.62, 0.40), line=0.010, var=0.5, wear=0.35, dirt=0.25)
KIT.build('orange', (0.85, 0.215, 0.02), 0.42, 0.0, var=0.10)
KIT.build('metal', (0.52, 0.53, 0.55), 0.34, 1.0, panel=(0.9, 0.6), line=0.006, var=0.12, wear=0.1, dirt=0.35, bump=0.15)
KIT.build('gun', (0.085, 0.09, 0.10), 0.48, 0.6, panel=(0.7, 0.45), line=0.008, var=0.3, wear=0.7, dirt=0.3, bump=0.25)
KIT.build('glass', (0.012, 0.016, 0.022), 0.06, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.03, bump=0.0)
KIT.build('lamp', (0.9, 0.35, 0.12), 0.4, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.0, bump=0.0, emit=(1.0, 0.28, 0.06))

if MODE == 'preview':
    for o, pos in legs:
        o.location = pos
    for i, (az, el, d) in enumerate(((18, 14, 26), (140, 10, 24))):
        preview(os.path.join(WORK, 'ship_%d.png' % i), (0, 0.4, 0.1), d, az, el, (960, 540), 16, 42, sun=(38, -60 + i * 20))
    sys.exit(0)

# ------------------------------------------------------------------ bake
obs = [body] + [l[0] for l in legs]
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
