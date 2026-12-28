#!/usr/bin/env python3
"""Procedural frost for the ice worlds: wind-carved crests, polished hollows, a skin of crystals.
Same layout as materials.py. usage: frost.py <out_dir> [preview.png]"""
import sys
import cv2
import numpy as np

N = 1024
rng = np.random.default_rng(7)
fx = np.fft.fftfreq(N, 1 / N)[None, :]
fy = np.fft.fftfreq(N, 1 / N)[:, None]


def noise(shape):
    """Tiling noise with the given spectrum (function of cycles per tile)."""
    f = np.fft.fft2(rng.standard_normal((N, N))) * shape(fx, fy)
    f[0, 0] = 0
    x = np.fft.ifft2(f).real
    return x / x.std()


def fbm(lo, hi, slope, ax=1.0, ay=1.0, tilt=0.0):
    def s(u, v):
        a = (u * np.cos(tilt) + v * np.sin(tilt)) * ax
        b = (-u * np.sin(tilt) + v * np.cos(tilt)) * ay
        r = np.maximum(np.hypot(a, b), 1e-3)
        return r ** slope * np.exp(-(lo / r) ** 4) * np.exp(-(r / hi) ** 2)
    return noise(s)


def sm(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


warp = fbm(2, 14, -1.2) * 9.0
big = fbm(2, 22, -1.6, 1.9, 0.85, 0.25)                       # drifts, long along the wind
sas = fbm(4, 34, -1.5, 1.9, 0.75, 0.30)
yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
tile = lambda a, dx, dy: cv2.remap(np.tile(a, (3, 3)).astype(np.float32), xx + N + dx.astype(np.float32), yy + N + dy.astype(np.float32), cv2.INTER_LINEAR)
sas = tile(sas, warp, warp.T)
crest = 1.0 - np.abs(np.tanh(sas * 0.9))                      # sharp little ridges
crest = cv2.GaussianBlur(np.tile(crest ** 1.5, (3, 3)).astype(np.float32), (0, 0), 2.2)[N:2 * N, N:2 * N]
fine = fbm(60, 420, -0.4)
grain = fbm(200, 512, 0.2)
h = 0.46 * big + 0.62 * crest + 0.035 * fine + 0.012 * grain
h = (h - h.min()) / (h.max() - h.min())
hollow = 1.0 - sm(np.quantile(h, .10), np.quantile(h, .42), h)
ice = hollow * sm(-0.3, 0.9, fbm(2, 9, -1.0) + 0.25 * fine)    # hollows blown clean to glassy ice
bub = sm(1.9, 2.6, fbm(70, 260, 0.0)) * ice                    # trapped bubbles
g = 2.3
hx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * N / 2 / 2.2 / 9 * g * (1 - 0.6 * ice)
hy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * N / 2 / 2.2 / 9 * g * (1 - 0.6 * ice)
nz = 1 / np.sqrt(1 + hx * hx + hy * hy)
nx, ny = -hx * nz, hy * nz                                     # OpenGL convention, like the scans
low = cv2.GaussianBlur(np.tile(h, (3, 3)).astype(np.float32), (0, 0), 14)[N:2 * N, N:2 * N]
ao = np.clip(1.0 - np.clip(low - h, 0, 1) * 2.6, 0.55, 1.0)
val = 1.0 + 0.10 * (crest - 0.5) + 0.03 * np.tanh(fine) + 0.02 * grain
col = np.stack([val * k for k in (1.0, 1.0, 1.0)], -1)
col = col * (1 - ice[..., None] * np.array([0.34, 0.22, 0.12])) * (1 + bub[..., None] * 0.35)
col = col / col.mean((0, 1), keepdims=True) * 0.22
rough = np.clip(0.80 - 0.10 * crest - 0.52 * ice + 0.06 * np.tanh(grain) + 0.25 * bub, 0.12, 1.0)
srgb = lambda x: np.where(x <= 0.0031308, x * 12.92, 1.055 * np.clip(x, 1e-6, 1) ** (1 / 2.4) - 0.055)
c = np.dstack([srgb(col), h]); n = np.dstack([nx * .5 + .5, ny * .5 + .5, rough, ao])
for s, a in (('c', c), ('n', n)):
    cv2.imwrite('%s/frost_%s.webp' % (sys.argv[1], s), np.clip(np.round(a * 255), 0, 255).astype(np.uint8)[..., [2, 1, 0, 3]], [cv2.IMWRITE_WEBP_QUALITY, 92])
if len(sys.argv) > 2:
    L = np.array([.55, .45, .7]); L /= np.linalg.norm(L)
    sh = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)[..., None] * col / .22 * .62 * ao[..., None]
    im = np.clip(np.tile(sh, (1, 2, 1)), 0, 1) ** (1 / 2.2) * 255
    cv2.imwrite(sys.argv[2], cv2.resize(im.astype(np.uint8)[..., ::-1], None, fx=.6, fy=.6, interpolation=cv2.INTER_AREA))
