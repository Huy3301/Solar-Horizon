"""What lies on the ground around the landing sites: trodden ways, wheel tracks, black basalt at the edge of the lava,
cracks in the ice, dune sand.

usage: python sitemaps.py <out_dir> <preview_dir> [body...]

One picture per site, <body>.png. Where it lies and what its two materials look like stands in data/sites.json under
"paint"; shaders/lib/terrain.gdshaderinc lays them over the ground.
  R,G = root of the slope towards east and south ; B, A = how much there is of the first and of the second material
<body>_m.webp says where stones and plants keep away: 256 pixels a side, wherever the materials named by "bare" lie.
"""
import sys, os, json, zlib
import numpy as np
import cv2
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from tiles import pfbm, smooth, SMAX

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
SITES = json.load(open(os.path.join(ROOT, 'data', 'sites.json')))
N = 1024


class Ground:
    """A square of ground in the metres of the site: X to the east, Z to the south."""

    def __init__(g, body):
        g.site = SITES[body]
        g.size = float(g.site['paint']['size'])
        g.at = np.array(g.site['paint']['at'], float)
        g.m = g.size / N
        t = ((np.arange(N) + .5) / N - .5) * g.size
        g.X, g.Z = np.meshgrid(t + g.at[0], t + g.at[1])
        g.seed = zlib.crc32(body.encode()) % 100000
        g.h = np.zeros((N, N)); g.a = np.zeros((N, N)); g.b = np.zeros((N, N))

    def noise(g, scale, octaves=4, seed=0):
        """Uneven, about 1 up and down, with features of this many metres."""
        return pfbm(N, g.size / scale, octaves, g.seed + seed)

    def warped(g, by, scale, seed=0):
        return g.X + by * g.noise(scale, 3, seed), g.Z + by * g.noise(scale, 3, seed + 1)

    def around(g, x, z):
        """Distance to a point, and a number that changes with the direction only, for rays (features per turn in k)."""
        dx, dz = g.X - x, g.Z - z
        r = np.hypot(dx, dz) + 1e-6
        return r, np.arctan2(dz, dx)

    def rays(g, phi, k, octaves=3, seed=0):
        """1-D noise over a full turn, about 1 up and down."""
        n = 4096
        f = np.fft.rfftfreq(n) * n
        amp = np.where(f > 0, 1 / np.maximum(f, 1) ** .8 / (1 + np.exp(-(f - k * .7) * 4 / k)) / (1 + (f / (k * 2 ** octaves)) ** 6), 0)
        s = np.fft.irfft(np.fft.rfft(np.random.default_rng(g.seed + seed).standard_normal(n)) * amp, n)
        s /= s.std()
        return np.interp((phi % (2 * np.pi)) / (2 * np.pi) * n, np.arange(n + 1), np.append(s, s[0]))

    def line(g, pts, wobble=.6, scale=14., seed=0, fray=.12, reach=60.):
        """Distance to a smooth line through these points (positive on its left), and how far along it one is."""
        p = np.array(pts, float)
        p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
        out = []
        for i in range(1, len(p) - 2):
            k = max(int(np.hypot(*(p[i + 1] - p[i])) / .2), 2)
            t = np.linspace(0, 1, k, endpoint=False)[:, None]
            a, b, c, d = p[i - 1:i + 3]
            out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - 3 * c + d - a) * t ** 3))
        q = np.vstack(out)
        s = np.append(0, np.cumsum(np.hypot(*np.diff(q, axis=0).T)))
        tan = np.gradient(q, axis=0); tan /= np.hypot(*tan.T)[:, None] + 1e-9
        r = np.random.default_rng(g.seed + 7000 + seed).standard_normal(len(s) * 2)
        w = cv2.GaussianBlur(r[None], (0, 0), scale / .2 / 2.5)[0][:len(s)]
        w *= wobble / (w.std() + 1e-9)
        q = q + np.stack([-tan[:, 1], tan[:, 0]], 1) * w[:, None]
        x, z = (g.warped(fray, 1.6, 900 + seed) if fray else (g.X, g.Z))
        d, i = cKDTree(q).query(np.stack([x.ravel(), z.ravel()], 1), distance_upper_bound=reach, workers=4)
        i = np.minimum(i, len(s) - 1)
        side = np.sign((x.ravel() - q[i, 0]) * tan[i, 1] - (z.ravel() - q[i, 1]) * tan[i, 0])
        return (np.minimum(d, 1e3) * np.where(side == 0, 1, side)).reshape(N, N), s[i].reshape(N, N)

    def plates(g, scale, seed=0, fray=.35, stretch=(1., 1.), turn=0.):
        """Broken into pieces of about this many metres: distance to the next crack, and a number for each piece."""
        x, z = g.warped(fray * scale * .3, scale * 1.4, 300 + seed)
        c, s = np.cos(turn), np.sin(turn)
        u, v = (x * c + z * s) / stretch[0], (z * c - x * s) / stretch[1]
        r = np.random.default_rng(g.seed + 400 + seed)
        lim = [u.min() - 2 * scale, u.max() + 2 * scale, v.min() - 2 * scale, v.max() + 2 * scale]
        i, j = np.meshgrid(np.arange(int((lim[1] - lim[0]) / scale)), np.arange(int((lim[3] - lim[2]) / scale)))
        p = np.stack([lim[0] + (i.ravel() + r.random(i.size)) * scale, lim[2] + (j.ravel() + r.random(i.size)) * scale], 1)
        d, k = cKDTree(p).query(np.stack([u.ravel(), v.ravel()], 1), k=2, workers=4)
        a, b = p[k[:, 0]], p[k[:, 1]]
        edge = (d[:, 1] ** 2 - d[:, 0] ** 2) / (2 * np.hypot(*(b - a).T) + 1e-9)
        q = np.stack([u.ravel(), v.ravel()], 1) - a
        return edge.reshape(N, N), k[:, 0].reshape(N, N), q.reshape(N, N, 2), r.random((len(p), 4))

    def waves(g, length, deg, warp=.35, seed=0):
        """Ripples of sand with sharp crests: 0 in the troughs, 1 on top. deg: where the wind blows, from north over east."""
        x, z = g.warped(warp * length, length * 3.2, 500 + seed)
        a = np.radians(deg)
        q = (x * np.sin(a) - z * np.cos(a)) / length + .32 * g.noise(length * 9, 2, 510 + seed)
        f = q % 1.0
        up = np.where(f < .64, f / .64, (1 - f) / .36)               # the lee side is the steep one
        return up * up * (1.5 - .5 * up)


