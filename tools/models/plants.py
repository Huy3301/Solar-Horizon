"""South Australian coastal plants. plants.py <out_dir> <work_dir>

Paints a leaf atlas, then builds gum trees, saltbush and dry grass out of textured cards.
plants_c.png: RGB colour, A coverage. Four 512 px cells: gum leaves, dry grass, saltbush, seeding grass."""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import bpy
from mathutils import Vector, Matrix

OUT, WORK = sys.argv[1:3]
T = 512; SS = 3
rnd = random.Random(7)


def leaf(d, x, y, a, l, w, col, bend=0.25):
    pts = []; back = []
    for i in range(9):
        t = i / 8
        r = w * math.sin(math.pi * t ** 0.8) * (1 - 0.35 * t)
        aa = a + bend * (t - 0.2)
        cx, cy = x + math.cos(aa) * l * t, y + math.sin(aa) * l * t
        nx, ny = -math.sin(aa) * r, math.cos(aa) * r
        pts.append((cx + nx, cy + ny)); back.append((cx - nx, cy - ny))
    d.polygon(pts + back[::-1], fill=col)
    d.line([(x + math.cos(a + bend * (t - 0.2)) * l * t, y + math.sin(a + bend * (t - 0.2)) * l * t) for t in (0, .3, .6, .9)], fill=tuple(int(c * 1.18) if c * 1.18 < 255 else 255 for c in col[:3]) + (255,), width=2)


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c) + (255,)


def cell(paint):
    im = Image.new('RGBA', (T * SS, T * SS), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    paint(d, T * SS)
    im = im.resize((T, T), Image.LANCZOS)
    a = np.asarray(im).astype(np.float32) / 255
    rgb, al = a[..., :3], a[..., 3:]
    # bleed colour outwards so mipmaps have no dark fringe
    col = rgb * al; w = al.copy()
    for r in (2, 4, 8, 16, 32, 64):
        b = np.asarray(Image.fromarray((np.dstack([col, w]) * 255).clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))).astype(np.float32) / 255
        col = np.where(w > 0.4, col, col * 0 + b[..., :3]); w = np.where(w > 0.4, w, b[..., 3:])
    base = col / np.maximum(w, 1e-3)
    out = np.where(al > 0.3, rgb, np.where(w > 0.004, base, rgb[al[..., 0] > .5].mean(0)))
    return np.dstack([out, al])


def gum(d, S):
    greens = [(92, 108, 72), (108, 122, 84), (78, 96, 62), (124, 132, 92), (96, 104, 80)]
    for k in range(13):                        # hanging twigs
        x = S * rnd.uniform(.2, .8); y = S * rnd.uniform(.05, .34); a = math.pi / 2 + rnd.uniform(-.7, .7)
        l = S * rnd.uniform(.28, .5)
        ex, ey = x + math.cos(a) * l, y + math.sin(a) * l
        d.line([(S * .5, S * .03), (x, y), (ex, ey)], fill=(104, 78, 58, 255), width=5)
        for i in range(17):
            t = i / 16
            px, py = x + (ex - x) * t, y + (ey - y) * t
            aa = math.pi / 2 + rnd.uniform(-1.0, 1.0)
            leaf(d, px, py, aa, S * rnd.uniform(.10, .17), S * rnd.uniform(.009, .014), shade(rnd.choice(greens), rnd.uniform(.62, 1.2)), rnd.uniform(-.5, .5))


def dry(d, S, seeds=False):
    cols = [(176, 154, 98), (158, 142, 86), (138, 130, 74), (196, 174, 118), (120, 122, 66)]
    for i in range(110):
        x = S * (.5 + rnd.gauss(0, .11)); a = -math.pi / 2 + rnd.gauss(0, .34) + (x / S - .5) * 1.6
        l = S * rnd.uniform(.42, .95); w = S * rnd.uniform(.003, .0068); c = shade(rnd.choice(cols), rnd.uniform(.55, 1.12)); b = rnd.uniform(-.7, .7)
        pts = []; back = []; px, py, aa = x, S * 1.0, a
        for j in range(11):
            t = j / 10; r = w * (1 - t) ** .7
            nx, ny = -math.sin(aa) * r, math.cos(aa) * r
            pts.append((px + nx, py + ny)); back.append((px - nx, py - ny))
            px += math.cos(aa) * l / 10; py += math.sin(aa) * l / 10; aa += b * .12 * t * 2
        d.polygon(pts + back[::-1], fill=c)
        if seeds and rnd.random() < .3:
            for j in range(9):
                ox, oy = px + rnd.gauss(0, S * .012), py + S * .014 * j
                d.ellipse([ox - S * .006, oy - S * .011, ox + S * .006, oy + S * .011], fill=shade((206, 184, 130), rnd.uniform(.8, 1.1)))


