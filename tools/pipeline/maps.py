"""Turns public planetary maps (NASA, USGS, NOAA...) into the game's globe textures.

usage: python -I maps.py <source_dir> <out_dir> <preview_dir> body [body...]

Outputs per body in <out_dir>/<body>/:
  albedo.png|jpg   3x2 cubemap sheet, sRGB (Earth: alpha = land coverage)
  normal.jpg       3x2 cubemap sheet, object-space normal (landable worlds + a few others)
  albedo_lo.jpg    small cubemap that stays in memory for distant views
  height.png/json  3x2 sheet of 16-bit heights + ruggedness mask, with gutters
  night.jpg / clouds.jpg  where available
"""
import sys, os, json, gc
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import cv2
import tifffile
import cubemap as cm

cv2.setNumThreads(2)
SRC, OUT, PREV = sys.argv[1:4]
SCALE = 50.0
GUTTER = 10


# ---------------------------------------------------------------- loading
def load(name, width=None):
    p = os.path.join(SRC, name)
    if name.endswith('.tif'):
        try:
            a = tifffile.memmap(p, mode='r')
        except Exception:
            a = tifffile.imread(p)
        if a.ndim == 3 and a.shape[0] in (3, 4) and a.shape[2] > 4:
            ch = []
            for i in range(3):
                c = np.asarray(a[i])
                ch.append(resize_w(c, width) if width else c.astype(np.float32))
            return np.stack(ch, -1)
        a = np.asarray(a)
    else:
        a = cv2.imread(p, cv2.IMREAD_UNCHANGED)
        if a.ndim == 3:
            a = a[..., ::-1] if a.shape[2] == 3 else a[..., [2, 1, 0, 3]]
    return resize_w(a, width) if width else a.astype(np.float32)


def resize_w(a, width):
    if width >= a.shape[1]:
        return np.asarray(a).astype(np.float32)
    h = width // 2 if abs(a.shape[1] / a.shape[0] - 2) < 0.05 else int(a.shape[0] * width / a.shape[1])
    return cv2.resize(np.asarray(a), (width, h), interpolation=cv2.INTER_AREA).astype(np.float32)


def lum(a):
    return a if a.ndim == 2 else a @ np.array([0.299, 0.587, 0.114], dtype=np.float32)