def stripe(d, w, soft):
    """1 within w of a line, 0 outside."""
    return 1 - smooth(w - soft, w + soft, np.abs(d))


def spot(xz, r, forward):
    """In front (or behind) of something that stands at xz and is turned by r degrees."""
    return [xz[0] + forward * np.sin(np.radians(r)), xz[1] - forward * np.cos(np.radians(r))]


# ------------------------------------------------------------------ one recipe per site
def earth(g):
    """Between the buildings the grass is gone: footways, and an apron with tyre marks from the hangar to the pad."""
    fine, low = g.noise(1.5, 4, 1), g.noise(8, 3, 2)

    def way(pts, w, seed, worn=1.0, wobble=.55, ruts=()):
        d, s = g.line(pts, wobble, 11, seed)
        e = w * (1 + .22 * low) + .20 * fine
        k = 1 - smooth(e - .5, e + .5, np.abs(d))
        g.a = np.maximum(g.a, k * worn * np.clip(.92 + .22 * fine, 0, 1))
        g.h -= .06 * k * (1 - stripe(d, w * .4, w * .4) * -.5)
        for x in ruts:
            t = stripe(d - x, .17, .13) * np.clip(.55 + .5 * g.noise(5, 3, 40 + seed), 0, 1)
            g.b = np.maximum(g.b, t); g.h -= .05 * t
            g.h += .03 * stripe(np.abs(d - x) - .38, .10, .12) * k

    way([(66, -20), (50, -15.5), (37, -13), (28, -10.6), (20, -7.2), (13, -4)], 1.25, 1)               # where one starts
    way([(40, -13.6), (47, -22), (54, -33), (59.5, -40)], .75, 2)                                      # to the dish
    way([(14, 3), (28, 8), (40, 10.5), (48.5, 13), (49.3, 22), (49, 32)], .7, 3)                       # along the panels
    way([(5, 14), (13, 28), (22, 40), (31, 48.5)], .8, 4)                                              # to the tower
    dome = spot((-44, 48), 30, 17.5)
    way([(-9, 12), (-19, 20), (-28, 27), dome], .9, 5)
    way([dome, (-46, 30.5), (-55, 31.5), spot((-72, 34), 95, 14.5)], .6, 6, .85)
    way([(8, 15), (13, 24), (20, 33), (27, 36)], .5, 7, .7)
    door = spot((-62, -26), 250, -13.0)
    way([door, (-38, -27), (-25, -20), (-13, -11)], 5.2, 8, .95, .8, (-3.1, -1.7, 1.2, 2.7))
    way([(-30, -23), (-33, -33), (-36.5, -41), (-37.5, -50)], 2.6, 9, .9, .7, (-.95, .95))             # to the containers
    r, phi = g.around(-37, -47)
    yard = 1 - smooth(5, 9.5, r + 1.2 * low + .5 * fine)
    g.a = np.maximum(g.a, yard * .85)
    r, phi = g.around(0, 0)                                                                            # around the pad
    ring = 1 - smooth(1.0, 3.4, np.abs(r - 16.2) + .7 * low + .35 * fine)
    g.a = np.maximum(g.a, ring * .8)
    g.a *= 1 - .75 * smooth(.6, 1.6, g.noise(2.6, 3, 9)) * (1 - g.b)                                   # tufts that hold out


