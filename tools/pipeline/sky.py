"""Real night sky: Milky Way cubemap (NASA Deep Star Maps 2020) + Yale Bright Star Catalogue.

usage: python -I sky.py <source_dir> <out_dir>

Game inertial frame: +X = vernal equinox, +Y = north ecliptic pole, Z = -(ecliptic y).
"""
import sys, os, gzip
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import cv2
import cubemap as cm

EPS = np.radians(23.4392911)


def game_to_equatorial(d):
    xe, ye, ze = d[..., 0], -d[..., 2], d[..., 1]
    return np.stack([xe, np.cos(EPS) * ye - np.sin(EPS) * ze, np.sin(EPS) * ye + np.cos(EPS) * ze], -1)


def equatorial_to_game(q):
    x, y, z = q[..., 0], q[..., 1], q[..., 2]
    ye = np.cos(EPS) * y + np.sin(EPS) * z
    ze = -np.sin(EPS) * y + np.cos(EPS) * z
    return np.stack([x, ze, -ye], -1)


def sphere_blur(im, sigma):
    """Gaussian blur of an equirectangular map, equally wide everywhere on the sphere, poles included."""
    h, w = im.shape[:2]
    pad = int(sigma * 4) + 1
    over = np.roll(im, w // 2, 1)                      # across the pole lies the opposite meridian
    ext = np.concatenate([over[:pad][::-1], im, over[-pad:][::-1]])
    ext = cv2.GaussianBlur(ext, (1, 2 * pad + 1), sigmaX=1e-6, sigmaY=sigma)[pad:-pad]
    lat = (0.5 - (np.arange(h) + 0.5) / h) * np.pi
    wide = np.minimum(sigma / np.cos(lat), w / 4)[:, None]
    f = np.fft.rfftfreq(w)[None, :]
    k = np.exp(-2.0 * (np.pi * f * wide) ** 2)[..., None]
    return np.fft.irfft(np.fft.rfft(ext, axis=1) * k, n=w, axis=1).astype(np.float32)


def main():
    src, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    import OpenEXR
    ch = OpenEXR.File(os.path.join(src, 'milkyway.exr')).channels()
    im = ch['RGB'].pixels if 'RGB' in ch else (ch['RGBA'].pixels[..., :3] if 'RGBA' in ch else np.stack([ch[c].pixels for c in 'RGB'], -1))
    im = np.ascontiguousarray(im).astype(np.float32)
    h, w = im.shape[:2]
    print('milkyway', im.shape, 'mean', im.mean((0, 1)), 'p99', np.percentile(im, 99), 'max', im.max())
    # the source is star counts: smooth away the grain, keep the dust lanes
    if w > 4096:
        im = cv2.resize(im, (4096, 2048), interpolation=cv2.INTER_AREA); h, w = im.shape[:2]
    fine, soft, soft2 = sphere_blur(im, 2.0), sphere_blur(im, 6.0), sphere_blur(im, 12.0)
    sig = np.clip((fine.sum(-1, keepdims=True) / (soft.sum(-1, keepdims=True) + 1e-9) - 1) * 4, -1, 1) ** 2
    lit = np.clip((soft2.sum(-1, keepdims=True) / np.percentile(soft2.sum(-1), 97) - 0.12) * 3.0, 0, 1)
    im = np.ascontiguousarray((soft + (fine - soft) * (0.35 + 0.65 * sig)) * lit + soft2 * (1 - lit)).astype(np.float32)
    n = 640
    faces = []
    for f in range(6):
        d = cm.face_dirs(f, n, ss=2)
        q = game_to_equatorial(d)
        ra = np.arctan2(q[..., 1], q[..., 0]); dec = np.arcsin(np.clip(q[..., 2], -1, 1))
        x = np.mod(0.5 - ra / (2 * np.pi), 1.0) * w - 0.5
        y = (0.5 - dec / np.pi) * h - 0.5
        ext = np.concatenate([im[:, -4:], im, im[:, :4]], 1)
        s = cv2.remap(ext, (x + 4).astype(np.float32), y.astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        faces.append(cm.box_down(s, 2))
    faces = np.stack(faces)
    lum = faces @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    ref = np.percentile(lum, 99.5)
    base = np.percentile(lum, 30)
    faces = faces * np.clip((lum - base * 0.9) / (lum + 1e-9), 0.04, 1)[..., None]
    lum = faces @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    # compress the dynamic range, lift colour a little: a photographic Milky Way
    t = lum / ref
    c = np.clip(t, 0, 4) ** 0.92 * 0.50
    col = faces / (lum[..., None] + 1e-9)
    col = 1 + (np.clip(col, 0, 3) - 1) * 1.35
    v = np.clip(c[..., None] * col, 0, 1)
    v = np.where(v <= 0.0031308, v * 12.92, 1.055 * np.maximum(v, 1e-9) ** (1 / 2.4) - 0.055)
    sheet = np.clip(np.round(cm.sheet_3x2(v) * 255), 0, 255).astype(np.uint8)
    cv2.imwrite(os.path.join(out, 'milkyway.jpg'), sheet[..., ::-1], [cv2.IMWRITE_JPEG_QUALITY, 92])
    cv2.imwrite('/root/toolchain/work/prev/milkyway.jpg', cv2.resize(sheet[..., ::-1], (1536, 1024)))

    rows = []
    with gzip.open(os.path.join(src, 'bsc5.dat.gz'), 'rt', encoding='latin-1') as fh:
        for ln in fh:
            try:
                ra = (float(ln[75:77]) + float(ln[77:79]) / 60 + float(ln[79:83]) / 3600) * 15
                de = float(ln[84:86]) + float(ln[86:88]) / 60 + float(ln[88:90]) / 3600
                if ln[83] == '-': de = -de
                mag = float(ln[102:107])
            except ValueError:
                continue
            try: bv = float(ln[109:114])
            except ValueError: bv = 0.4
            rows.append((ra, de, mag, bv, int(ln[0:4]), ln[4:14].strip()))
    rows.sort(key=lambda r: r[2])
    rows = [r for r in rows if r[2] < 6.6]
    a = np.array([r[:4] for r in rows])
    ra, de = np.radians(a[:, 0]), np.radians(a[:, 1])
    g = equatorial_to_game(np.stack([np.cos(de) * np.cos(ra), np.cos(de) * np.sin(ra), np.sin(de)], -1))
    rec = np.concatenate([g, a[:, 2:3], a[:, 3:4]], 1).astype('<f4')
    rec.tofile(os.path.join(out, 'stars.bin'))
    print('stars', len(rows), 'brightest', [(r[5], r[2]) for r in rows[:6]])


main()