def blur_wrap(a, sigma):
    """Gaussian blur with longitude wrap; large sigmas run on a reduced copy."""
    k = max(1, int(sigma / 6))
    h, w = a.shape[:2]
    s = cv2.resize(a, (max(8, w // k), max(4, h // k)), interpolation=cv2.INTER_AREA) if k > 1 else a
    sg = sigma / k
    p = int(sg * 3) + 2
    p = min(p, s.shape[1] - 1)
    e = np.concatenate([s[:, -p:], s, s[:, :p]], 1)
    e = cv2.GaussianBlur(e, (0, 0), sg, borderType=cv2.BORDER_REPLICATE)[:, p:-p]
    return cv2.resize(e, (w, h), interpolation=cv2.INTER_CUBIC) if k > 1 else e


def push_pull(a, valid):
    """Smoothly fills invalid pixels from coarser and coarser averages."""
    a = a.astype(np.float32)
    v = valid.astype(np.float32)
    if a.ndim == 3:
        return np.stack([push_pull(a[..., i], valid) for i in range(a.shape[2])], -1)
    levels = [(a * v, v)]
    while min(levels[-1][0].shape) > 4:
        x, w = levels[-1]
        sz = (max(2, x.shape[1] // 2), max(2, x.shape[0] // 2))
        levels.append((cv2.resize(x, sz, interpolation=cv2.INTER_AREA), cv2.resize(w, sz, interpolation=cv2.INTER_AREA)))
    x, w = levels[-1]
    cur = x / np.maximum(w, 1e-6)
    m = w > 1e-6
    cur[~m] = cur[m].mean() if m.any() else 0
    for x, w in reversed(levels[:-1]):
        up = cv2.resize(cur, (x.shape[1], x.shape[0]), interpolation=cv2.INTER_LINEAR)
        cur = x + up * (1 - np.clip(w, 0, 1))
        cur = np.where(w > 1e-4, x / np.maximum(w, 1e-4) * np.clip(w, 0, 1) + up * (1 - np.clip(w, 0, 1)), up)
    return cur


def fill_missing(a, valid, grow=6, detail_sigma=40, shift=0.37):
    """Fill unmapped regions: smooth base + texture mirrored from the mapped hemisphere."""
    valid = cv2.erode(valid.astype(np.uint8), np.ones((grow, grow), np.uint8)) > 0
    base = push_pull(a, valid)
    hp = base - blur_wrap(base, detail_sigma)
    if a.ndim == 3:
        hp = hp * valid[..., None]
    else:
        hp = hp * valid
    sh = int(a.shape[1] * shift)
    m = np.roll(hp[::-1], sh, 1)
    m2 = np.roll(hp[:, ::-1], sh * 2, 1)
    mv = np.roll(valid[::-1], sh, 1)
    det = np.where(mv[..., None] if a.ndim == 3 else mv, m, m2)
    d = cv2.distanceTransform((~valid).astype(np.uint8), cv2.DIST_L2, 5)
    t = np.clip(d / (detail_sigma * 0.8), 0, 1)
    if a.ndim == 3:
        t = t[..., None]
    return base + det * t


# ---------------------------------------------------------------- noise on the sphere
def value_noise3(p, seed):
    i = np.floor(p).astype(np.int64)
    f = p - i
    u = f * f * f * (f * (f * 6 - 15) + 10)

    def h(ix, iy, iz):
        n = (ix * 374761393 + iy * 668265263 + iz * 2147483647 + seed * 974711) & 0xffffffff
        n = ((n ^ (n >> 13)) * 1274126177) & 0xffffffff
        n = (n ^ (n >> 16)) & 0xffffffff
        return n.astype(np.float64) / 0xffffffff
    r = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (u[..., 0] if dx else 1 - u[..., 0]) * (u[..., 1] if dy else 1 - u[..., 1]) * (u[..., 2] if dz else 1 - u[..., 2])
                r = r + w * h(i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz)
    return r


def fbm(d, freq, octaves=5, seed=1, gain=0.5, ridged=False):
    s = 0; a = 1; n = 0
    for o in range(octaves):
        v = value_noise3(d * freq * 2 ** o + 17.3 * o, seed + o) * 2 - 1
        if ridged:
            v = 1 - 2 * np.abs(v)
        s = s + a * v; n += a; a *= gain
    return s / n


# ---------------------------------------------------------------- colour helpers
def srgb2lin(x):
    x = np.clip(np.asarray(x, dtype=np.float32), 0, 1)
    return np.where(x <= 0.04045, x / np.float32(12.92), ((x + np.float32(0.055)) / np.float32(1.055)) ** np.float32(2.4))


def lin2srgb(x):
    x = np.clip(np.asarray(x, dtype=np.float32), 0, 1)
    return np.where(x <= 0.0031308, x * np.float32(12.92), np.float32(1.055) * np.power(x, np.float32(1 / 2.4)) - np.float32(0.055))


def ramp(t, stops):
    """Piecewise-linear colour ramp; stops = [(t, (r,g,b) in sRGB 0..1), ...]"""
    ts = np.array([s[0] for s in stops], dtype=np.float32)
    cs = np.array([s[1] for s in stops], dtype=np.float32)
    return np.stack([np.interp(t, ts, cs[:, i]) for i in range(3)], -1).astype(np.float32)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- saving
def save_rgb(path, rgb01, q=92):
    im = np.clip(np.round(rgb01 * 255), 0, 255).astype(np.uint8)
    if im.ndim == 3:
        im = im[..., [2, 1, 0, 3]] if im.shape[2] == 4 else im[..., ::-1]
    opts = {'.jpg': [cv2.IMWRITE_JPEG_QUALITY, q, cv2.IMWRITE_JPEG_SAMPLING_FACTOR, cv2.IMWRITE_JPEG_SAMPLING_FACTOR_444], '.png': [cv2.IMWRITE_PNG_COMPRESSION, 9], '.webp': [cv2.IMWRITE_WEBP_QUALITY, q]}
    cv2.imwrite(path, im, opts[os.path.splitext(path)[1]])


def save_cube(body, name, faces, ext='jpg', q=92):
    os.makedirs(os.path.join(OUT, body), exist_ok=True)
    save_rgb(os.path.join(OUT, body, f'{name}.{ext}'), cm.sheet_3x2(faces), q)


def down_faces(faces, n):
    k = faces.shape[1] // n
    return np.stack([cm.box_down(f, k) for f in faces], 0) if k > 1 else faces


def save_height(body, h_m, mask):
    """RGB PNG sheet: R,G = 16-bit height (low, high byte), B = ruggedness mask.

    Both the CPU sampler and the shader decode the very same integers, so the ground the
    player walks on is exactly the ground that is drawn.
    """
    lo, hi = float(h_m.min()), float(h_m.max())
    step = max((hi - lo) / 65000.0, 0.25 if hi - lo > 300 else 0.05)
    q = np.round((h_m - lo) / step).astype(np.uint16)
    m8 = np.clip(np.round(mask * 255), 0, 255).astype(np.uint8)
    faces = np.stack([(q & 255).astype(np.uint8), (q >> 8).astype(np.uint8), m8], -1)
    p = os.path.join(OUT, body, 'height.png')
    cv2.imwrite(p, cm.sheet_3x2(faces)[..., ::-1], [cv2.IMWRITE_PNG_COMPRESSION, 9])
    meta = {'size': int(h_m.shape[1]), 'gutter': GUTTER, 'lo': lo, 'step': step, 'hi': hi}
    with open(os.path.join(OUT, body, 'height.json'), 'w') as f:
        json.dump(meta, f)
    print(f'  {body} height {h_m.shape} range {lo:.0f}..{hi:.0f} m step {step:.4f} file {os.path.getsize(p) / 1e6:.1f} MB', flush=True)


def globe_preview(body, faces, normals=None, tag='', lon0=0.0, view_lon=None, lat=15.0):
    """Orthographic check render, lit from the upper left, so orientation errors are visible."""
    S = 420
    y, x = np.mgrid[0:S, 0:S]
    x = (x + .5) / S * 2 - 1; y = 1 - (y + .5) / S * 2
    x *= 1.05; y *= 1.05
    r2 = x * x + y * y
    z = np.sqrt(np.maximum(0, 1 - r2))
    ims = []
    for vl in (view_lon if view_lon is not None else (0, 90, 180, 270)):
        f = cm.lonlat_to_dir(vl, lat, lon0); up = np.array([0, 1.0, 0]); e = np.cross(up, f); e /= np.linalg.norm(e); n = np.cross(f, e)
        d = x[..., None] * e + y[..., None] * n + z[..., None] * f
        c = sample_cube(faces, d)
        nn = d
        if normals is not None:
            nn = sample_cube(normals, d); nn = nn / (np.linalg.norm(nn, axis=-1, keepdims=True) + 1e-9)
        L = -0.55 * e + 0.45 * n + 0.7 * f; L /= np.linalg.norm(L)
        sh = np.clip((nn * L).sum(-1), 0, 1)[..., None] if normals is not None else 1.0
        if c.ndim == 2: c = np.repeat(c[..., None], 3, -1)
        c = lin2srgb(srgb2lin(c[..., :3]) * sh * (1.6 if normals is not None else 1.0))
        c[r2 > 1] = 0.02
        ims.append(c)
    os.makedirs(PREV, exist_ok=True)
    save_rgb(os.path.join(PREV, f'{body}{tag}.jpg'), np.concatenate(ims, 1), 88)


def sample_cube(faces, d):
    a = np.abs(d); ax = a.argmax(-1)
    n = faces.shape[1]
    out = np.zeros(d.shape[:-1] + faces.shape[3:], dtype=np.float32)
    for f in range(6):
        ma, ua, va = cm.FACES[f]
        i = f // 2
        m = (ax == i) & ((d[..., i] > 0) == (f % 2 == 0))
        if not m.any(): continue
        den = d @ ma
        den = np.where(m, den, 1.0)
        u = (d @ ua) / den; v = (d @ va) / den
        X = ((u * .5 + .5) * n - .5).astype(np.float32); Y = ((v * .5 + .5) * n - .5).astype(np.float32)
        s = cv2.remap(faces[f].astype(np.float32), X, Y, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        out[m] = s[m]
    return out


def height_arrays(dem, mask, lon0, left, n):
    """Warped, guttered height + mask faces for geometry and gameplay."""
    h = cm.equirect_to_cube(dem, n, lon0, left, ss=2, gutter=GUTTER, warped=True)
    m = cm.equirect_to_cube(mask, n, lon0, left, ss=1, gutter=GUTTER, warped=True)
    return h, m


def normals(dem, radius, n, lon0, left, strength=1.0):
    d2 = cm.polar_prefilter(dem.astype(np.float32))
    return cm.normals_from_height(lambda f, d: cm.sample_equirect(d2, d, lon0, left).astype(np.float64) * strength, n, radius, ss=2)


def dir_grid(h, w, left, lon0):
    lat = 90 - (np.arange(h) + .5) / h * 180
    lon = left + (np.arange(w) + .5) / w * 360
    lo, la = np.meshgrid(lon, lat)
    return cm.lonlat_to_dir(lo, la, lon0)


# ---------------------------------------------------------------- bodies
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'bodies.json')) as fh:
    BODIES = json.load(fh)


def B(body):
    b = BODIES[body]
    return b['radius_km'] * 1000 / SCALE, b.get('lon0', 0.0), b.get('relief', 1.0) / SCALE


def do_earth():
    import h5py
    R, lon0, k = B('earth')
    with h5py.File(os.path.join(SRC, 'earth_topo.nc'), 'r') as f:
        z = np.asarray(f['z'][:], dtype=np.float32)
        if f['lat'][0] < f['lat'][-1]: z = z[::-1]
    z8 = cv2.resize(z, (8192, 4096), interpolation=cv2.INTER_AREA)
    # ---- colour: remove the ocean so land colours reach the shoreline
    col = cv2.imread(os.path.join(SRC, 'earth_color_21k.jpg'))[..., ::-1]
    W = 8192
    col = cv2.resize(col, (W, W // 2), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
    zc = cv2.resize(z, (W, W // 2), interpolation=cv2.INTER_AREA)
    del z; gc.collect()
    blue = (col[..., 2] > col[..., 0] * 1.35) & (col[..., 2] > col[..., 1] * 1.08) & (lum(col) < 0.32)
    water = (zc < 0.0) | (blue & (zc < 40) & (lum(col) < 0.17))
    # Antarctic ice shelves sit on water but are bright: keep them as land
    water &= ~(lum(col) > 0.5)
    land = ~water
    core = cv2.erode(land.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
    lin = srgb2lin(col).astype(np.float32)
    filled = push_pull(lin, core)
    cov = cv2.GaussianBlur(land.astype(np.float32), (0, 0), 0.8)
    # a little more light and saturation than the raw composite: it was made very dark
    g = lum(filled)[..., None]
    filled = np.clip(g + (filled - g) * 1.18, 0, 1) * 1.28
    # red deserts turn pink behind blue air: lean them towards ochre
    dry = smooth(0.10, 0.42, (filled[..., 0] - filled[..., 1]) / (filled.sum(-1) + 1e-4))[..., None]
    filled = filled * (1 + dry * (np.array([0.84, 1.12, 0.80], np.float32) - 1))
    rgba = np.concatenate([filled, cov[..., None]], -1).astype(np.float32)
    n = 2048
    faces = cm.equirect_to_cube(rgba, n, lon0, -180, ss=2)
    rgb = lin2srgb(faces[..., :3])
    out = np.concatenate([rgb, np.clip(faces[..., 3:], 0, 1)], -1)
    save_cube('earth', 'albedo', out, 'webp', 90)
    lo = down_faces(faces, 512)
    ocean = np.array([0.006, 0.020, 0.052], np.float32)
    lo_rgb = lin2srgb(lo[..., :3] * lo[..., 3:] + ocean * (1 - lo[..., 3:]))
    save_cube('earth', 'albedo_lo', lo_rgb, 'jpg', 90)
    del rgba, filled, lin, col; gc.collect()
    # ---- heights
    wet = cv2.resize(water.astype(np.float32), (8192, 4096), interpolation=cv2.INTER_AREA)
    dem = z8.copy()
    dem = np.where(wet > 0.5, np.minimum(dem, -4.0), np.maximum(dem, 6.0))
    # steepen beaches slightly so 1:50 coasts read as coasts
    land_h = np.maximum(dem, 0); sea = np.minimum(dem, 0)
    dem_g = land_h * k + 2.0 * (dem > 0) + sea * k * 0.35 - 1.5 * (dem <= 0)
    relief = np.sqrt(np.maximum(blur_wrap(land_h ** 2, 10) - blur_wrap(land_h, 10) ** 2, 0))
    rug = smooth(60, 420, relief) * smooth(0.0, 0.9, blur_wrap((dem > 0).astype(np.float32), 3))
    h, m = height_arrays(dem_g, rug, lon0, -180, 1024)
    save_height('earth', h, m)
    nrm = normals(np.maximum(dem_g, 0) * 1.0, R, 1024, lon0, -180)
    save_cube('earth', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('earth', out[..., :3], down_faces(nrm, 1024), lon0=lon0, view_lon=(138.6, 10, 280, 85))
    globe_preview('earth', lo_rgb, None, '_lo', lon0=lon0, view_lon=(138.6, 10, 280, 85))
    # ---- clouds and city lights
    cl = lum(load('earth_clouds.jpg')) / 255
    fc = cm.equirect_to_cube(cl, 1024, lon0, -180, ss=2)
    save_cube('earth', 'clouds', fc, 'jpg', 90)
    nt = load('earth_night.jpg') / 255
    nl = np.clip(lum(nt) - 0.055, 0, 1) * 1.35
    nl = np.clip(nl - 0.04 * smooth(-60, -75, np.linspace(90, -90, nl.shape[0]))[:, None], 0, 1)
    fn = cm.equirect_to_cube(nl, 1024, lon0, -180, ss=2)
    save_cube('earth', 'night', fn, 'jpg', 92)


def do_moon():
    R, lon0, k = B('moon')
    c = load('moon_color.tif') / 255
    L = srgb2lin(lum(c))
    # restore the contrast between maria and highlands, keep a hint of real hue
    t = np.clip((L - 0.045) / 0.44, 0, 1.35)
    a = 0.050 + 0.300 * t ** 1.10
    hue = c / (lum(c)[..., None] + 1e-4)
    hue = 1 + (hue - 1) * 1.1
    rgb = np.clip(a[..., None] * hue * np.array([1.02, 1.0, 0.965]), 0, 1).astype(np.float32)
    f = cm.equirect_to_cube(rgb, 1024, lon0, -180, ss=2)
    save_cube('moon', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('moon', 'albedo_lo', lin2srgb(down_faces(f, 512)), 'jpg', 90)
    dem = tifffile.imread(os.path.join(SRC, 'moon_dem.tif')).astype(np.float32) * 0.5 - 10000.0
    dg = dem * k
    rel = np.sqrt(np.maximum(blur_wrap(dem ** 2, 10) - blur_wrap(dem, 10) ** 2, 0))
    hi = cv2.resize(blur_wrap(t.astype(np.float32), 10), (dem.shape[1], dem.shape[0]))
    rug = np.clip(smooth(120, 600, rel) * 0.55 + smooth(0.35, 0.85, hi) * 0.6, 0, 1)
    h, m = height_arrays(dg, rug.astype(np.float32), lon0, -180, 1024)
    save_height('moon', h, m)
    nrm = normals(dg, R, 1024, lon0, -180)
    save_cube('moon', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('moon', lin2srgb(f), nrm, lon0=lon0)


def do_mars():
    R, lon0, k = B('mars')
    c = load('mars_color.tif', 8192) / 255
    valid = lum(c) > 0.004
    c = np.where(valid[..., None], c, push_pull(c, valid))
    L = c[..., 0] * 0.75 + c[..., 1] * 0.25
    white = np.minimum(np.minimum(c[..., 0], c[..., 1]), c[..., 2])
    lat = np.linspace(90, -90, c.shape[0])[:, None]
    ice = smooth(0.50, 0.72, white) * smooth(62, 74, np.abs(lat))
    L = np.clip((L - 0.27) / 0.45, 0, 1.15)
    rgb = ramp(L, [(0, (0.235, 0.165, 0.135)), (0.22, (0.36, 0.235, 0.175)), (0.5, (0.60, 0.375, 0.245)),
                   (0.8, (0.77, 0.52, 0.335)), (1.15, (0.88, 0.67, 0.48))])
    rgb = rgb * (1 - ice[..., None]) + np.array([0.93, 0.92, 0.91], np.float32) * ice[..., None]
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), 1024, lon0, -180, ss=2)
    save_cube('mars', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('mars', 'albedo_lo', lin2srgb(down_faces(f, 512)), 'jpg', 90)
    dem = np.fromfile(os.path.join(SRC, 'mars_dem.img'), dtype='>i2').reshape(2880, 5760).astype(np.float32)
    dg = dem * k
    rel = np.sqrt(np.maximum(blur_wrap(dem ** 2, 8) - blur_wrap(dem, 8) ** 2, 0))
    rug = smooth(90, 620, rel).astype(np.float32)
    h, m = height_arrays(dg, rug, lon0, 0, 1024)
    save_height('mars', h, m)
    nrm = normals(dg, R, 1024, lon0, 0)
    save_cube('mars', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('mars', lin2srgb(f), nrm, lon0=lon0, view_lon=(77, 137, 285, 226))


def do_io():
    R, lon0, k = B('io')
    c = load('io_color.tif', 8192) / 255
    valid = lum(c) > 0.004
    c = np.where(valid[..., None], c, push_pull(c, valid)).astype(np.float32)
    # the merged mosaic is over-saturated green; pull it to Io's sulphur yellow/orange
    L = lum(c)
    lin = srgb2lin(c).astype(np.float32)
    lin = lin * np.array([1.22, 1.0, 0.86], np.float32)
    g = lum(lin)[..., None]
    lin = np.clip(g + (lin - g) * 1.02, 0, 1) * 1.12
    f = cm.equirect_to_cube(lin.astype(np.float32), 1024, lon0, -180, ss=2)
    save_cube('io', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('io', 'albedo_lo', lin2srgb(down_faces(f, 512)), 'jpg', 90)
    Ls = cv2.resize(L, (4096, 2048), interpolation=cv2.INTER_AREA)
    d = dir_grid(2048, 4096, -180, lon0)
    dark = np.clip(blur_wrap(Ls, 60) - blur_wrap(Ls, 2.5), 0, 1)
    pat = smooth(0.10, 0.24, dark)
    mount = smooth(0.18, 0.42, fbm(d, 9, 5, 5, ridged=False)) * (1 - pat)
    ridg = 0.5 + 0.5 * fbm(d, 26, 5, 9, ridged=True)
    dem = 1500 * fbm(d, 3, 4, 2) - 2300 * blur_wrap(pat.astype(np.float32), 2.0) + 9500 * mount * ridg ** 1.4 + 500 * (Ls - blur_wrap(Ls, 30))
    dem = blur_wrap(dem.astype(np.float32), 1.0)
    rug = np.clip(blur_wrap(mount.astype(np.float32), 6) * 1.6, 0, 1)
    h, m = height_arrays(dem * k, rug, lon0, -180, 512)
    save_height('io', h, m)
    nrm = normals(dem * k, R, 1024, lon0, -180)
    save_cube('io', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('io', lin2srgb(f), nrm, lon0=lon0, view_lon=(105, 51, 0, 200))


def do_europa():
    R, lon0, k = B('europa')
    a = load('europa_gray.tif', 8192) / 255
    a = fill_missing(a, a > 0.02)
    # even out mosaic seams (very low frequencies), keep lineae
    low = blur_wrap(a, 260)
    a = np.clip(a - low * 0.55 + low.mean() * 0.55, 0, 1)
    hp = a - blur_wrap(a, 26)
    t = np.clip((a - 0.28) / 0.55, 0, 1)
    rgb = ramp(t, [(0, (0.45, 0.29, 0.21)), (0.20, (0.62, 0.475, 0.385)), (0.42, (0.80, 0.755, 0.71)), (0.68, (0.885, 0.90, 0.915)), (1, (0.95, 0.975, 1.0))])
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), 1024, lon0, 0, ss=2)
    save_cube('europa', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('europa', 'albedo_lo', lin2srgb(down_faces(f, 512)), 'jpg', 90)
    hs = cv2.resize(hp, (4096, 2048), interpolation=cv2.INTER_AREA)
    ts = cv2.resize(t.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    d = dir_grid(2048, 4096, 0, lon0)
    line = np.clip(-hs, 0, 0.2) / 0.2
    dem = 260 * line + 700 * hs + 420 * fbm(d, 5, 5, 3)
    chaos = smooth(0.50, 0.30, blur_wrap(ts, 22))
    dem += chaos * 160 * fbm(d, 60, 4, 8)
    h, m = height_arrays(dem.astype(np.float32) * k, chaos.astype(np.float32), lon0, 0, 512)
    save_height('europa', h, m)
    nrm = normals(dem.astype(np.float32) * k, R, 1024, lon0, 0)
    save_cube('europa', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('europa', lin2srgb(f), nrm, lon0=lon0)


def do_titan():
    R, lon0, k = B('titan')
    a = load('titan_gray.tif') / 255
    a = fill_missing(a, a > 0.01)
    low = blur_wrap(a, 300)
    a = np.clip(a - low * 0.35 + low.mean() * 0.35, 0, 1)
    t = np.clip((a - 0.12) / 0.72, 0, 1)
    rgb = ramp(t, [(0, (0.225, 0.140, 0.085)), (0.35, (0.43, 0.285, 0.165)), (0.65, (0.64, 0.45, 0.265)), (1, (0.82, 0.64, 0.42))])
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), 512, lon0, 0, ss=2)
    save_cube('titan', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('titan', 'albedo_lo', lin2srgb(down_faces(f, 256)), 'jpg', 90)
    ts = blur_wrap(cv2.resize(t.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_CUBIC), 3)
    d = dir_grid(2048, 4096, 0, lon0)
    dem = 900 * (ts - 0.45) + 380 * fbm(d, 14, 6, 4) * smooth(0.3, 0.8, ts) + 250 * fbm(d, 4, 4, 14)
    rug = smooth(0.42, 0.78, blur_wrap(ts, 5))
    h, m = height_arrays(dem.astype(np.float32) * k, rug.astype(np.float32), lon0, 0, 512)
    save_height('titan', h, m)
    nrm = normals(dem.astype(np.float32) * k, R, 512, lon0, 0)
    save_cube('titan', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('titan', lin2srgb(f), nrm, lon0=lon0)


def do_titan_clouds():
    """Methane cirrus: long streaks along the winds, with clear lanes between them."""
    n = 512
    faces = []
    for i in range(6):
        d = cm.face_dirs(i, n)
        q = d * np.array([1.0, 3.4, 1.0])                         # winds blow east-west
        q = q + 0.10 * np.stack([fbm(d, 5, 3, 61), fbm(d, 5, 3, 71), fbm(d, 5, 3, 81)], -1)
        streak = fbm(q, 9, 6, 91, 0.58)
        field = fbm(d * np.array([1.0, 2.0, 1.0]), 3.0, 3, 101)
        faces.append(np.clip(smooth(-0.12, 0.42, streak) * smooth(-0.35, 0.25, field), 0, 1))
    save_cube('titan', 'clouds', np.stack(faces, 0), 'jpg', 92)


def do_venus_clouds():
    """What hangs below the closed ceiling: bands of haze that the winds pull into the chevrons seen in ultraviolet."""
    n = 512
    faces = []
    for i in range(6):
        d = cm.face_dirs(i, n)
        lat = np.arcsin(np.clip(d[..., 1], -1, 1))
        turn = 1.15 * np.abs(lat)                                # the higher the latitude, the further it lags behind
        c, s = np.cos(turn), np.sin(turn)
        q = np.stack([d[..., 0] * c - d[..., 2] * s, d[..., 1] * 4.2, d[..., 0] * s + d[..., 2] * c], -1)
        q = q + 0.08 * np.stack([fbm(d, 5, 3, 161), fbm(d, 5, 3, 171), fbm(d, 5, 3, 181)], -1)
        streak = fbm(q, 7, 6, 191, 0.56)
        field = fbm(d * np.array([1.0, 1.6, 1.0]), 2.2, 3, 201)
        faces.append(np.clip(smooth(-0.22, 0.40, streak) * smooth(-0.55, 0.15, field), 0, 1))
    save_cube('venus', 'clouds', np.stack(faces, 0), 'jpg', 92)


def do_pluto():
    R, lon0, k = B('pluto')
    a = load('pluto_gray.tif', 8192) / 255
    a = fill_missing(a, a > 0.02, grow=9)
    t = np.clip((a - 0.10) / 0.78, 0, 1)
    H, W = a.shape
    lat = np.linspace(90, -90, H)[:, None]
    lon = (np.arange(W) + .5) / W * 360
    rgb = ramp(t, [(0, (0.215, 0.115, 0.080)), (0.22, (0.355, 0.220, 0.150)), (0.48, (0.625, 0.485, 0.370)), (0.72, (0.830, 0.745, 0.635)), (1, (0.975, 0.945, 0.885))])
    # the north polar region is yellower (methane), Sputnik Planitia is cream-white
    pol = smooth(48, 75, lat)
    rgb = rgb * (1 - pol[..., None] * (1 - np.array([1.02, 0.965, 0.80], np.float32)))
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), 1024, lon0, 0, ss=2)
    save_cube('pluto', 'albedo', lin2srgb(f), 'jpg', 93)
    save_cube('pluto', 'albedo_lo', lin2srgb(down_faces(f, 512)), 'jpg', 90)
    raw = tifffile.memmap(os.path.join(SRC, 'pluto_dem.tif'), mode='r')
    s = 5
    dem = np.asarray(raw[::s, ::s]).astype(np.float32)
    v = dem > -30000
    # average the skipped samples as well, to denoise
    acc = np.where(v, dem, 0); cnt = v.astype(np.float32)
    for oy, ox in ((2, 2), (1, 3), (3, 1), (4, 4)):
        x = np.asarray(raw[oy::s, ox::s]).astype(np.float32)[:dem.shape[0], :dem.shape[1]]
        q = np.zeros_like(dem); w = np.zeros_like(cnt)
        ok = x > -30000
        q[:x.shape[0], :x.shape[1]] = np.where(ok, x, 0); w[:x.shape[0], :x.shape[1]] = ok
        acc += q; cnt += w
    dem = np.where(cnt > 0, acc / np.maximum(cnt, 1), 0)
    v = cnt > 0
    dem = fill_missing(dem, v, grow=9, detail_sigma=30)
    ts = cv2.resize(t.astype(np.float32), (dem.shape[1], dem.shape[0]), interpolation=cv2.INTER_AREA)
    rel = np.sqrt(np.maximum(blur_wrap(dem ** 2, 7) - blur_wrap(dem, 7) ** 2, 0))
    rug = smooth(110, 520, rel)
    h, m = height_arrays(dem.astype(np.float32) * k, rug.astype(np.float32), lon0, 0, 1024)
    save_height('pluto', h, m)
    nrm = normals(dem.astype(np.float32) * k, R, 1024, lon0, 0)
    save_cube('pluto', 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview('pluto', lin2srgb(f), nrm, lon0=lon0, view_lon=(178, 120, 240, 0))


def dem_average(name, step, scale=1.0, nodata=-32000, lo=None, hi=None):
    """Reads a huge elevation model in blocks and averages step x step samples. Returns metres and what is known."""
    a = tifffile.memmap(os.path.join(SRC, name), mode='r')
    H, W = a.shape[0] // step, a.shape[1] // step
    out = np.zeros((H, W), np.float32); cnt = np.zeros((H, W), np.float32)
    for y in range(0, H, 64):
        b = np.asarray(a[y * step:min(y + 64, H) * step, :W * step]).astype(np.float32)
        ok = b > nodata
        b = b * scale
        if lo is not None: ok &= (b > lo) & (b < hi)
        b = np.where(ok, b, 0)
        n = b.shape[0] // step
        out[y:y + n] = b.reshape(n, step, W, step).sum((1, 3)); cnt[y:y + n] = ok.reshape(n, step, W, step).sum((1, 3))
    ok = cnt >= step * step * 0.4
    return np.where(ok, out / np.maximum(cnt, 1), 0), ok


def heal(a, valid, grow=9, detail_sigma=30, shift=0.37):
    """fill_missing() without a seam where the map ends and without a step around every patch."""
    p = a.shape[1] // 8
    wrap = lambda x: np.concatenate([x[:, -p:], x, x[:, :p]], 1)
    ok = cv2.erode(wrap(valid).astype(np.uint8), np.ones((grow, grow), np.uint8)) > 0
    b = push_pull(wrap(a), ok)
    for s in (24, 24, 12, 12, 6, 6, 3, 3, 1.5, 1.5):
        b = np.where(ok, b, cv2.GaussianBlur(b, (0, 0), s))
    b, ok = b[:, p:-p], ok[:, p:-p]
    hp = (b - blur_wrap(b, detail_sigma)) * ok
    n = int(a.shape[1] * shift)
    there = np.roll(ok[::-1], n, 1)
    detail = np.where(there, np.roll(hp[::-1], n, 1), np.roll(hp[:, ::-1], n * 2, 1))
    far = cv2.distanceTransform((~wrap(ok)).astype(np.uint8), cv2.DIST_L2, 5)[:, p:-p]
    return (b + detail * np.clip(far / (detail_sigma * 0.8), 0, 1)).astype(np.float32)


def borrow(a, lo, hi, calm=0.4, sigma=30, turns=(0.5, 0.36, 0.64)):
    """Half of a world that was only seen from afar is a blur in its map. Keeps the broad shades there, calmed down, and
    borrows fine detail from the side that is sharp."""
    a = a.astype(np.float32)
    sharp = smooth(lo, hi, blur_wrap(np.abs(a - blur_wrap(a, 2)), 22)).astype(np.float32)
    low = blur_wrap(a, sigma)
    hp = a - low
    mean = float((a * sharp).sum() / sharp.sum())
    detail, w = np.zeros_like(a), np.zeros_like(a)
    for i, t in enumerate(turns):                            # turned around the axis, and every other time upside down
        f = 1 if i % 2 == 0 else -1
        x = np.roll((hp * sharp)[::f], int(a.shape[1] * t), 1); s = np.roll(sharp[::f], int(a.shape[1] * t), 1)
        k = (1 - w) * s
        detail += x * k; w += k
    dull = mean + (low - mean) * calm + detail
    return dull + (a - dull) * sharp, sharp


def around_pole(a, reach, n):
    """The south end of a map (degrees from the pole) as seen from below the pole, without the distortion of the map."""
    y, x = np.mgrid[0:n * 2, 0:n * 2].astype(np.float32)
    u, v = (x + .5) / n - 1, (y + .5) / n - 1
    H, W = a.shape
    px = (np.degrees(np.arctan2(u, v)) % 360) / 360 * W - .5
    py = (180 - np.hypot(u, v) * reach) / 180 * H - .5
    e = np.concatenate([a, a[:, :2]], 1).astype(np.float32)
    return cv2.resize(cv2.remap(e, px, py, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE), (n, n), interpolation=cv2.INTER_AREA)


def back_from_pole(p, reach, h, w):
    r = (180 - (np.arange(h, dtype=np.float32) + .5) / h * 180)[:, None]
    a = np.radians((np.arange(w, dtype=np.float32) + .5) / w * 360)[None]
    n = p.shape[0]
    x = (r / reach * np.sin(a) + 1) / 2 * n - .5; y = (r / reach * np.cos(a) + 1) / 2 * n - .5
    return cv2.remap(p, x.astype(np.float32), y.astype(np.float32), cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)


def unshade(L, azimuth, reg=0.02):
    """Heights from the shading in a picture (linear shape from shading, Pentland 1988): the light comes from the azimuth
    (degrees, 0 = from the right, 90 = from the top). Undoes one derivative in that direction; what lies across it stays unknown and small."""
    h, w = L.shape
    F = np.fft.rfft2(L - L.mean())
    fy = np.fft.fftfreq(h)[:, None]; fx = np.fft.rfftfreq(w)[None]
    a = np.radians(azimuth)
    D = 2j * np.pi * (fx * np.cos(a) - fy * np.sin(a))
    k = np.hypot(fx, fy) + 1e-9
    G = np.conj(-D) / (np.abs(D) ** 2 + (reg * 0.35 + k * 0.30) ** 2)
    return np.fft.irfft2(F * G, (h, w)).astype(np.float32)


def rugged(dem, sigma, lo, hi):
    return smooth(lo, hi, np.sqrt(np.maximum(blur_wrap(dem ** 2, sigma) - blur_wrap(dem, sigma) ** 2, 0))).astype(np.float32)


def solid(body, rgb, left, n, dem, rug, dem_left, hn, view_lon=None, lat=15.0, nn=None, name='albedo'):
    """Everything a world needs that one can land on: colours (sRGB), heights in real metres, ruggedness."""
    R, lon0, k = B(body)
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), n, lon0, left, ss=2)
    save_cube(body, name, lin2srgb(f), 'jpg', 93)
    if name == 'albedo':
        save_cube(body, 'albedo_lo', lin2srgb(down_faces(f, 256)), 'jpg', 90)
    h, m = height_arrays(dem.astype(np.float32) * k, rug.astype(np.float32), lon0, dem_left, hn)
    save_height(body, h, m)
    nrm = normals(dem.astype(np.float32) * k, R, nn or n, lon0, dem_left)
    save_cube(body, 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview(body, lin2srgb(down_faces(f, 512)), down_faces(nrm, 512), lon0=lon0, view_lon=view_lon, lat=lat)


def simple(body, src, left, n, grade, bump=0.0, bump_sigma=8, nodata=None, width=4096, lo=None):
    R, lon0, k = B(body)
    a = load(src, width) / 255
    if nodata is not None:
        a = fill_missing(a, lum(a) > nodata)
    rgb = grade(a)
    f = cm.equirect_to_cube(srgb2lin(rgb).astype(np.float32), n, lon0, left, ss=2)
    save_cube(body, 'albedo', lin2srgb(f), 'jpg', 93)
    nrm = None
    if bump > 0:
        L = lum(a).astype(np.float32)
        dem = (L - blur_wrap(L, bump_sigma)) * bump
        nrm = normals(dem * k, R, n, lon0, left)
        save_cube(body, 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview(body, lin2srgb(f), nrm, lon0=lon0)


def g_ramp(stops, lo=0.0, hi=1.0):
    return lambda a: ramp(np.clip((lum(a) - lo) / (hi - lo), 0, 1), stops)


def tone(mult, sat=1.0, gamma=1.0):
    def fn(a):
        a = np.clip(a[..., :3], 0, 1) ** gamma
        g = lum(a)[..., None]
        return np.clip((g + (a - g) * sat) * np.array(mult, np.float32), 0, 1)
    return fn


def do_mercury():
    c = load('mercury.jpg', 8192) / 255
    L = np.clip((lum(c) - 0.12) / 0.80, 0, 1)
    low = blur_wrap(L, 220)
    L = np.clip((L - low * 0.35 + low.mean() * 0.35 - 0.30) * 1.45 + 0.36, 0, 1)
    # old ground is brownish and dark; what fresh impacts threw out is pale and a little blue
    rgb = ramp(L, [(0, (0.225, 0.195, 0.170)), (0.30, (0.345, 0.308, 0.275)), (0.55, (0.475, 0.440, 0.405)), (0.80, (0.660, 0.650, 0.640)), (1, (0.860, 0.875, 0.890))])
    dem, ok = dem_average('new/mercury_dem.tif', 3, 0.5)
    dem = push_pull(dem, ok)
    solid('mercury', rgb, -180, 1024, dem, rugged(dem, 7, 130, 640), 0, 1024, view_lon=(58, 160, 250, 330))


def do_venus():
    R, lon0, k = B('venus')
    # from outside: the cloud tops
    c = tone((1.0, 0.97, 0.88), 0.75, 0.9)(load('venus_atmo.jpg', 4096) / 255)
    f = cm.equirect_to_cube(srgb2lin(c).astype(np.float32), 512, lon0, -180, ss=2)
    save_cube('venus', 'albedo', lin2srgb(f), 'jpg', 93)
    globe_preview('venus', lin2srgb(f), None, '_clouds', lon0=lon0)
    # below them: what the radar of Magellan saw. Rough ground is bright to it, and so are the frosted summits
    dem, ok = dem_average('new/venus_dem.tif', 1)
    dem = push_pull(dem, ok).astype(np.float32)
    r, seen = dem_average('new/venus_radar.tif', 3, 1.0, 1)
    r = r / 255
    r = np.where(seen, r, push_pull(r, seen))
    t = np.clip((r - blur_wrap(r, 200) * 0.4 + 0.4 * r.mean() - 0.20) / 0.52, 0, 1).astype(np.float32)
    rgb = ramp(t, [(0, (0.205, 0.170, 0.140)), (0.35, (0.335, 0.275, 0.215)), (0.65, (0.500, 0.415, 0.320)), (1, (0.720, 0.640, 0.520))])
    z = cv2.resize(dem, (rgb.shape[1], rgb.shape[0]), interpolation=cv2.INTER_LINEAR)
    frost = smooth(3600, 5200, z)[..., None] * 0.55
    rgb = rgb * (1 - frost) + np.array([0.86, 0.82, 0.72], np.float32) * frost
    small = cv2.resize(r.astype(np.float32), (dem.shape[1], dem.shape[0]), interpolation=cv2.INTER_AREA)
    dem = blur_wrap(dem, 1.2) + 420 * (small - blur_wrap(small, 9))
    solid('venus', rgb, -180, 1024, dem, np.clip(rugged(dem, 6, 90, 620) + 0.5 * smooth(0.45, 0.75, blur_wrap(small, 4)), 0, 1), -180, 1024, view_lon=(303, 195, 0, 95), name='ground')


def gas(body, src, n, grade, relief, wind, seed, hn=512, width=4096):
    """The cloud tops of a giant, as ground like any other: bright zones stand high, dark belts lie low, and where the
    picture is busy the clouds tower. Metres of the game, not of the real world."""
    R, lon0, _ = B(body)
    a = load(src, width) / 255
    f = cm.equirect_to_cube(srgb2lin(grade(a)).astype(np.float32), n, lon0, -180, ss=2)
    save_cube(body, 'albedo', lin2srgb(f), 'jpg', 93)
    L = cv2.resize(lum(a).astype(np.float32), (2048, 1024), interpolation=cv2.INTER_AREA)
    d = dir_grid(1024, 2048, -180, lon0)
    z = d * np.array([1, 5, 1])                              # drawn out along the wind
    near = blur_wrap(L, 2)
    t = near - blur_wrap(near, 90)
    t = np.tanh(t / max(np.quantile(np.abs(t), 0.8), 0.006))
    dem = relief * (t * 0.7 + 0.55 * fbm(z, 3, 4, seed) + 0.35 * fbm(d, 9, 4, seed + 1))
    busy = np.sqrt(blur_wrap((L - blur_wrap(L, 5)) ** 2, 7))
    lo, hi = np.quantile(busy, 0.5), np.quantile(busy, 0.97)
    rug = smooth(lo, hi, busy) * smooth(0.003, 0.012, hi) + wind * smooth(0.0, 0.55, fbm(z, 7, 4, seed + 2))
    rug = 0.22 + 0.78 * np.clip(rug, 0, 1)                  # some storms stand everywhere, or the calm tile would show that it repeats
    h, m = height_arrays(dem.astype(np.float32), rug.astype(np.float32), lon0, -180, hn)
    save_height(body, h, m)
    nrm = normals(dem.astype(np.float32), R, 256, lon0, -180)
    save_cube(body, 'normal', nrm * .5 + .5, 'jpg', 93)
    globe_preview(body, lin2srgb(f), nrm, lon0=lon0)


def do_jupiter():
    gas('jupiter', 'jupiter.jpg', 1024, tone((1.02, 0.99, 0.95), 1.08, 1.05), 700, 0.45, 501)


def do_saturn():
    gas('saturn', 'saturn.jpg', 512, tone((1.0, 0.97, 0.90), 1.0, 1.0), 420, 0.40, 511)
    r = cv2.imread(os.path.join(SRC, 'saturn_ring.png'), cv2.IMREAD_UNCHANGED).astype(np.float32) / 255
    line = r[r.shape[0] // 2 - 8:r.shape[0] // 2 + 8].mean(0)
    line = cv2.resize(line[None], (2048, 1), interpolation=cv2.INTER_AREA)
    os.makedirs(os.path.join(OUT, 'saturn'), exist_ok=True)
    cv2.imwrite(os.path.join(OUT, 'saturn', 'ring.png'), np.clip(np.repeat(line, 8, 0) * 255, 0, 255).astype(np.uint8))


def do_uranus():
    gas('uranus', 'uranus.jpg', 256, tone((1.0, 1.0, 1.0), 0.9, 1.0), 260, 0.30, 521, 256, 2048)


def do_neptune():
    gas('neptune', 'neptune.jpg', 256, tone((0.95, 1.0, 1.05), 0.85, 0.95), 420, 0.45, 531, 256, 2048)


def do_ganymede():
    c = load('ganymede_color.tif', 8192) / 255
    c = fill_missing(c, lum(c) > 0.02)
    low = blur_wrap(lum(c), 420)
    L = np.clip(lum(c) - low * 0.30 + low.mean() * 0.30, 0, 1)
    hue = c / (lum(c)[..., None] + 1e-3)
    hue = 1 + (blur_wrap(hue, 30) - 1) * 0.35                # the mosaic was pieced together: keep only a hint of its hues
    t = np.clip((L - 0.16) / 0.62, 0, 1)
    rgb = np.clip(ramp(t, [(0, (0.235, 0.195, 0.165)), (0.30, (0.400, 0.350, 0.305)), (0.60, (0.640, 0.605, 0.560)), (1, (0.930, 0.930, 0.915))]) * hue, 0, 1)
    ls = cv2.resize(L.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    d = dir_grid(2048, 4096, 0, B('ganymede')[1])
    bright = smooth(0.34, 0.60, blur_wrap(ls, 5))
    # ice stands high, dust collects in the lows
    dem = 2300 * (blur_wrap(ls, 1.2) - blur_wrap(ls, 26)) + 500 * (blur_wrap(ls, 30) - 0.45) + 420 * fbm(d, 4, 5, 21) + 260 * fbm(d, 26, 4, 22)
    rug = np.clip(1.0 - bright, 0, 1)
    solid('ganymede', rgb, 0, 1024, dem, rug, 0, 512, view_lon=(44, 135, 225, 315), lat=35)


def do_callisto():
    a = load('callisto_gray.tif', 8192) / 255
    a = fill_missing(a, a > 0.02)
    low = blur_wrap(a, 300)
    a = np.clip(a - low * 0.45 + low.mean() * 0.45, 0, 1)
    t = np.clip((a - 0.06) / 0.62, 0, 1)
    rgb = ramp(t, [(0, (0.170, 0.140, 0.115)), (0.28, (0.315, 0.268, 0.225)), (0.60, (0.560, 0.510, 0.455)), (1, (0.930, 0.915, 0.885))])
    ls = cv2.resize(a.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    d = dir_grid(2048, 4096, 0, B('callisto')[1])
    # the rings around Valhalla are too worn to show in one picture: scarps, one behind the other
    v = cm.lonlat_to_dir(304.0, 14.7, B('callisto')[1])
    ang = np.degrees(np.arccos(np.clip(d @ v, -1, 1))) + 0.9 * fbm(d, 9, 4, 31)
    ring = (ang % 2.1) / 2.1
    ring = np.where(ring < 0.75, ring / 0.75, (1 - ring) / 0.25) * smooth(6.5, 9.0, ang) * (1 - 0.45 * smooth(16, 32, ang) - 0.55 * smooth(38, 46, ang))
    dem = 2600 * (blur_wrap(ls, 1.2) - blur_wrap(ls, 24)) + 700 * fbm(d, 5, 5, 32) + 420 * fbm(d, 30, 4, 33) + 900 * ring
    rug = np.clip(smooth(0.05, 0.5, fbm(d, 11, 4, 34) + ring * 0.6 + 0.12), 0, 1)
    solid('callisto', rgb, 0, 1024, dem, rug, 0, 512, view_lon=(310, 40, 130, 220), lat=30)


def do_enceladus():
    a = load('enceladus_gray.tif', 8192) / 255
    lat = np.linspace(90, -90, a.shape[0])[:, None].astype(np.float32)
    t = np.clip((a - 0.5) * 1.1 + 0.5, 0, 1)
    rgb = ramp(t, [(0, (0.560, 0.680, 0.775)), (0.38, (0.830, 0.885, 0.925)), (0.60, (0.930, 0.955, 0.970)), (1, (1.0, 1.0, 1.0))])
    # coarse bluish ice lies bare in the cracks of the south
    crack = np.clip(blur_wrap(np.clip(0.46 - a, 0, 1), 2.0) * 9, 0, 1) * smooth(-58, -72, lat)
    rgb = rgb * (1 - crack[..., None] * 0.55) + np.array([0.33, 0.60, 0.72], np.float32) * crack[..., None] * 0.55
    ls = cv2.resize(a.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    lt = np.linspace(90, -90, 2048)[:, None].astype(np.float32)
    # the mosaic shows slopes, not colours, lit from the west; around the pole it is pieced together and dark simply means deep
    side = unshade(ls, 180.0)
    side = (side - blur_wrap(side, 40)) * 15 * np.cos(np.radians(lt))
    south = around_pole(a, 50.0, 2048)                       # 0.05 degrees a pixel
    south = (cv2.GaussianBlur(south, (0, 0), 3.2) - cv2.GaussianBlur(south, (0, 0), 34)) * 1900
    pole = back_from_pole(south, 50.0, 2048, 4096)
    w = smooth(-48, -62, lt)
    d = dir_grid(2048, 4096, 0, B('enceladus')[1])
    dem = np.clip(side, -1500, 1500) * (1 - w) + pole * w + 380 * fbm(d, 4, 5, 41)
    solid('enceladus', rgb, 0, 1024, dem, np.clip(rugged(dem, 6, 90, 420), 0, 1), 0, 512, view_lon=(330, 158, 60, 240), lat=-35)


def do_triton():
    c = load('triton_color.tif', 8192) / 255
    c = fill_missing(c, lum(c) > 0.03, detail_sigma=30)
    L = lum(c)
    lat = np.linspace(90, -90, L.shape[0])[:, None].astype(np.float32)
    low = blur_wrap(L, 340)
    L = np.clip(L - low * 0.25 + low.mean() * 0.25, 0, 1)
    t = np.clip((L - 0.24) / 0.56, 0, 1)
    south = smooth(6, -22, lat + 7 * np.sin(np.linspace(0, 8 * np.pi, L.shape[1]))[None])
    # pink ice of nitrogen and methane in the south, greyish older ground in the north
    cap = ramp(t, [(0, (0.300, 0.250, 0.235)), (0.35, (0.660, 0.560, 0.510)), (0.70, (0.890, 0.805, 0.755)), (1, (0.985, 0.955, 0.925))])
    old = ramp(t, [(0, (0.330, 0.310, 0.295)), (0.45, (0.560, 0.560, 0.550)), (1, (0.860, 0.880, 0.875))])
    rgb = old * (1 - south[..., None]) + cap * south[..., None]
    ls = cv2.resize(L.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    ss = cv2.resize(south.astype(np.float32), (4096, 2048), interpolation=cv2.INTER_AREA)
    d = dir_grid(2048, 4096, -180, B('triton')[1])
    dem = 900 * (blur_wrap(ls, 1.4) - blur_wrap(ls, 22)) + 200 * fbm(d, 5, 5, 51) + 130 * ss
    solid('triton', rgb, -180, 1024, dem, np.clip(ss, 0, 1), -180, 512, view_lon=(0, 40, 280, 160), lat=-20)


def do_charon():
    a = load('charon_gray.tif', 8192) / 255
    a, sharp = borrow(heal(a, a > 0.03, grow=13), 0.0035, 0.0085)
    low = blur_wrap(a, 300)
    a = np.clip(a - low * 0.25 + low.mean() * 0.25, 0, 1)
    rgb = ramp(np.clip((a - 0.12) / 0.62, 0, 1), [(0, (0.215, 0.200, 0.195)), (0.40, (0.420, 0.408, 0.400)), (0.75, (0.640, 0.632, 0.622)), (1, (0.850, 0.850, 0.850))])
    lat = np.linspace(90, -90, a.shape[0])[:, None].astype(np.float32)
    red = smooth(52, 78, lat)[..., None]                     # what leaks out of Pluto's air freezes onto the pole and turns red
    rgb = rgb * (1 - red * (1 - np.array([0.82, 0.58, 0.48], np.float32)))
    dem, ok = dem_average('new/charon_dem.tif', 3, 1.0, -32000, -9500, 5200)
    dem = heal(dem, ok, grow=11)
    ls = cv2.resize(a.astype(np.float32), (dem.shape[1], dem.shape[0]), interpolation=cv2.INTER_AREA)
    dem = blur_wrap(dem.astype(np.float32), 0.8) + 700 * (ls - blur_wrap(ls, 8))
    solid('charon', rgb, -180, 1024, dem, rugged(dem, 8, 190, 900), -180, 1024, view_lon=(294, 0, 90, 180), nn=512)


if __name__ == '__main__':
    for b in sys.argv[4:]:
        print('==', b, flush=True)
        globals()['do_' + b]()
        gc.collect()