def moon(g):
    """Around the lander the engine has swept the dust off, and two people have walked it dark again."""
    fine, low = g.noise(1.2, 4, 1), g.noise(6, 3, 2)
    r, phi = g.around(0, 0)
    g.b = (1 - smooth(5, 31, r + 2.5 * low)) * np.clip(.62 + .30 * g.rays(phi + .02 * low, 22, 3, 3), 0, 1)
    steps = np.clip(.5 + .9 * g.noise(.8, 2, 4), 0, 1)

    def walk(pts, w, seed, k=1.):
        d, s = g.line(pts, .5, 7, seed, .3)
        t = (1 - smooth(w * .4, w * 1.5, np.abs(d) + .15 * fine)) * k
        g.a = np.maximum(g.a, t * (.45 + .55 * steps)); g.h -= .05 * t * steps

    out = spot((0, 0), 20, 4.2)
    walk([out, (6, -9), (9, -14)], .8, 1)                                      # to the flag
    walk([out, (-6, -10), (-14, -13), (-17, -15)], .7, 2)                      # to the camera on its tripod
    walk([out, (-7, 1), (-13, 9), (-18, 15)], .9, 3)                           # the instruments, eighteen metres off
    walk([(-13, 9), (-19, 6), (-22, 9)], .7, 4, .8)
    walk([out, (9, -3), (24, -4), (43, 1), (58, -3)], .55, 5, .9)              # Armstrong's run to the crater, and back
    walk([(58, -3), (40, -2), (22, -7), (7, -5)], .5, 6, .8)
    near = (1 - smooth(4.5, 10.5, r + 1.6 * low))
    g.a = np.maximum(g.a, near * np.clip(.35 + .5 * steps + .2 * low, 0, 1)); g.h -= .05 * near * steps
    r2, phi2 = g.around(*g.site['pad'])
    ray = .30 + .24 * g.rays(phi2, 26, 3, 5) * smooth(4, 16, r2)
    g.b = np.maximum(g.b, (1 - smooth(9, 27, r2 + 2 * low)) * np.clip(ray, 0, 1))


def mars(g):
    """The tracks of the rover, and dark sand in ripples between the pale plates."""
    fine, low = g.noise(1.4, 4, 1), g.noise(9, 3, 2)
    back = spot((0, 0), 60, -1.2)
    d, s = g.line([back, (-9, 5.5), (-24, 12), (-42, 11), (-60, 1), (-80, -16), (-104, -24), (-134, -22), (-170, -30)], .9, 22, 1, .05)
    ruts = stripe(np.abs(d) - 1.12, .24, .10) * np.clip(1 - (s - 60) / 110, .25, 1)
    r, phi = g.around(0, 0)
    sand = smooth(.25, 1.0, g.noise(34, 4, 3)) * smooth(8, 20, r)
    g.h += .09 * sand * g.waves(2.5, 70, .4, 1)
    top = g.waves(2.5, 70, .4, 1)
    g.b = sand * (1 - .55 * smooth(.55, .95, top)) * np.clip(.95 + .15 * fine, 0, 1)
    g.b *= 1 - ruts
    g.a = ruts * np.clip(.80 + .25 * g.noise(.6, 2, 4), 0, 1)
    g.h -= .055 * ruts; g.h += .025 * stripe(np.abs(np.abs(d) - 1.12) - .36, .07, .09)


