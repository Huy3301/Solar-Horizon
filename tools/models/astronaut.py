"""The player on foot. astronaut.py <out_dir> <work_dir> [preview|bake]
Rigid segments with pivots at the joints; the game animates them procedurally."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import *
from baker import Kit
import bpy
import numpy as np

OUT, WORK, MODE = sys.argv[1], sys.argv[2], (sys.argv[3] if len(sys.argv) > 3 else 'preview')
sc = reset()
SLOTS = ['suit', 'hard', 'orange', 'rubber', 'metal', 'visor', 'lamp']
KIT = Kit(SLOTS, WORK)
# Mark whole fittings before the rigid parts are joined. The blue vertex
# channel is unused by glass and lamps. Codes follow the Workshop tiers in
# suit_tiers (jet, oxygen, laser, scanner), three consecutive slots per item.
FITTINGS = {
    1: ('rail', 'reflector'), 2: ('radiator', 'tab'), 3: ('rising sun', 'crest'),
    4: ('saddle',), 5: ('hose', 'coupler', 'harness'),
    6: ('dcu', 'screen', 'gauge', 'knob'),
    7: ('coil1',), 8: ('coil2',), 9: ('cap', 'patch', 'bar'),
    10: ('wrist', 'wrists', 'comm', 'hub'), 11: ('ant', 'beacon', 'signal'),
    12: ('tank',),  # short cylinders on the starter pack
}
CODES = {name: code for code, parts in FITTINGS.items() for name in parts}


def mats(ob, default, fn=None):
    code = CODES.get(ob.name.split('.')[0])
    if code:
        group = ob.vertex_groups.new(name='fitting')
        group.add(range(len(ob.data.vertices)), code / 16, 'REPLACE')
    return KIT.assign(ob, default, fn)


def fitting_vertices(ob):
    group = ob.vertex_groups.get('fitting')
    if group is not None:
        for vertex in ob.data.vertices:
            for entry in vertex.groups:
                if entry.group == group.index:
                    yield vertex, round(entry.weight * 16)


def bake_suit(obs):
    # Keep each add-on together but away from the fabric while baking. This
    # leaves real contact shadows within a fitting without staining the suit
    # under an uninstalled panel. The UV layout and pivots stay unchanged.
    moved = []
    for ob in obs:
        for vertex, code in fitting_vertices(ob):
            moved.append((vertex, vertex.co.copy()))
            vertex.co.x += 5.0 * code
        ob.data.update()
    KIT.bake(obs, 1024, OUT, 'astronaut')
    for vertex, co in moved:
        vertex.co = co
    KIT.finish(obs, {'visor': (1, 0, 0), 'lamp': (0, 1, 0)})
    for ob in obs:
        mesh = ob.data
        mesh.update()
        codes = {v.index: code for v, code in fitting_vertices(ob)}
        if not codes:
            continue
        col = mesh.color_attributes['Col']
        for loop in mesh.loops:
            col.data[loop.index].color[2] = codes.get(loop.vertex_index, 0) / 16
        ob.vertex_groups.remove(ob.vertex_groups['fitting'])


def limb(name, keys, n=20, steps=24, folds=(), mat='suit', fn=None):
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
hips = [limb('h', [
             (-0.18, .170, .135, .130, 0, 0), (-0.08, .182, .146, .140, 0, 0),
             (0.02, .196, .152, .152, 0, 0), (0.10, .172, .135, .140, 0, 0),
             (0.15, .10, .09, .09, 0, 0)],
             steps=14, folds=((-0.09, 0.08, 0.03, 2),))]
belt = lathe('belt', [(0.17, -0.03), (0.192, -0.03), (0.196, 0.0), (0.192, 0.03), (0.17, 0.03)], 36, 'Z', (0, 0, 0.055), sx=1.0, sz=0.80)
hips.append(mats(belt, 'rubber'))
for a in (-70, -35, 35, 70, 145, 215):
    r = math.radians(a)
    hips.append(mats(box('pouch', (0.075, 0.045, 0.085), (math.sin(r) * 0.205, math.cos(r) * 0.165, 0.03), 0.012, 1, rot=(0, 0, -r)), 'orange' if a in (35, -35) else 'rubber'))
hips.append(mats(box('buckle', (.105, .028, .064), (0, .154, .052), .008, 1), 'metal'))
hips.append(mats(box('latch', (.071, .015, .042), (0, .169, .052), .005, 1), 'rubber'))
OBJ['Hips'] = join(hips, 'Hips')

chest = [limb('c', [
              (-0.475, .092, .092, .092, 0, 0), (-0.445, .150, .120, .118, 0, 0),
              (-0.37, .222, .148, .150, 0, 0), (-0.26, .240, .168, .158, 0, 0),
              (-0.12, .216, .160, .150, 0, 0), (0.02, .186, .146, .140, 0, 0)],
              n=28, steps=22, folds=((-0.04, 0.07, 0.025, 2),),
              fn=lambda c, n: 'hard' if c.z > .205 else ('orange' if .152 < c.z < .205 else 'suit'))]
chest.append(mats(lathe('ring', [(0.118, 0.0), (0.150, 0.0), (0.156, 0.016), (0.150, 0.034), (0.118, 0.034)], 40, 'Z', (0, 0, 0.442)), 'metal'))
# The outline of the pressure pack, the signal arc and the two jets should read
# from the chase camera. Keep the jet throats aligned with the in-game plumes.
pack = [(-.128, -.065), (.128, -.065), (.195, .050), (.195, .392),
        (.124, .485), (-.124, .485), (-.195, .392), (-.195, .050)]
lid = [(-.083, .020), (.083, .020), (.143, .117), (.143, .359),
       (.100, .421), (-.100, .421), (-.143, .359), (-.143, .117)]
chest.append(mats(prism('pack', pack, .208, (0, -.243, 0), .027, 'Y'), 'hard'))
chest.append(mats(prism('packlid', lid, .074, (0, -.352, 0), .016, 'Y'), 'rubber'))
chest.append(mats(box('packtop', (.236, .175, .053), (0, -.260, .489), .019, 2), 'rubber'))
chest.append(mats(box('packlamp', (.115, .014, .018), (0, -.351, .488), .004, 1), 'lamp'))
# Horizon emblem. The lit horizon bar sits proud of the lower radiator.
arch = [(math.cos(math.pi * i / 16) * .099, .249 + math.sin(math.pi * i / 16) * .099) for i in range(17)]
badge = mats(prism('rising sun', arch, .018, (0, -.391, 0), .003, 'Y', seg=1), 'orange')
# Keep the painted emblem within a single panel of the procedural material.
for loop in badge.data.uv_layers['par'].data:
    loop.uv = loop.uv * .3 + Vector((.10, .03))
chest.append(badge)
chest.append(mats(box('horizon', (.228, .013, .023), (0, -.394, .218), .004, 1), 'lamp'))
for i in range(4):
    chest.append(mats(box('radiator', (.203 - i * .016, .022, .013), (0, -.392, .170 - .028 * i),
                           .003, 1, rot=(-.38, 0, 0)), 'hard'))
for sx in (-1, 1):
    x, y = sx * .235, -.285
    tank = lathe('tank', [(0, -.050), (.042, -.050), (.047, -.032), (.047, .008),
                          (.060, .022), (.060, .089), (.067, .098), (.067, .279),
                          (.059, .290), (.059, .371), (.053, .390), (.030, .411), (0, .411)],
                 16, 'Z', (x, y, 0))
    chest.append(mats(tank, 'metal', lambda c, n: 'orange' if .093 < c.z < .285 else 'rubber' if c.z > .285 else None))
    chest.append(mats(lathe('jet', [(.030, 0), (.044, -.012), (.044, -.028), (.059, -.084),
                                    (.049, -.084), (.027, -.030), (0, -.030)], 16, 'Z', (x, y, -.045)),
                      'rubber', lambda c, n: 'metal' if c.z < -.128 else None))
    chest.append(mats(box('rail', (.023, .035, .217), (sx * .170, -.345, .219), .009, 1), 'orange'))
    chest.append(mats(box('saddle', (.090, .104, .052), (sx * .190, -.283, .334), .011, 1), 'hard'))
    chest.append(mats(tube('hose', [(sx * .148, -.190, .423), (sx * .155, -.053, .464),
                                    (sx * .155, .045, .451), (sx * .145, .126, .398),
                                    (sx * .092, .176, .272)], .019, 10), 'rubber'))
    chest.append(mats(cyl('coupler', .025, .041, (sx * .089, .173, .271), 'Z', 12, .005), 'metal'))
    chest.append(mats(box('harness', (.049, .092, .230), (sx * .130, .100, .261),
                           .012, 1, rot=(.095, sx * .295, 0)), 'rubber'))
chest.append(mats(box('dcu', (.215, .075, .150), (0, .181, .197), .020, 2), 'hard'))
chest.append(mats(box('screen', (.177, .020, .070), (0, .218, .216), .006, 1), 'rubber'))
for i in range(3):
    chest.append(mats(box('gauge', (.033, .005, .017), (-.044 + i * .044, .230, .216), 0), 'lamp' if i < 2 else 'orange'))
for x in (-.054, 0, .054):
    chest.append(mats(cyl('knob', .014, .018, (x, .220, .157), 'Y', 12, .003), 'orange' if x == 0 else 'metal'))
OBJ['Chest'] = join(chest, 'Chest')

# ---- helmet
def helmet():
    """Sweep rings out from the centre of the lens, over a raised seal, to
    the back of the shell. The seal follows a superellipse in angular space
    so its outline stays smooth where the visor wraps around the temples."""
    n = 44
    verts, faces, slots = [], [], []

    def ring(angle, radius, slot):
        start = len(verts)
        for i in range(n):
            a = TAU * i / n
            x, z = math.cos(a), math.sin(a)
            edge = ((x / 69) ** 4 + (z / 38) ** 4) ** -.25
            t = math.radians(angle(edge))
            r = radius * math.sin(t)
            verts.append((x * r, radius * math.cos(t), z * r))
        if start:
            for i in range(n):
                a, b = start + i, start + (i + 1) % n
                faces.append((a - n, a, b, b - n))
                slots.append(slot)

    for j in range(10):
        ring(lambda e: e * j / 9, .179, 'visor')
    ring(lambda e: e + 1, .189, 'rubber')
    ring(lambda e: e + 3, .192, 'rubber')
    ring(lambda e: e + 7, .192, 'rubber')
    ring(lambda e: e + 8, .183, 'rubber')
    for j in range(1, 16):
        ring(lambda e: 180 - (172 - e) * (1 - j / 15), .183, 'hard')
    shell = new_obj('helmet', verts, faces)
    mats(shell, 'hard')
    for p, slot in zip(shell.data.polygons, slots):
        p.material_index = SLOTS.index(slot)
    merge(shell, 1e-5)    # poles
    fix_normals(shell)
    auto_smooth(shell, 38)
    return xform(shell, loc=(0, .012, .178), rot=(.075, 0, 0), scale=(1, 1.08, 1.05))


head = [helmet()]
head.append(mats(lathe('neck', [(.10, -.01), (.142, -.01), (.146, .012), (.142, .040), (.10, .045)],
                       32, 'Z', (0, 0, .012)), 'rubber'))
for sx in (-1, 1):
    head.append(mats(cyl('ear', .069, .052, (sx * .182, -.013, .164), 'X', 18, .012), 'rubber'))
    head.append(mats(cyl('comm', .050, .015, (sx * .208, -.013, .164), 'X', 18, .004), 'orange'))
    head.append(mats(cyl('hub', .027, .011, (sx * .215, -.013, .164), 'X', 12, .003), 'metal'))
    head.append(mats(cyl('lampc', .026, .102, (sx * .190, .025, .222), 'Y', 12, .006), 'rubber'))
    head.append(mats(cyl('lamp', .019, .014, (sx * .190, .078, .222), 'Y', 12, .002), 'lamp'))
head.append(mats(tube('ant', [(-.193, -.043, .203), (-.205, -.070, .382)], [.008, .004], 8), 'rubber'))
head.append(mats(box('beacon', (.130, .036, .056), (0, -.181, .181), .009, 2), 'rubber'))
head.append(mats(box('signal', (.082, .010, .020), (0, -.201, .181), .003, 1), 'lamp'))
# A raised longitudinal stripe wraps around the rear of the helmet.
angles = [math.radians(29 - 10 * i) for i in range(11)]
crown = [(math.sin(a) * r + .012, math.cos(a) * r * .97 + .178)
         for r, arc in [(.190, angles), (.207, reversed(angles))] for a in arc]
head.append(mats(prism('crest', crown, .058, bevel=.003, axis='X', seg=1), 'orange'))
OBJ['Head'] = join(head, 'Head')

# ---- arms and legs (left side modelled, right mirrored)
def pair(name, build):
    for side, sx in (('L', -1), ('R', 1)):
        o = build(sx)
        o = join(o, name + side)
        OBJ[name + side] = o


def arm_u(sx):
    ps = [limb('au', [
               (-0.075, .045, .045, .045, 0, 0), (-0.045, .083, .082, .082, 0, 0),
               (0.0, .096, .092, .092, 0, 0), (0.08, .083, .080, .080, sx * 0.006, 0),
               (0.18, .073, .073, .073, sx * 0.02, 0), (0.29, .069, .069, .069, sx * 0.036, 0),
               (0.33, .05, .05, .05, sx * 0.038, 0)],
               folds=((0.02, 0.07, 0.045, 2.5), (0.27, 0.07, 0.05, 2.5)),
               fn=lambda c, n: 'orange' if -.084 < c.z < .05 else ('rubber' if c.z < -.215 or -.12 < c.z < -.084 else None))]
    # A chamfered cap wraps the outer shoulder, above the fabric sleeve.
    plate = [(-.085, -.046), (-.073, .029), (-.043, .063), (.033, .063),
             (.074, .039), (.084, -.045), (.047, -.082), (-.048, -.082)]
    ps.append(mats(prism('cap', plate, .066, (sx * .072, 0, -.008), .014, 'X'), 'hard'))
    ps.append(mats(box('patch', (.013, .103, .038), (sx * .106, 0, -.024), .005, 1), 'rubber'))
    ps.append(mats(box('bar', (.006, .065, .016), (sx * .113, 0, -.024), 0), 'orange'))
    return ps


def arm_l(sx):
    ps = [limb('al', [
               (-0.045, .045, .045, .045, 0, 0), (-0.02, .066, .066, .066, 0, 0),
               (0.05, .070, .068, .068, 0, 0), (0.13, .064, .062, .062, 0, 0.004),
               (0.205, .055, .054, .054, 0, 0.008)],
               folds=((0.0, 0.06, 0.05, 2.5),),
               fn=lambda c, n: 'rubber' if c.z > -.061 else ('orange' if c.z < -.157 else 'hard'))]
    ps.append(mats(box('elbow', (.078, .032, .088), (0, -.068, -.016), .012, 2), 'hard'))
    ps.append(mats(lathe('cuff', [(0.040, 0.0), (0.064, 0.0), (0.068, -0.012), (0.064, -0.034), (0.040, -0.034)], 18, 'Z', (0, 0.008, -0.195)), 'metal'))
    ps.append(limb('palm', [(0.0, .040, .046, .044, 0, 0), (0.03, .044, .050, .048, 0, 0), (0.075, .038, .052, .050, 0, 0), (0.095, .026, .045, .043, 0, 0)], n=18, steps=8, mat='rubber'))
    xform(ps[-1], loc=(0, 0.008, -0.228))
    ps.append(mats(box('gauntlet', (.022, .082, .066), (sx * .035, .008, -.269), .009, 2), 'hard'))
    for i, length in enumerate((.072, .079, .074, .059)):
        y = .043 - i * .027
        ps.append(mats(tube('fg', [(0, y, -0.300), (-sx * .006, y * 1.02, -.300 - length * .56), (-sx * .028, y, -.300 - length)], [.0155, .0150, .0125], 8), 'rubber'))
    ps.append(mats(tube('th', [(-sx * 0.012, 0.045, -0.255), (-sx * 0.030, 0.072, -0.290), (-sx * 0.040, 0.080, -0.322)], [0.018, 0.0165, 0.013], 9), 'rubber'))
    if sx < 0:
        ps.append(mats(box('wrist', (0.022, 0.075, 0.095), (-0.074, 0.008, -0.11), 0.008, 2), 'hard'))
        ps.append(mats(box('wrists', (0.006, 0.055, 0.070), (-0.087, 0.008, -0.11), 0.002, 1), 'visor'))
    return ps


def leg_u(sx):
    return [limb('lu', [
                 (-0.06, .06, .065, .065, 0, 0), (-0.01, .100, .108, .112, 0, 0),
                 (0.07, .104, .108, .116, 0, 0), (0.20, .092, .098, .102, sx * 0.004, 0),
                 (0.33, .080, .086, .086, sx * 0.008, 0), (0.43, .076, .082, .080, sx * 0.010, 0),
                 (0.475, .055, .058, .058, sx * 0.010, 0)],
                 steps=26, folds=((0.03, 0.08, 0.035, 2.5), (0.41, 0.08, 0.05, 2.5)),
                 fn=lambda c, n: 'rubber' if c.z < -.343 else ('orange' if -.271 < c.z < -.228 else None)),
            mats(box('thigh', (.035, .122, .160), (sx * .101, .005, -.167), .015, 2), 'rubber'),
            mats(box('lid', (.027, .128, .061), (sx * .110, .006, -.124), .009, 1), 'hard')]


def leg_l(sx):
    ps = [limb('ll', [
               (-0.055, .05, .055, .055, 0, 0), (-0.02, .076, .084, .080, 0, 0),
               (0.06, .078, .080, .090, 0, -0.006), (0.16, .074, .074, .092, 0, -0.010),
               (0.28, .066, .068, .076, 0, -0.004), (0.36, .066, .070, .074, 0, 0.0)],
               folds=((0.0, 0.07, 0.05, 2.5), (0.33, 0.05, 0.05, 2)),
               fn=lambda c, n: 'rubber' if c.z > -.062 or c.z < -.285 else None)]
    guard = [(-.065, .052), (-.032, .082), (.032, .082), (.065, .052),
             (.054, -.050), (.024, -.089), (-.024, -.089), (-.054, -.050)]
    ps.append(mats(prism('knee', guard, .063, (0, .074, -.012), .015, 'Y'), 'hard'))
    ps.append(mats(box('tab', (.079, .014, .035), (0, .105, -.021), .005, 1), 'orange'))
    ps.append(mats(box('calf', (.083, .035, .168), (0, -.085, -.151), .015, 2,
                       rot=(-.100, 0, 0), taper=(1.15, 1.0)), 'hard'))
    ps.append(mats(box('reflector', (.067, .012, .030), (0, -.104, -.112), .004, 1), 'orange'))
    return ps


def foot(sx):
    v, f = [], []
    rows = [(-0.105, .034, .055, .02), (-0.095, .050, .080, 0), (-0.05, .056, .135, 0), (0.0, .056, .125, 0), (0.05, .058, .085, 0), (0.11, .062, .055, 0), (0.165, .056, .044, .002), (0.195, .034, .032, .012)]
    n = 14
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
    ps = [mats(o, 'rubber', lambda c, n: 'orange' if c.y > .128 and c.z > -.085 else None)]
    ps.append(mats(box('heel', (.119, .060, .058), (0, -.079, -.064), .011, 2), 'hard'))
    sole = []
    for i in range(24):
        a = TAU * i / 24
        sole.append((math.cos(a) * (0.066 + 0.004 * math.sin(a)), 0.045 + math.sin(a) * 0.155))
    ps.append(mats(prism('sole', sole, 0.030, (0, 0, -0.110), 0.006, 'Z', seg=1), 'rubber'))
    ps.append(mats(lathe('ank', [(0.05, 0.012), (0.076, 0.012), (0.080, 0.0), (0.076, -0.012), (0.05, -0.012)], 20, 'Z', (0, -0.004, 0.018)), 'metal'))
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
KIT.build('suit', (0.43, 0.50, 0.53), 0.86, 0.0, panel=(0.42, 0.30), line=0.0035, var=0.06, wear=0.0, dirt=0.40, bump=0.55, noise_bump=0.55, **W)
KIT.build('hard', (0.82, 0.83, 0.82), 0.38, 0.0, panel=(0.36, 0.24), line=0.0028, var=0.08, wear=0.45, dirt=0.30, bump=0.3, noise_bump=0.02, **W)
KIT.build('orange', (0.91, 0.156, 0.018), 0.55, 0.0, panel=(0.5, 0.4), line=0.002, var=0.05, wear=0.3, dirt=0.35, bump=0.3, noise_bump=0.12, **W)
KIT.build('rubber', (0.021, 0.039, 0.067), 0.62, 0.0, panel=(0.20, 0.12), line=0.002, var=0.2, wear=0.3, dirt=0.30, bump=0.4, noise_bump=0.12, **W)
KIT.build('metal', (0.50, 0.51, 0.53), 0.32, 1.0, panel=(0.3, 0.2), line=0.0015, var=0.08, wear=0.1, dirt=0.2, bump=0.1, noise_bump=0.0, **W)
KIT.build('visor', (0.89, 0.42, 0.074), 0.095, 1.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.02, bump=0.0, **W)
KIT.build('lamp', (0.12, 0.70, 1.0), 0.4, 0.0, panel=(9, 9), line=0.0, var=0.0, wear=0.0, dirt=0.0, bump=0.0, emit=(0.25, 0.85, 1.0), **W)

if MODE == 'preview':
    for i, (az, el, d) in enumerate(((160, 6, 4.2), (25, 10, 4.2))):
        preview(os.path.join(WORK, 'astro_%d.png' % i), (0, 0, 1.0), d, az, el, (640, 640), 24, 32, sun=(35, 130 if i == 0 else -30), ground=-0.01)
    sys.exit(0)

obs = list(OBJ.values())
KIT.unwrap(obs, 0.002)
OBJ['Tool'].location = (3, 0, 1)
bake_suit(obs)
par = {'Chest': 'Hips', 'Head': 'Chest', 'ArmUL': 'Chest', 'ArmUR': 'Chest', 'ArmLL': 'ArmUL', 'ArmLR': 'ArmUR', 'LegUL': 'Hips', 'LegUR': 'Hips', 'LegLL': 'LegUL', 'LegLR': 'LegUR', 'FootL': 'LegLL', 'FootR': 'LegLR', 'Tool': 'ArmLR'}
from mathutils import Vector, Matrix
for k, o in OBJ.items():
    o.location = J.get(k, (0.30, 0.10, 0.845))
for k, p in par.items():
    c, q = OBJ[k], OBJ[p]
    loc = Vector(J.get(k, (0.30, 0.045, 0.885))) - Vector(J[p])
    c.parent = q; c.matrix_parent_inverse = Matrix.Identity(4); c.location = loc
export(os.path.join(OUT, 'astronaut.glb'), obs, tangents=True)
