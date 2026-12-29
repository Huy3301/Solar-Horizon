#!/usr/bin/env python3
"""Draws the few soft shapes the interface is made of: a glass disc, a plain disc, a glow, a shade, a veil and a scrim.

usage: python make_shapes.py        writes assets/ui/shapes/*.png
"""
import os
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'ui', 'shapes')
N = 256                 # pixels
R = 100.0               # of the disc in it: touch_layer.gd knows this number as Look.DISC
K = 4                   # finer than that while drawing


def grid(n=N, k=K):
    a = (np.arange(n * k) + 0.5) / k - n / 2
    return np.meshgrid(a, a)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def down(a, k=K):
    h, w = a.shape[:2]
    return a.reshape(h // k, k, w // k, k, -1).mean((1, 3))


def save(name, rgb, alpha):
    """Colours are averaged by weight, so that no dark seam appears round a bright shape."""
    pre = down(rgb * alpha[..., None])
    a = down(alpha[..., None])
    c = np.where(a > 1e-4, pre / np.maximum(a, 1e-4), rgb.reshape(-1, 3).mean(0))
    im = np.concatenate([c, a], -1)
    Image.fromarray((np.clip(im, 0, 1) * 255 + 0.5).astype(np.uint8), 'RGBA').save(os.path.join(OUT, name + '.png'), optimize=True)


def over(c1, a1, c0, a0):
    a = a1 + a0 * (1 - a1)
    c = (c1 * a1[..., None] + c0 * (a0 * (1 - a1))[..., None]) / np.maximum(a, 1e-5)[..., None]
    return c, a


def glass():
    x, y = grid()
    r = np.hypot(x, y)
    inside = np.clip((R - r) * K / 2 + 0.5, 0, 1)
    v = (y / R + 1) / 2                                       # 0 at the top, 1 at the bottom
    body = np.stack([np.full_like(x, c) for c in (0.030, 0.045, 0.075)], -1)
    a = inside * (0.36 + 0.10 * v)
    # light comes from above: a hair of it on the rim, a breath of it on the upper half
    rim = np.exp(-((R - 1.6 - r) / 1.5) ** 2) * (0.10 + 0.30 * smooth(0.55, -1.0, y / R))
    sheen = inside * 0.055 * smooth(0.25, -1.0, y / R)
    white = np.ones(x.shape + (3,))
    c, a = over(white, np.clip(rim + sheen, 0, 1), body, a)
    shadow = 0.22 * np.exp(-np.maximum(np.hypot(x, y - 5) - R + 6, 0) ** 2 / (2 * 9.0 ** 2)) * (1 - inside)
    c, a = over(c, a, np.zeros_like(body), shadow)
    save('glass', c, a)


def disc():
    x, y = grid()
    r = np.hypot(x, y)
    inside = np.clip((R - r) * K / 2 + 0.5, 0, 1)
    v = (y / R + 1) / 2
    save('disc', np.repeat((1.0 - 0.10 * v)[..., None], 3, -1), inside)


def halo():
    x, y = grid()
    d = np.hypot(x, y) - R
    a = np.where(d > 0, np.exp(-d / 9.0), np.exp(d / 5.0)) * 0.9 * smooth(28, 14, d)
    save('halo', np.ones(x.shape + (3,)), a)


def shade():
    x, y = grid(128)
    r = np.hypot(x, y) / 64
    save('shade', np.zeros(x.shape + (3,)), (1 - smooth(0.0, 1.0, r)) ** 1.3)


def veil():
    """For behind words. Drawn out in nine pieces: even under the words, whatever their size, with the same soft rim all round."""
    x, y = grid(256)
    r = np.minimum(np.hypot(x, y) / 128, 1)
    save('veil', np.zeros(x.shape + (3,)), np.exp(-3.6 * r * r) * (1 - r ** 6))


def scrim():
    """Dark at the top, nothing at the bottom, and no line where it ends."""
    n = 128
    t = (np.arange(n) + 0.5) / n
    a = (1 - smooth(0, 1, t)) ** 1.5
    im = np.zeros((n, 8, 4))
    im[..., 3] = a[:, None]
    Image.fromarray((im * 255 + 0.5).astype(np.uint8), 'RGBA').save(os.path.join(OUT, 'scrim.png'))


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    glass(); disc(); halo(); shade(); veil(); scrim()