def io(g):
    """A broken belt of black basalt before the lava, and sulphur burnt brown around it."""
    x, z, rad = g.site['lava']
    fine, low = g.noise(1.6, 4, 1), g.noise(7, 3, 2)
    r, phi = g.around(x, z)
    gap = smooth(.55, 1.05, g.rays(phi, 5, 2, 3))
    rim = rad + 9.5 + 3.8 * g.rays(phi, 4, 2, 4) + 1.7 * g.rays(phi, 19, 2, 5)
    rim = rim * (1 - gap) + (rad + 1.0) * gap
    edge, ids, q, rnd = g.plates(3.6, 1, .5)
    c = np.array([rim, r])
    # a plate belongs to the belt as a whole, so its border is a row of broken slabs; some lie farther out by themselves
    n = ids.max() + 1
    cnt = np.bincount(ids.ravel(), minlength=n) + 1e-9
    far = np.bincount(ids.ravel(), (r - rim).ravel(), minlength=n) / cnt
    lone = rnd[:n, 0] < .55 * np.exp(-np.maximum(far, 0) / 6.5)
    is_ = (far < 0) | (lone & (np.bincount(ids.ravel(), r.ravel(), minlength=n) / cnt > rad))
    slab = is_[ids].astype(float)
    crack = 1 - smooth(.10, .34, edge + .05 * fine)
    g.a = cv2.GaussianBlur(slab * (1 - .9 * crack * smooth(rad + 5, rad + 14, r)), (0, 0), .7)
    lift = (rnd[:n, 1] - .3)[ids] * .45 + (q[..., 0] * (rnd[:n, 2] - .5)[ids] + q[..., 1] * (rnd[:n, 3] - .5)[ids]) * .22
    g.h += cv2.GaussianBlur(slab * (.28 + lift) * (1 - crack), (0, 0), 1.0) + .035 * slab * fine
    burnt = 1 - smooth(rad + 6, rad + 44, r + 6 * low + 7 * g.rays(phi, 11, 3, 6))
    g.b = np.clip(burnt * (.80 + .22 * low), 0, 1)


def ridge(g, pts, w, high, seed, wobble=1.6, scale=30, seam=1.0, bare=1.0):
    """What the tides of Europa make of a crack: two banks of ice with a dark seam between."""
    d, s = g.line(pts, wobble, scale, seed, .25, 90)
    q = np.abs(d) / w
    vary = np.clip(1 + .30 * g.noise(26, 2, 60 + seed), .3, 1.6)
    ends = smooth(0, 26, s) * (1 - smooth(s.max() - 14, s.max(), s))
    g.h += high * vary * ends * (np.exp(-((q - 1) / .55) ** 2) - 1.05 * np.exp(-(q / .42) ** 2))
    fine = g.noise(1.4, 4, 70 + seed)
    dark = np.clip(np.exp(-(q / .46) ** 2.6) * 1.15 + .26 * np.exp(-(q / 2.0) ** 2) * np.clip(.65 + .55 * g.noise(5, 3, 80 + seed), 0, 1.4), 0, 1)
    g.a = np.maximum(g.a, dark * seam * ends * np.clip(.95 + .15 * fine, 0, 1))
    clean = np.exp(-((q - 1.25) / .75) ** 2) * smooth(-.35, .75, g.noise(9, 3, 90 + seed))
    g.b = np.maximum(g.b, clean * bare * ends)


def hair(g, scale, wide, deep, seed, k=1., **kw):
    """Fine cracks between pieces of about this size."""
    edge, ids, q, rnd = g.plates(scale, seed, .38, **kw)
    c = 1 - smooth(wide * .5, wide * 1.5, edge)
    g.a = np.maximum(g.a, c * k); g.h -= deep * c


def europa(g):
    """Double ridges run together towards the relay, dark in the middle and with bare ice on their flanks."""
    hair(g, 31, .32, .10, 1, .55)
    hair(g, 11, .16, .05, 2, .30)
    ridge(g, [(-70, 150), (-34, 104), (-6, 64), (5, 32), (20, 6), (52, -16), (96, -52), (134, -106), (162, -150), (178, -190), (196, -240)], 3.3, .62, 1)
    ridge(g, [(128, 110), (112, 58), (101, 8), (108, -46), (136, -98), (166, -146), (190, -178)], 2.2, .42, 2)
    ridge(g, [(-70, -40), (-14, -66), (46, -84), (104, -116), (150, -146), (178, -158), (220, -150)], 2.5, .46, 3)
    ridge(g, [(250, -20), (206, -70), (194, -120), (186, -150)], 1.5, .30, 4)


