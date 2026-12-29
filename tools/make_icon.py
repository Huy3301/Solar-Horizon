#!/usr/bin/env python3
"""Draws the launcher icon: the Horizon climbing over a lit limb. Writes assets/ui/app/*.png"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'ui', 'app')
S = 4                    # supersampling
N = 432 * S


def back():
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) / N
    c = np.zeros((N, N, 3), np.float32)
    top, low = np.array([0.012, 0.020, 0.050]), np.array([0.030, 0.085, 0.190])
    c += top + (low - top) * np.clip(y, 0, 1)[..., None] ** 1.4
    rng = np.random.default_rng(4)
    for _ in range(70):
        sx, sy, b = rng.random(), rng.random() * 0.66, rng.random() ** 3
        d = (x - sx) ** 2 + (y - sy) ** 2
        c += (np.exp(-d * (9e4 - 5e4 * b)) * (0.25 + 0.75 * b))[..., None] * np.array([0.8, 0.9, 1.0])
    # the planet
    r = np.hypot(x - 0.5, y - 1.60)
    R = 0.90
    d = r - R
    a = np.clip(1.0 - np.abs(x - 0.5) * 1.25, 0, 1)
    c += (np.exp(-np.maximum(d, 0) * 16) * a ** 1.3 * (d > 0))[..., None] * np.array([0.10, 0.42, 0.95]) * 0.95
    c += (np.exp(-np.maximum(d, 0) * 60) * a ** 2 * (d > 0))[..., None] * np.array([0.55, 0.85, 1.0]) * 0.9
    ground = np.array([0.010, 0.035, 0.085]) + (np.exp(d * 22) * a ** 2)[..., None] * np.array([0.10, 0.36, 0.70])
    m = np.clip(-d * N / 2 + 0.5, 0, 1)[..., None]
    c = c * (1 - m) + ground * m
    # first light, right on the edge
    sd = np.hypot((x - 0.5) * 0.62, y - 0.700)
    c += np.exp(-sd * 15)[..., None] * np.array([1.0, 0.46, 0.10]) * 1.15
    c += np.exp(-np.hypot(x - 0.5, (y - 0.700) * 1.0) * 60)[..., None] * np.array([1.0, 0.90, 0.70]) * 1.3
    c += (np.exp(-np.abs(d) * 95) * np.exp(-np.abs(x - 0.5) * 6.5))[..., None] * np.array([1.0, 0.72, 0.42]) * 1.0
    c = 1 - np.exp(-c * 1.35)
    return Image.fromarray((np.clip(c, 0, 1) ** (1 / 1.18) * 255).astype(np.uint8), 'RGB')


def mirror(p):
    return p + [(1 - a, b) for a, b in reversed(p)]


def shape(img, pts, col):
    ImageDraw.Draw(img).polygon([(a * N, b * N) for a, b in pts], fill=col)


BODY = mirror([(0.500, 0.235), (0.482, 0.262), (0.468, 0.315), (0.460, 0.390), (0.456, 0.480), (0.458, 0.560), (0.470, 0.590)])
WING = mirror([(0.462, 0.395), (0.400, 0.470), (0.312, 0.560), (0.300, 0.596), (0.318, 0.604), (0.392, 0.578), (0.458, 0.572)])
FIN = [(0.312, 0.560), (0.300, 0.596), (0.318, 0.604), (0.352, 0.592), (0.352, 0.522)]
POD = [(0.408, 0.452), (0.398, 0.480), (0.396, 0.560), (0.402, 0.606), (0.440, 0.606), (0.446, 0.560), (0.444, 0.480), (0.434, 0.452)]
GLASS = mirror([(0.500, 0.278), (0.487, 0.300), (0.480, 0.345), (0.484, 0.372)])
STRIPE = mirror([(0.4585, 0.420), (0.4570, 0.446), (0.4570, 0.446)])


def flip(p):
    return [(1 - a, b) for a, b in p]


def front():
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    # exhaust
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) / N
    a = np.zeros((N, N), np.float32)
    for cx in (0.421, 0.579):
        t = np.clip((y - 0.600) / 0.115, 0, 1)
        w = 0.0165 * (1 - t) ** 0.6 + 0.0005
        a = np.maximum(a, np.clip(1 - np.abs(x - cx) / w, 0, 1) ** 0.7 * (1 - t) * (y > 0.598))
    e = np.zeros((N, N, 4), np.uint8)
    e[..., 0], e[..., 1], e[..., 2] = 255, 244, 224
    e[..., 3] = (a * 255).astype(np.uint8)
    im = Image.alpha_composite(im, Image.fromarray(e, 'RGBA'))
    white, shade, dark, orange, cyan = (244, 247, 252, 255), (196, 206, 222, 255), (34, 44, 66, 255), (255, 128, 28, 255), (70, 190, 255, 255)
    shape(im, WING, shade)
    for f in (FIN, flip(FIN)):
        shape(im, f, orange)
    for p in (POD, flip(POD)):
        shape(im, p, white)
        q = [(a, max(b, 0.585)) for a, b in p]
        shape(im, q, dark)
    shape(im, BODY, white)
    shape(im, [(a, b) for a, b in BODY if a >= 0.5] + [(0.5, 0.59)], (224, 231, 242, 255))
    shape(im, STRIPE, orange)
    shape(im, GLASS, dark)
    shape(im, [(0.497, 0.288), (0.489, 0.304), (0.485, 0.345), (0.492, 0.345)], cyan)
    sh = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    al = im.split()[3].filter(ImageFilter.GaussianBlur(9 * S))
    sh.putalpha(al.point(lambda v: int(v * 0.45)))
    return Image.alpha_composite(sh, im)


def mono():
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    w = (255, 255, 255, 255)
    for p in (WING, POD, flip(POD), BODY):
        shape(im, p, w)
    shape(im, GLASS, (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.arc([(0.5 - 0.62) * N, 0.655 * N, (0.5 + 0.62) * N, (0.655 + 1.24) * N], 244, 296, fill=w, width=int(0.022 * N))
    return im


os.makedirs(OUT, exist_ok=True)
b, f, m = back(), front(), mono()
small = lambda i, n: i.resize((n, n), Image.LANCZOS)
small(b, 432).save(OUT + '/icon_bg.png')
small(f, 432).save(OUT + '/icon_fg.png')
small(m, 432).save(OUT + '/icon_mono.png')
full = Image.alpha_composite(b.convert('RGBA'), f)
c = int(N * 0.16)
full = full.crop((c, c, N - c, N - c))
small(full, 512).convert('RGB').save(OUT + '/icon.png')
small(full, 192).convert('RGB').save(OUT + '/icon_192.png')