def salt(d, S):
    cols = [(128, 138, 116), (146, 154, 134), (108, 120, 98), (160, 166, 146), (120, 122, 104)]
    for k in range(46):
        a = -math.pi / 2 + rnd.uniform(-1.35, 1.35); l = S * rnd.uniform(.35, .86) * (1 - .25 * abs(a + math.pi / 2) / 1.35)
        x, y = S * (.5 + rnd.uniform(-.06, .06)), S * .98
        ex, ey = x + math.cos(a) * l, y + math.sin(a) * l
        d.line([(x, y), (ex, ey)], fill=(110, 92, 72, 255), width=4)
        for i in range(20):
            t = .22 + .78 * i / 19
            px, py = x + (ex - x) * t + rnd.gauss(0, S * .012), y + (ey - y) * t + rnd.gauss(0, S * .012)
            leaf(d, px, py, rnd.uniform(0, 6.28), S * rnd.uniform(.03, .052), S * rnd.uniform(.010, .016), shade(rnd.choice(cols), rnd.uniform(.6, 1.15)), 0)


A = np.zeros((2 * T, 2 * T, 4), np.float32)
A[:T, :T] = cell(gum); A[:T, T:] = cell(dry); A[T:, :T] = cell(salt); A[T:, T:] = cell(lambda d, S: dry(d, S, True))
os.makedirs(OUT, exist_ok=True)
Image.fromarray((A.clip(0, 1) * 255 + .5).astype(np.uint8)).save(OUT + '/plants_c.png')

CELL = {'gum': (0, .5), 'dry': (.5, .5), 'salt': (0, 0), 'seed': (.5, 0)}      # uv origin, v up
bpy.ops.wm.read_factory_settings(use_empty=True)


class Build:
    def __init__(s):
        s.v = []; s.f = []; s.uv = []; s.n = []; s.c = []; s.m = []

    def card(s, p, x, y, cell, n, tone, mat=1, sway=1.0):
        o = len(s.v); u0, v0 = CELL[cell]
        for (a, b) in ((-.5, 0), (.5, 0), (.5, 1), (-.5, 1)):
            q = Vector(p) + Vector(x) * a + Vector(y) * b
            s.v.append(q); s.uv.append((u0 + (a + .5) * .5 * .985 + .004, v0 + b * .5 * .985 + .004))
            s.n.append(Vector(n(q)).normalized()); s.c.append((tone, tone, tone, sway * b if cell != 'gum' else sway))
        s.f.append((o, o + 1, o + 2, o + 3)); s.m.append(mat)

    def tube(s, pts, radii, col, seg=7):
        rings = []
        for i, p in enumerate(pts):
            d = (Vector(pts[min(i + 1, len(pts) - 1)]) - Vector(pts[max(i - 1, 0)])).normalized()
            x = d.orthogonal().normalized(); y = d.cross(x)
            o = len(s.v); rings.append(o)
            for k in range(seg):
                a = 2 * math.pi * k / seg; r = x * math.cos(a) + y * math.sin(a)
                s.v.append(Vector(p) + r * radii[i]); s.n.append(r); s.uv.append((0, 0))
                j = rnd.uniform(.82, 1.1)
                s.c.append((col[0] * j, col[1] * j, col[2] * j, 0))
        for i in range(len(rings) - 1):
            for k in range(seg):
                a, b = rings[i] + k, rings[i] + (k + 1) % seg
                s.f.append((a, b, b + seg, a + seg)); s.m.append(0)

    def mesh(s, name, mats):
        me = bpy.data.meshes.new(name); me.from_pydata([tuple(p) for p in s.v], [], s.f); me.update()
        uv = me.uv_layers.new(name='UVMap'); cl = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT')
        for l in me.loops:
            uv.data[l.index].uv = s.uv[l.vertex_index]
        for i, c in enumerate(s.c):
            cl.data[i].color = c
        for m in mats:
            me.materials.append(m)
        for p in me.polygons:
            p.material_index = s.m[p.index] if len(mats) > 1 else 0; p.use_smooth = True
        me.normals_split_custom_set_from_vertices([tuple(n) for n in s.n])
        ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob)
        print(name, len(me.polygons), 'faces')
        return ob


def mat(n):
    m = bpy.data.materials.new(n); return m


BARK, LEAF = mat('bark'), mat('leaf')