def titan(g):
    """A dry river bed with pale gravel, and dunes of dark sand beside it."""
    fine, low = g.noise(1.5, 4, 1), g.noise(10, 3, 2)
    d, s = g.line([(150, 92), (96, 58), (50, 40), (18, 14), (0, 0), (-12, 16), (-34, 40), (-72, 52), (-130, 74)], 3.2, 26, 1, .5)
    bed = 1 - smooth(6, 13, np.abs(d) + 2.4 * low + .8 * fine)
    bars = np.clip(.72 + .35 * g.noise(6, 3, 3), 0, 1)
    g.b = bed * bars
    g.h -= .22 * bed
    along = np.array([.62, -.78])
    dunes = np.zeros((N, N))
    for x, z, l, w, k in ((-26, -20, 42, 9.5, 1), (-64, -62, 95, 12, 1), (34, -66, 60, 9, .9), (82, -28, 46, 7, .8), (-96, 4, 52, 9, .9), (-70, 118, 80, 11, 1), (60, 104, 60, 9, .9)):
        u = (g.X - x) * along[0] + (g.Z - z) * along[1]; v = -(g.X - x) * along[1] + (g.Z - z) * along[0]
        v = v + 3.5 * low + u * u / l * .10
        dunes = np.maximum(dunes, k * np.clip(1.25 - (np.abs(u) / l) ** 2.4 - (np.abs(v) / w) ** 1.7, 0, 1))
    g.a = smooth(.10, .45, dunes + .06 * fine)
    top = g.waves(1.7, 142, .45, 2)
    g.h += .055 * top * g.a
    g.a *= 1 - .22 * smooth(.6, 1, top)
    g.b *= 1 - g.a


def pluto(g):
    """The border of one of the slowly turning cells of nitrogen ice, and what the gate has drawn into the frost."""
    fine, low = g.noise(1.8, 4, 1), g.noise(12, 3, 2)
    edge = np.full((N, N), 1e3)
    for i, pts in enumerate(([(-190, 30), (-120, 52), (-74, 88), (-52, 132), (-58, 190), (-90, 250)],
                             [(-74, 88), (-66, 44), (-70, -10), (-46, -66), (-20, -120)],
                             [(-52, 132), (-14, 104), (30, 84), (70, 62), (112, 40), (190, 52)],
                             [(70, 62), (78, 8), (60, -48), (70, -120)], [(112, 40), (120, 110), (96, 170), (110, 250)])):
        edge = np.minimum(edge, np.abs(g.line(pts, 2.6, 26, 20 + i, .3, 90)[0]))
    k = np.exp(-(edge / 2.4) ** 2)
    g.h -= 1.0 * np.exp(-(edge / 4.2) ** 2)
    g.a = np.clip(k * (.85 + .3 * low) + .35 * np.exp(-(edge / 10) ** 2) * np.clip(.4 + .6 * low, 0, 1), 0, 1)
    pits = smooth(1.2, 2.0, g.noise(5, 1, 4)) * np.exp(-(edge / 24) ** 2)
    g.h -= .35 * pits; g.a = np.maximum(g.a, .6 * pits)
    r, phi = g.around(0, 0)
    worn = np.clip(.75 + .45 * g.noise(5, 3, 5), 0, 1)
    draw = np.zeros((N, N))
    for rr, w in ((25, .9), (28.4, .35), (37, .6), (50, 1.1), (52.8, .3)):
        draw = np.maximum(draw, stripe(r - rr, w, .3))
    for i in range(16):
        a = (phi - i * np.pi / 8 + np.pi) % (2 * np.pi) - np.pi
        on = (r > 28) & (r < (50 if i % 2 == 0 else 37)) & (np.abs(a) < 1)
        draw = np.maximum(draw, stripe(np.sin(a) * r, .42 if i % 2 else .7, .25) * on)
    g.b = draw * worn; g.h -= .10 * draw * worn


def enceladus(g):
    """The cracks the jets come from: deep blue, with fresh snow on both sides."""
    low = g.noise(14, 3, 2)
    x, z = g.warped(3.0, 60, 5)
    q = x + .06 * z
    lines = np.interp(q, np.linspace(q.min(), q.max(), 700), cv2.GaussianBlur(np.random.default_rng(g.seed).standard_normal((1, 700)), (0, 0), 5)[0] * 6)
    g.h += .13 * lines
    g.a = .30 * smooth(.7, 1.5, -lines)
    for i, (x0, w, hi) in enumerate(((-7, 3.6, .75), (-84, 2.7, .55), (88, 2.9, .6))):
        ridge(g, [(x0 - 16, -260), (x0 - 7, -130), (x0 + 2, -40), (x0, 40), (x0 - 9, 130), (x0 - 26, 260)], w, hi, 10 + i, 2.2, 40, 1.0, 0.0)
        d, s = g.line([(x0 - 16, -260), (x0 - 7, -130), (x0 + 2, -40), (x0, 40), (x0 - 9, 130), (x0 - 26, 260)], 2.2, 40, 10 + i, .25, 90)
        g.b = np.maximum(g.b, np.exp(-((np.abs(d) / w - 2.4) / 2.0) ** 2) * np.clip(.75 + .4 * low, 0, 1))
    hair(g, 19, .14, .05, 7, .35, stretch=(1., 2.6))


