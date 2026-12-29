#!/usr/bin/env python3
"""Tileable noise textures for clouds and effects.  noise.py <out_dir>
cloud.png  : R billows (Perlin-Worley), G fine erosion (Worley), B streaks, A smooth low-frequency noise
patch.webp : where stones lie together. The same mixture of R and A that sorts the minerals on the ground
             (shaders/terrain_rock.gdshader), stretched so that every value is equally common"""
import sys, os
import numpy as np
from PIL import Image

rng = np.random.default_rng(2048)


def perlin(n, cells, seed):
    r = np.random.default_rng(seed)
    a = r.uniform(0, 2 * np.pi, (cells, cells))
    gx, gy = np.cos(a), np.sin(a)
    t = np.arange(n) * cells / n
    i = np.floor(t).astype(int); f = t - i
    w = f * f * f * (f * (f * 6 - 15) + 10)
    X, Y = np.meshgrid(f, f); IX, IY = np.meshgrid(i, i); WX, WY = np.meshgrid(w, w)
    def g(dx, dy):
        ix, iy = (IX + dx) % cells, (IY + dy) % cells
        return gx[iy, ix] * (X - dx) + gy[iy, ix] * (Y - dy)
    return (g(0, 0) * (1 - WX) + g(1, 0) * WX) * (1 - WY) + (g(0, 1) * (1 - WX) + g(1, 1) * WX) * WY


def worley(n, cells, seed):
    r = np.random.default_rng(seed)
    px, py = r.random((cells, cells)), r.random((cells, cells))
    t = np.arange(n) * cells / n
    X, Y = np.meshgrid(t, t)
    IX, IY = np.floor(X).astype(int), np.floor(Y).astype(int)
    d = np.full((n, n), 9.0)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx, cy = IX + dx, IY + dy
            qx = cx + px[cy % cells, cx % cells] - X
            qy = cy + py[cy % cells, cx % cells] - Y
            d = np.minimum(d, qx * qx + qy * qy)
    return np.clip(1 - np.sqrt(d), 0, 1)


def fbm(f, n, cells, octaves, seed, gain=0.5):
    s = 0; a = 1; t = 0
    for o in range(octaves):
        s = s + a * f(n, cells * 2 ** o, seed + o); t += a; a *= gain
    return s / t


def norm(x, lo=0.5, hi=99.5):
    a, b = np.percentile(x, [lo, hi])
    return np.clip((x - a) / (b - a), 0, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    n = 512
    p = norm(fbm(perlin, n, 4, 6, 10))
    w = norm(fbm(worley, n, 5, 4, 50))
    billow = norm(np.clip((p - (w - 1)) / (1 - (w - 1)), 0, 1) * 0.55 + w * 0.6)
    fine = norm(fbm(worley, n, 14, 4, 90, 0.6))
    s = norm(fbm(perlin, n, 3, 5, 130, 0.6))
    # streaks: smear noise along x
    F = np.fft.fft2(fbm(perlin, n, 16, 4, 170, 0.7))
    fy = np.fft.fftfreq(n)[:, None]; fx = np.fft.fftfreq(n)[None, :]
    st = np.real(np.fft.ifft2(F * np.exp(-(fx * 26) ** 2)))
    st = norm(st)
    im = np.stack([billow, fine, st, s], -1)
    Image.fromarray((im * 255 + 0.5).astype(np.uint8), 'RGBA').save(os.path.join(out, 'cloud.png'))
    print('cloud.png', im.reshape(-1, 4).mean(0))
    patches(out)


def patches(out):
    """Made from the picture itself, so that it always goes with it."""
    a = np.asarray(Image.open(os.path.join(out, 'cloud.png'))).astype(float)
    v = a[..., 3] * .6 + a[..., 0] * .4
    v = v.reshape(256, 2, 256, 2).mean((1, 3))
    rank = np.empty(v.size); rank[np.argsort(v.ravel(), kind='stable')] = np.arange(v.size) / (v.size - 1)
    Image.fromarray((rank.reshape(v.shape) * 255 + .5).astype(np.uint8), 'L').convert('RGB').save(os.path.join(out, 'patch.webp'), lossless=True)


if len(sys.argv) > 2 and sys.argv[2] == 'patches':
    patches(sys.argv[1])
    sys.exit()


main(sys.argv[1])