def tree(name, seed, h, spread):
    global rnd
    rnd = random.Random(seed)
    b = Build()
    low = Build()
    bark = (0.50, 0.46, 0.39)

    def branch(points, radii, sides):
        b.tube(points, radii, bark, sides)
        state = rnd.getstate()
        low.tube(points, radii, bark, max(3, sides // 2))
        rnd.setstate(state)

    lean = rnd.uniform(-.12, .12)
    trunk = [(0, 0, -.5), (0.02, 0, .6), (lean * h * .2, .05, h * .22), (lean * h * .42, -.08, h * .40)]
    branch(trunk, [.36, .29, .235, .20], 9)
    top = Vector(trunk[-1]); tips = []
    n = 5
    for k in range(n):
        a = 2 * math.pi * (k + rnd.uniform(-.25, .25)) / n; out = spread * rnd.uniform(.55, 1.0); up = h * rnd.uniform(.28, .50)
        mid = top + Vector((math.cos(a) * out * .45, math.sin(a) * out * .45, up * .62))
        end = top + Vector((math.cos(a) * out, math.sin(a) * out, up))
        branch([tuple(top - Vector((0, 0, .2))), tuple(mid), tuple(end)], [.15, .095, .04], 6)
        tips.append((end, spread * .42)); tips.append((mid + Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), .9)), spread * .30))
        for q in range(2):
            a2 = a + rnd.uniform(-1.1, 1.1); e2 = mid + Vector((math.cos(a2), math.sin(a2), rnd.uniform(.35, .9))) * spread * rnd.uniform(.35, .55)
            b.tube([tuple(mid), tuple(e2)], [.06, .025], bark, 5)
            tips.append((e2, spread * .33))
    tips.append((top + Vector((0, 0, h * .56)), spread * .42))
    cen = sum((t[0] for t in tips), Vector()) / len(tips)
    for (p, r) in tips:
        for i in range(13):
            d = Vector((rnd.gauss(0, 1), rnd.gauss(0, 1), rnd.gauss(0, .62))).normalized()
            q = p + d * r * rnd.uniform(.35, 1.0)
            s = rnd.uniform(1.25, 2.0) * h / 9
            yaw = rnd.uniform(0, 6.28); x = Vector((math.cos(yaw), math.sin(yaw), rnd.uniform(-.25, .25))).normalized()
            y = (Vector((0, 0, 1)) + Vector((rnd.uniform(-.45, .45), rnd.uniform(-.45, .45), 0))).normalized()
            deep = max(0., min(1., ((q - cen).length / (spread * 1.1))))
            tone = .55 + .50 * deep * (.75 + .25 * d.z) + rnd.uniform(-.06, .06)
            def normal(v):
                return (v - p).normalized() * .75 + (v - cen).normalized() * .5 + Vector((0, 0, .45))

            b.card(q - y * s * .5, x * s, y * s, 'gum', normal, tone)
            if i % 4 == 0:
                # Keep every crown cluster represented from afar with fewer overlapping cards.
                size = s * 1.25
                low.card(q - y * size * .5, x * size, y * size, 'gum', normal, tone)
    return [b.mesh(name, [BARK, LEAF]), low.mesh(name + '_lo', [BARK, LEAF])]


def bush():
    b = Build()
    for i in range(16):
        a = 2.4 * i; r = .06 + .032 * i; tilt = .15 + .045 * i
        o = Vector((math.cos(a), math.sin(a), 0)); x = Vector((-math.sin(a), math.cos(a), 0))
        y = (Vector((0, 0, 1)) + o * tilt).normalized() * rnd.uniform(.55, .82)
        b.card(o * r - Vector((0, 0, .05)), x * rnd.uniform(.75, 1.0), y, 'salt', lambda v: v + Vector((0, 0, .35)), rnd.uniform(.8, 1.1), 0, .35)
    return b.mesh('saltbush', [LEAF])


def tuft(name, cell, n, w, h):
    b = Build()
    for i in range(n):
        a = math.pi * i / n + rnd.uniform(-.2, .2); x = Vector((math.cos(a), math.sin(a), 0)) * w * rnd.uniform(.85, 1.1)
        off = Vector((rnd.uniform(-.1, .1), rnd.uniform(-.1, .1), 0)) * w
        y = Vector((rnd.uniform(-.12, .12), rnd.uniform(-.12, .12), 1)) * h * rnd.uniform(.8, 1.1)
        b.card(off - Vector((0, 0, .03)), x, y, cell, lambda v: Vector((v.x * .5, v.y * .5, 1)), rnd.uniform(.85, 1.1), 0)
    return b.mesh(name, [LEAF])


obs = tree('gum0', 3, 9.5, 3.6) + tree('gum1', 11, 7.6, 3.2) + tree('gum2', 19, 10.6, 4.1)
obs += [bush(), tuft('tuft0', 'dry', 3, .75, .52), tuft('tuft1', 'seed', 3, .7, .66)]
for o in obs:
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT + '/plants.glb', use_selection=True, export_yup=True, export_materials='EXPORT', export_vertex_color='ACTIVE', export_all_vertex_colors=True)
print('ok')