def ganymede(g):
    """Grooves, combed one way and then another."""
    fine, low = g.noise(1.6, 4, 1), g.noise(16, 3, 2)
    where = smooth(-.10, .10, (g.X * .5 + g.Z * .86) / 60 + .22 * g.noise(90, 1, 3))

    def comb(deg, seed, scale):
        x, z = g.warped(2.2, 45, seed)
        a = np.radians(deg)
        q = x * np.cos(a) + z * np.sin(a)
        t = np.linspace(q.min(), q.max(), 1400)
        r = np.random.default_rng(g.seed + seed)
        px = (t[1] - t[0])
        n = sum(cv2.GaussianBlur(r.standard_normal((1, 1400)), (0, 0), scale * k / px / 2.2)[0] * f / cv2.GaussianBlur(r.standard_normal((1, 1400)), (0, 0), scale * k / px / 2.2)[0].std() for k, f in ((1, .55), (2.7, .9)))
        return np.interp(q, t, n / n.std())

    h = comb(35, 21, 5.0) * (1 - where) + comb(118, 22, 7.5) * where
    seam = np.exp(-((where - .5) / .16) ** 2)
    g.h += .42 * h * (1 - seam)
    g.a = np.clip(smooth(.5, 1.5, -h + .30 * low + .1 * fine) * .7, 0, 1)
    g.b = np.clip(smooth(.8, 1.8, h + .30 * low + .1 * fine) * .7, 0, 1) * (1 - g.a)


def crater(g, x, z, rad, k=1., rim_b=1., floor_a=0.):
    """Small and fresh."""
    r, phi = g.around(x, z)
    u = r / rad
    u = u * (1 + .06 * g.rays(phi, 5, 1, int(abs(x * 7 + z)) % 97) * smooth(.3, .9, u))
    g.h += k * rad * (np.where(u < 1, .20 * (u * u - 1), 0) + .055 * np.exp(-((u - 1.04) / .20) ** 2))
    g.b = np.maximum(g.b, rim_b * np.clip(np.exp(-((u - 1.0) / .22) ** 2) + .45 * np.exp(-((u - 1) / 1.1) ** 2) * (u > 1) * np.clip(.6 + .5 * g.rays(phi, 24, 2, 11), 0, 1.4), 0, 1))
    g.a = np.maximum(g.a, floor_a * (1 - smooth(.55, .85, u)))


def callisto(g):
    """Dark dust, and ice wherever something has broken through it."""
    low = g.noise(18, 4, 2)
    g.a = .55 * smooth(.1, 1.2, g.noise(40, 4, 3)) * np.clip(.9 + .2 * g.noise(1.6, 3, 4), 0, 1)
    g.b = .6 * smooth(1.3, 2.3, low)
    r = np.random.default_rng(g.seed)
    for i in range(26):
        x, z = g.at + (r.random(2) - .5) * g.size * .92
        rad = 2.0 * (9.0 / 2.0) ** (r.random() ** 2.0)
        if np.hypot(x - g.site['pad'][0], z - g.site['pad'][1]) > 22 + rad:
            crater(g, x, z, rad, 1, .9, .7)


def triton(g):
    """Frost in cells like the skin of a melon, and what the geysers have blown over it."""
    low = g.noise(12, 3, 2)
    edge, ids, q, rnd = g.plates(38, 3, .45)
    rim = np.exp(-(edge / 2.6) ** 2)
    g.h += .60 * rim - .45 * np.exp(-(edge / .9) ** 2)
    g.b = np.clip(.75 * np.exp(-(edge / 4.0) ** 2) * (.8 + .4 * low), 0, 1)
    wind = np.array([-1, .35]) / np.hypot(1, .35)
    for x, z, k in ((96, -62, 1.), (22, -34, .8), (118, 66, .9), (-34, 96, .85), (60, -128, .9), (-60, -72, .8), (6, 128, .7)):
        u = (g.X - x) * wind[0] + (g.Z - z) * wind[1]; v = -(g.X - x) * wind[1] + (g.Z - z) * wind[0]
        w = 1.4 + .16 * np.maximum(u, 0)
        comb = np.clip(.62 + .5 * np.interp(np.clip(v / w, -3, 3), np.linspace(-3, 3, 200), g.rays(np.linspace(0, 2 * np.pi, 200), 34, 3, int(x) % 50)), 0, 1.3)
        fan = np.exp(-(v / w) ** 2) * smooth(-1.5, 3, u) * np.exp(-np.maximum(u, 0) / 58) * comb
        vent = np.exp(-(np.hypot(u, v) / 1.6) ** 2)
        g.a = np.maximum(g.a, np.clip(k * (fan + vent), 0, 1)); g.h -= .4 * vent
    g.b *= 1 - .8 * g.a


