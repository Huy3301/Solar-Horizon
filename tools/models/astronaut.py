"""The player on foot. astronaut.py <out_dir> <work_dir> [preview|bake]
Rigid segments with pivots at the joints; the game animates them procedurally."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
from baker import Kit
import bpy, bmesh
import numpy as np

OUT, WORK, MODE = sys.argv[1], sys.argv[2], (sys.argv[3] if len(sys.argv) > 3 else 'preview')
sc = reset()
SLOTS = ['suit', 'hard', 'orange', 'rubber', 'metal', 'visor', 'lamp']
KIT = Kit(SLOTS, WORK)
mats = KIT.assign


def limb(name, keys, n=26, steps=26, folds=(), mat='suit', fn=None):
    """Sleeve or trouser running down -Z from the pivot. keys: (depth, rx, ry_front, ry_back, x, y)
    folds: (centre depth, width, amplitude, count) of the bellows at the joints."""
    d0, d1 = keys[0][0], keys[-1][0]
    v, f, uv = [], [], []
    for j in range(steps + 1):
        d = d0 + (d1 - d0) * j / steps
        rx, rf, rb, cx, cy = catmull(keys, d)
        k = 1.0
        for (fc, fw, fa, cnt) in folds:
            w = max(0.0, 1 - abs(d - fc) / fw)
            k += fa * w * math.cos((d - fc) / fw * math.pi * cnt)
        for i in range(n):
            a = TAU * i / n
            c, s = math.cos(a), math.sin(a)
            v.append((cx + rx * k * c, cy + (rf if s > 0 else rb) * k * s, -d))
            uv.append((i / n * TAU * 0.08, d))
    for j in range(steps):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f.append((a, a + n, b + n, b))
    f.append(tuple(range(n))); f.append(tuple(reversed(range(steps * n, (steps + 1) * n))))
    ob = new_obj(name, v, f, True, uv)
    fix_normals(ob); auto_smooth(ob, 60)
    return mats(ob, mat, fn)


J = {   # joint positions in the rest pose (metres, Z up, facing +Y)
    'Hips': (0, 0, 0.96), 'Chest': (0, 0, 1.12), 'Head': (0, 0.0, 1.565),
    'ArmUL': (-0.262, 0, 1.455), 'ArmLL': (-0.300, 0, 1.165), 'ArmUR': (0.262, 0, 1.455), 'ArmLR': (0.300, 0, 1.165),
    'LegUL': (-0.108, 0, 0.945), 'LegLL': (-0.118, 0, 0.515), 'LegUR': (0.108, 0, 0.945), 'LegLR': (0.118, 0, 0.515),
    'FootL': (-0.120, 0, 0.125), 'FootR': (0.120, 0, 0.125)}
OBJ = {}

# ---- hips and chest
hips = [limb('h', [(-0.18, .170, .135, .130, 0, 0), (-0.08, .182, .146, .140, 0, 0), (0.02, .196, .152, .152, 0, 0), (0.10, .172, .135, .140, 0, 0), (0.15, .10, .09, .09, 0, 0)], steps=14, folds=((-0.09, 0.08, 0.03, 2),))]
belt = lathe('belt', [(0.17, -0.03), (0.192, -0.03), (0.196, 0.0), (0.192, 0.03), (0.17, 0.03)], 36, 'Z', (0, 0, 0.055), sx=1.0, sz=0.80)
hips.append(mats(belt, 'rubber'))
for a in (-70, -35, 35, 70, 145, 215):
    r = math.radians(a)
    hips.append(mats(box('pouch', (0.075, 0.045, 0.085), (math.sin(r) * 0.205, math.cos(r) * 0.165, 0.03), 0.012, 2, rot=(0, 0, -r)), 'orange' if a in (35, -35) else 'rubber'))
OBJ['Hips'] = join(hips, 'Hips')

chest = [limb('c', [(-0.475, .092, .092, .092, 0, 0), (-0.445, .150, .120, .118, 0, 0), (-0.37, .222, .148, .150, 0, 0), (-0.26, .240, .168, .158, 0, 0), (-0.12, .216, .160, .150, 0, 0), (0.02, .186, .146, .140, 0, 0)], n=36, steps=26, folds=((-0.04, 0.07, 0.025, 2),),
              fn=lambda c, n: 'hard' if c.z > 0.17 else ('orange' if 0.135 < c.z < 0.17 else None))]
chest.append(mats(lathe('ring', [(0.118, 0.0), (0.150, 0.0), (0.156, 0.016), (0.150, 0.034), (0.118, 0.034)], 40, 'Z', (0, 0, 0.442)), 'metal'))
# life support pack
pk = box('pack', (0.44, 0.20, 0.60), (0, -0.265, 0.21), 0.045, 4, taper=(0.88, 0.92)); chest.append(mats(pk, 'hard', lambda c, n: 'orange' if 0.36 < c.z < 0.40 and n.y < -0.5 else None))
chest.append(mats(box('packlid', (0.30, 0.05, 0.22), (0, -0.375, 0.22), 0.02, 3), 'hard'))
chest.append(mats(box('packvent', (0.20, 0.02, 0.10), (0, -0.402, 0.22), 0.008, 2), 'rubber'))
chest.append(mats(box('packtop', (0.26, 0.13, 0.07), (0, -0.255, 0.53), 0.02, 3), 'rubber'))
chest.append(mats(box('packlamp', (0.10, 0.02, 0.025), (0, -0.325, 0.535), 0.006, 1), 'lamp'))
for sx in (-1, 1):
    chest.append(mats(cyl('tank', 0.062, 0.44, (sx * 0.235, -0.285, 0.18), 'Z', 20, 0.03), 'metal', lambda c, n: 'orange' if 0.24 < c.z < 0.30 else None))
    chest.append(mats(lathe('jet', [(0.030, 0.0), (0.040, -0.02), (0.058, -0.085), (0.050, -0.085), (0.030, -0.03), (0, -0.03)], 18, 'Z', (sx * 0.235, -0.285, -0.045)), 'rubber'))
    chest.append(mats(tube('hose', [(sx * 0.15, -0.20, 0.47), (sx * 0.20, -0.06, 0.475), (sx * 0.185, 0.09, 0.42), (sx * 0.12, 0.155, 0.30), (sx * 0.09, 0.17, 0.22)], 0.017, 10), 'rubber'))
    chest.append(mats(box('strap', (0.045, 0.30, 0.02), (sx * 0.155, -0.02, 0.405), 0.006, 1, rot=(0, sx * 0.45, 0)), 'rubber'))
chest.append(mats(box('dcu', (0.20, 0.075, 0.13), (0, 0.185, 0.185), 0.015, 3), 'hard'))
chest.append(mats(box('dcus', (0.13, 0.01, 0.05), (0, 0.224, 0.205), 0.004, 1), 'visor'))
for x in (-0.055, 0.0, 0.055):
    chest.append(mats(cyl('knob', 0.014, 0.02, (x, 0.228, 0.148), 'Y', 12, 0.003), 'orange' if x == 0 else 'metal'))
OBJ['Chest'] = join(chest, 'Chest')

# ---- helmet
N1, M1 = 48, 28
R = 0.182
prof = [(math.sin(math.pi * j / M1) * R, -math.cos(math.pi * j / M1) * R) for j in range(M1 + 1)]
prof[0] = (0, -R); prof[-1] = (0, R)
hel = lathe('helmet', prof, N1, 'Z', (0, 0, 0), sharp=180)
def helm_rule(c, n):
    az = math.degrees(math.atan2(c.x, c.y)); el = math.degrees(math.asin(max(-1, min(1, c.z / c.length))))
    e = (az / 78) ** 4 + ((el - 6) / 40) ** 4
    if e < 1: return 'visor'
    if e < 1.75: return 'rubber'
    return 'orange' if abs(az) > 172 and False else None
mats(hel, 'hard', helm_rule)
bm = bmesh.new(); bm.from_mesh(hel.data)
rim = [f for f in bm.faces if f.material_index == SLOTS.index('rubber')]
bmesh.ops.inset_region(bm, faces=rim, thickness=0.003, depth=0.010, use_even_offset=True)
bm.to_mesh(hel.data); bm.free()
xform(hel, loc=(0, 0.012, 0.178), scale=(1.0, 1.08, 1.05))
head = [hel]
head.append(mats(lathe('neck', [(0.10, -0.01), (0.142, -0.01), (0.146, 0.012), (0.142, 0.040), (0.10, 0.045)], 36, 'Z', (0, 0, 0.012)), 'metal'))
for sx in (-1, 1):
    head.append(mats(box('ear', (0.035, 0.11, 0.085), (sx * 0.186, -0.005, 0.175), 0.014, 3), 'rubber'))
    head.append(mats(cyl('lampc', 0.024, 0.045, (sx * 0.196, 0.062, 0.215), 'Y', 16, 0.004), 'metal'))
    head.append(mats(cyl('lamp', 0.018, 0.012, (sx * 0.196, 0.088, 0.215), 'Y', 16, 0.002), 'lamp'))
head.append(mats(tube('ant', [(-0.19, -0.03, 0.20), (-0.195, -0.045, 0.40)], [0.006, 0.003], 6), 'metal'))
head.append(mats(box('crest', (0.045, 0.20, 0.022), (0, -0.045, 0.365), 0.008, 2, rot=(0.24, 0, 0)), 'orange'))
OBJ['Head'] = join(head, 'Head')

# ---- arms and legs (left side modelled, right mirrored)
def pair(name, build):
    for side, sx in (('L', -1), ('R', 1)):
        o = build(sx)
        o = join(o, name + side)
        OBJ[name + side] = o


def arm_u(sx):
    ps = [limb('au', [(-0.075, .045, .045, .045, 0, 0), (-0.045, .083, .082, .082, 0, 0), (0.0, .096, .092, .092, 0, 0), (0.08, .083, .080, .080, sx * 0.006, 0), (0.18, .073, .073, .073, sx * 0.02, 0), (0.29, .069, .069, .069, sx * 0.036, 0), (0.33, .05, .05, .05, sx * 0.038, 0)], folds=((0.02, 0.07, 0.045, 2.5), (0.27, 0.07, 0.05, 2.5)), fn=lambda c, n: 'orange' if -0.165 < c.z < -0.125 else None)]
    ps.append(mats(box('patch', (0.012, 0.075, 0.055), (sx * 0.094, 0, -0.082), 0.004, 1), 'hard'))
    return ps


def arm_l(sx):
    ps = [limb('al', [(-0.045, .045, .045, .045, 0, 0), (-0.02, .066, .066, .066, 0, 0), (0.05, .070, .068, .068, 0, 0), (0.13, .064, .062, .062, 0, 0.004), (0.205, .055, .054, .054, 0, 0.008)], folds=((0.0, 0.06, 0.05, 2.5),))]
    ps.append(mats(lathe('cuff', [(0.040, 0.0), (0.064, 0.0), (0.068, -0.012), (0.064, -0.034), (0.040, -0.034)], 28, 'Z', (0, 0.008, -0.195)), 'metal'))
    ps.append(limb('palm', [(0.0, .040, .046, .044, 0, 0), (0.03, .044, .050, .048, 0, 0), (0.075, .038, .052, .050, 0, 0), (0.095, .026, .045, .043, 0, 0)], n=18, steps=8, mat='rubber'))
    xform(ps[-1], loc=(0, 0.008, -0.228))
    for i in range(4):
        y = 0.043 - i * 0.027
        ps.append(mats(tube('fg', [(0, y, -0.300), (-sx * 0.006, y * 1.02, -0.345), (-sx * 0.026, y * 1.0, -0.378)], [0.0155, 0.0150, 0.0125], 9), 'rubber'))
    ps.append(mats(tube('th', [(-sx * 0.012, 0.045, -0.255), (-sx * 0.030, 0.072, -0.290), (-sx * 0.040, 0.080, -0.322)], [0.018, 0.0165, 0.013], 9), 'rubber'))
    if sx < 0:
        ps.append(mats(box('wrist', (0.022, 0.075, 0.095), (-0.074, 0.008, -0.11), 0.008, 2), 'hard'))
        ps.append(mats(box('wrists', (0.006, 0.055, 0.070), (-0.087, 0.008, -0.11), 0.002, 1), 'visor'))
    return ps


def leg_u(sx):
    return [limb('lu', [(-0.06, .06, .065, .065, 0, 0), (-0.01, .100, .108, .112, 0, 0), (0.07, .104, .108, .116, 0, 0), (0.20, .092, .098, .102, sx * 0.004, 0), (0.33, .080, .086, .086, sx * 0.008, 0), (0.43, .076, .082, .080, sx * 0.010, 0), (0.475, .055, .058, .058, sx * 0.010, 0)], steps=30, folds=((0.03, 0.08, 0.035, 2.5), (0.41, 0.08, 0.05, 2.5)), fn=lambda c, n: 'orange' if -0.265 < c.z < -0.235 else None),
            mats(box('thigh', (0.025, 0.12, 0.14), (sx * 0.104, 0.0, -0.17), 0.01, 2), 'rubber')]


def leg_l(sx):
    ps = [limb('ll', [(-0.055, .05, .055, .055, 0, 0), (-0.02, .076, .084, .080, 0, 0), (0.06, .078, .080, .090, 0, -0.006), (0.16, .074, .074, .092, 0, -0.010), (0.28, .066, .068, .076, 0, -0.004), (0.36, .066, .070, .074, 0, 0.0)], folds=((0.0, 0.07, 0.05, 2.5), (0.33, 0.05, 0.05, 2)))]
    ps.append(mats(box('knee', (0.085, 0.03, 0.10), (0, 0.082, -0.005), 0.014, 3), 'hard'))
    return ps


def foot(sx):
    v, f = [], []
    rows = [(-0.105, .034, .055, .02), (-0.095, .050, .080, 0), (-0.05, .056, .135, 0), (0.0, .056, .125, 0), (0.05, .058, .085, 0), (0.11, .062, .055, 0), (0.165, .056, .044, .002), (0.195, .034, .032, .012)]
    n = 20
    for (y, w, h, z0) in rows:
        for i in range(n):
            a = TAU * i / n; c, s = math.cos(a), math.sin(a)
            e = 3.2
            r = (abs(c) ** e + abs(s) ** e) ** (-1 / e)
            v.append((w * r * c, y, -0.105 + z0 + h / 2 * (1 + r * s)))
    for j in range(len(rows) - 1):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f.append((a, a + n, b + n, b))
    f.append(tuple(range(n))); f.append(tuple(reversed(range((len(rows) - 1) * n, len(rows) * n))))
    o = new_obj('boot', v, f); fix_normals(o); subdivide(o, 1); auto_smooth(o, 60)
    ps = [mats(o, 'suit', lambda c, n: 'orange' if c.y > 0.13 and c.z > -0.085 else None)]
    sole = []
    for i in range(24):
        a = TAU * i / 24
        sole.append((math.cos(a) * (0.066 + 0.004 * math.sin(a)), 0.045 + math.sin(a) * 0.155))
    ps.append(mats(prism('sole', sole, 0.030, (0, 0, -0.110), 0.006, 'Z'), 'rubber'))
    ps.append(mats(lathe('ank', [(0.05, 0.012), (0.076, 0.012), (0.080, 0.0), (0.076, -0.012), (0.05, -0.012)], 26, 'Z', (0, -0.004, 0.018)), 'metal'))
    return ps


pair('ArmU', arm_u); pair('ArmL', arm_l); pair('LegU', leg_u); pair('LegL', leg_l); pair('Foot', foot)
for sd in 'LR':          # a pressurised suit is bulkier than the person inside
    xform(OBJ['LegU' + sd], scale=(1.10, 1.10, 1.0)); xform(OBJ['LegL' + sd], scale=(1.18, 1.18, 1.0)); xform(OBJ['Foot' + sd], scale=(1.20, 1.16, 1.0))

# ---- the multi-tool: scanner, mining beam and lamp
t = [mats(box('body', (0.052, 0.27, 0.085), (0, 0.05, 0.0), 0.014, 3), 'hard', lambda c, n: 'orange' if c.y > 0.13 else None),
     mats(box('top', (0.036, 0.20, 0.03), (0, 0.03, 0.055), 0.008, 2), 'rubber'),
     mats(tube('grip', [(0, -0.035, -0.03), (0, -0.055, -0.115)], [0.019, 0.022], 12), 'rubber'),
     mats(cyl('barrel', 0.028, 0.11, (0, 0.235, 0.0), 'Y', 20, 0.006), 'metal'),
     mats(cyl('coil1', 0.036, 0.014, (0, 0.205, 0.0), 'Y', 20, 0.004), 'rubber'),
     mats(cyl('coil2', 0.036, 0.014, (0, 0.240, 0.0), 'Y', 20, 0.004), 'rubber'),
     mats(cyl('lens', 0.020, 0.010, (0, 0.292, 0.0), 'Y', 20, 0.002), 'lamp'),
     mats(box('scr', (0.040, 0.055, 0.004), (0, -0.03, 0.073), 0.001, 1), 'visor')]
OBJ['Tool'] = join(t, 'Tool')

print('astronaut tris', {k: tris(o) for k, o in OBJ.items()}, sum(tris(o) for o in OBJ.values()))
for k, o in OBJ.items():
    if k in J: o.location = J[k]
OBJ['Tool'].location = (0.30, 0.10, 0.845)

W = dict(bevel=0.006, grit=26.0, streak=(9.0, 9.0, 1.6), depth=0.004, dirt_col=(0.20, 0.155, 0.12))
KIT.build('suit', (0.60, 0.605, 0.61), 0.86, 0.0, panel=(0.42, 0.30), line=0.0035, var=0.06, wear=0.0, dirt=0.40, bump=0.55, noise_bump=0.55, **W)
KIT.build('hard', (0.70, 0.71, 0.72), 0.38, 0.0, panel=(0.36, 0.24), line=0.0028, var=0.08, wear=0.45, dirt=0.30, bump=0.3, noise_bump=0.02, **W)
KIT.build('orange', (0.80, 0.20, 0.02), 0.55, 0.0, panel=(0.5, 0.4), line=0.002, var=0.05, wear=0.3, dirt=0.35, bump=0.3, noise_bump=0.12, **W)
KIT.build('rubber', (0.050, 0.053, 0.060), 0.62, 0.0, panel=(0.20, 0.12), line=0.002, var=0.2, wear=0.3, dirt=0.30, bump=0.4, noise_bump=0.12, **W)
KIT.build('metal', (0.50, 0.51, 0.53), 0.32, 1.0, panel=(0.3, 0.2), line=0.0015, var=0.08, wear=0.1, dirt=0.2, bump=0.1, noise_bump=0.0, **W)
KIT.build('visor', (0.55, 0.30, 0.07), 0.07, 1.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.02, bump=0.0, **W)
KIT.build('lamp', (0.9, 0.95, 1.0), 0.4, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.0, bump=0.0, emit=(0.8, 0.95, 1.0), **W)

if MODE == 'preview':
    for i, (az, el, d) in enumerate(((160, 6, 4.2), (25, 10, 4.2))):
        preview(os.path.join(WORK, 'astro_%d.png' % i), (0, 0, 1.0), d, az, el, (640, 640), 24, 32, sun=(35, 130 if i == 0 else -30), ground=-0.01)
    sys.exit(0)

obs = list(OBJ.values())
KIT.unwrap(obs, 0.002)
OBJ['Tool'].location = (3, 0, 1)
KIT.bake(obs, 1024, OUT, 'astronaut')
KIT.finish(obs, {'visor': (1, 0, 0), 'lamp': (0, 1, 0)})
par = {'Chest': 'Hips', 'Head': 'Chest', 'ArmUL': 'Chest', 'ArmUR': 'Chest', 'ArmLL': 'ArmUL', 'ArmLR': 'ArmUR', 'LegUL': 'Hips', 'LegUR': 'Hips', 'LegLL': 'LegUL', 'LegLR': 'LegUR', 'FootL': 'LegLL', 'FootR': 'LegLR', 'Tool': 'ArmLR'}
from mathutils import Vector, Matrix
for k, o in OBJ.items():
    o.location = J.get(k, (0.30, 0.10, 0.845))
for k, p in par.items():
    c, q = OBJ[k], OBJ[p]
    loc = Vector(J.get(k, (0.30, 0.045, 0.885))) - Vector(J[p])
    c.parent = q; c.matrix_parent_inverse = Matrix.Identity(4); c.location = loc
export(os.path.join(OUT, 'astronaut.glb'), obs, tangents=True)