def charon(g):
    """Old grey ice, stained red, with white where it has cracked."""
    low = g.noise(14, 4, 2)
    g.a = .85 * smooth(.0, 1.1, g.noise(60, 5, 3)) * np.clip(.9 + .25 * g.noise(1.8, 3, 4), 0, 1)
    d, s = g.line([(-170, -60), (-90, -34), (-30, 2), (10, 88), (70, 128), (170, 150)], 3, 40, 1, .4, 90)
    d2, s2 = g.line([(170, -120), (96, -58), (70, 6), (92, 90), (150, 170)], 2.5, 34, 2, .4, 90)
    for q, w in ((np.abs(d), 2.4), (np.abs(d2), 1.7)):
        g.h -= .9 * np.exp(-(q / w) ** 2) - .18 * np.exp(-((q - 2.2 * w) / w) ** 2)
        g.b = np.maximum(g.b, np.exp(-((q - .9 * w) / (.75 * w)) ** 2) * np.clip(.7 + .5 * low, 0, 1))
        g.a *= 1 - np.exp(-(q / (2.2 * w)) ** 2)
    r = np.random.default_rng(g.seed)
    for i in range(9):
        x, z = g.at + (r.random(2) - .5) * g.size * .9
        rad = 2.0 + 5 * r.random() ** 2
        if np.hypot(x - g.site['pad'][0], z - g.site['pad'][1]) > 22 + rad:
            crater(g, x, z, rad, 1, .75)


def mercury(g):
    """Hollows: shallow bright pits, eaten into the floor of the basin."""
    fine, low = g.noise(1.5, 4, 1), g.noise(9, 3, 2)
    r, phi = g.around(*g.site['pad'])
    where = smooth(.15, 1.1, g.noise(52, 3, 3)) * smooth(20, 30, r)
    f = g.noise(11, 2, 4) + 2.2 * (where - 1) + .15 + .10 * fine
    pit = smooth(.55, .95, f)
    g.h -= .75 * pit; g.h += .06 * pit * fine
    halo = smooth(-.9, .7, f)
    g.b = np.clip(pit * (.92 + .1 * fine) + .42 * halo * (1 - pit), 0, 1)
    g.a = .8 * smooth(.2, 1.3, g.noise(44, 4, 5)) * (1 - halo)


def venus(g):
    """Flat plates of lava with dark soil between them; around the old lander the rock is swept clean."""
    fine, low = g.noise(1.5, 4, 1), g.noise(12, 3, 2)
    edge, ids, q, rnd = g.plates(3.1, 1, .7, (1.25, .9), .5)
    n = ids.max() + 1
    some = smooth(-.2, .9, g.noise(30, 3, 6))
    wide = .10 + .5 * smooth(-.2, 1.2, low)
    joint = 1 - smooth(wide, wide + .22, edge + .07 * fine)
    gone = (rnd[:n, 0] < .30)[ids] * smooth(-.6, .4, low)                       # plates the soil has covered
    joint = np.maximum(joint, gone * np.clip(.9 + .3 * fine, 0, 1)) * (.25 + .75 * some)
    g.a = np.clip(joint * .9, 0, 1)
    tilt = (q[..., 0] * (rnd[:n, 2] - .5)[ids] + q[..., 1] * (rnd[:n, 3] - .5)[ids]) * .10
    g.h += cv2.GaussianBlur((1 - joint) * (.16 + .12 * rnd[:n, 1][ids] + tilt), (0, 0), .8)
    v = next(p for p in g.site['props'] if p['m'] == 'venera')
    r, phi = g.around(v['x'], v['z'])
    clean = (1 - smooth(3, 9, r + .8 * low)) * np.clip(.75 + .3 * g.rays(phi, 20, 2, 5), 0, 1)
    g.b = clean * (1 - .6 * joint); g.a *= 1 - .7 * clean


RECIPES = {k: v for k, v in globals().items() if k in SITES and callable(v)}


def finish(g, name, out, prev):
    # nothing reaches the border of the picture
    u = np.maximum(np.abs(g.X - g.at[0]), np.abs(g.Z - g.at[1])) / (g.size / 2)
    r = np.hypot(g.X - g.at[0], g.Z - g.at[1]) / (g.size / 2)
    keep = (1 - smooth(.72, .97, r + .035 * g.noise(24, 3, 777))) * (1 - smooth(.94, .99, u))
    h = g.h * keep
    gz, gx = np.gradient(h, g.m)
    gx, gz = gx * keep, gz * keep
    a, b = np.clip(g.a * keep, 0, 1), np.clip(g.b * keep, 0, 1)
    root = lambda s: np.sign(s) * np.sqrt(np.clip(np.abs(s) / SMAX, 0, 1)) * .5 + .5
    fine = lambda v: np.round(np.clip(v, 0, 1) * 63) / 63
    im = np.stack([np.round(root(gx) * 127.5) / 127.5, np.round(root(gz) * 127.5) / 127.5, fine(a), fine(b)], -1)
    im = np.clip(np.round(im * 255), 0, 255).astype(np.uint8)
    flat = (np.abs(gx) < 2e-4) & (np.abs(gz) < 2e-4)
    im[flat, :2] = 128
    cv2.imwrite(f'{out}/{name}.png', im[..., [2, 1, 0, 3]], [cv2.IMWRITE_PNG_COMPRESSION, 9])
    p = g.site['paint']
    if p.get('bare'):
        bare = np.maximum.reduce([{'a': a, 'b': b}[k] for k in p['bare']])
        bare = np.sqrt((bare ** 2).reshape(256, N // 256, 256, N // 256).mean((1, 3)))
        cv2.imwrite(f'{out}/{name}_m.webp', cv2.merge([np.uint8(np.round(bare * 63) / 63 * 255)] * 3), [cv2.IMWRITE_WEBP_QUALITY, 101])
    # a look at it from above, the sun low in the north-west
    base = np.array(json.load(open(os.path.join(ROOT, 'data', 'terrain.json')))[name].get('bounce_color', [.2, .2, .2]))
    col = np.broadcast_to(base, (N, N, 3)).copy()
    for m, c in ((b, p['b']), (a, p['a'])):
        col = col * (1 - m[..., None]) + np.array(c[:3]) * m[..., None]
    L = np.array([-.6, .5, -.6]); L /= np.linalg.norm(L)
    n_ = np.stack([-gx, np.ones_like(gx), -gz], -1); n_ /= np.linalg.norm(n_, axis=-1, keepdims=True)
    lit = np.clip(n_ @ L, 0, 1) / L[1]
    pv = np.clip(col * lit[..., None] * .75 / max(base.max(), .12) * .8, 0, 1) ** (1 / 2.2)
    pv = (pv[..., ::-1] * 255).astype(np.uint8).copy()
    px = lambda x, z: (int((x - g.at[0]) / g.m + N / 2), int((z - g.at[1]) / g.m + N / 2))
    cv2.circle(pv, px(*g.site['pad']), int(16 / g.m), (255, 160, 40), 2)
    if 'relay' in g.site:
        cv2.circle(pv, px(*g.site['relay']), int(5 / g.m), (255, 255, 0), 3)
    for q in g.site['props']:
        cv2.circle(pv, px(q['x'], q['z']), 4, (60, 60, 255), 2)
    for q in g.site['deposits']:
        cv2.circle(pv, px(q[1], q[2]), 3, (60, 255, 60), 2)
    cv2.putText(pv, f'{name} {g.size:.0f} m', (10, 34), cv2.FONT_HERSHEY_SIMPLEX, 1.1, (255, 255, 255), 3)
    cv2.imwrite(f'{prev}/site_{name}.jpg', pv, [cv2.IMWRITE_JPEG_QUALITY, 88])
    print(f'{name:10s} {g.size:.0f} m, {g.m:.2f} m a pixel, slope to {max(np.abs(gx).max(), np.abs(gz).max()):.2f}, {os.path.getsize(f"{out}/{name}.png") / 1e6:.2f} MB', flush=True)


if __name__ == '__main__':
    out, prev = sys.argv[1:3]
    os.makedirs(out, exist_ok=True); os.makedirs(prev, exist_ok=True)
    for nm in (sys.argv[3:] or RECIPES):
        g = Ground(nm)
        RECIPES[nm](g)
        finish(g, nm, out, prev)
