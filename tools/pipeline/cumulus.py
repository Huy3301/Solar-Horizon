#!/usr/bin/env python3
"""Bakes cumulus clouds for Earth's sky.

Each cloud is grown like a cauliflower (spheres on spheres on spheres), eroded with noise, turned to
three viewing angles and lit from six sides by summing density through the volume. The game mixes the
six light maps by the direction of the sun, so one sprite works at noon, at dusk and against the light.

Output: assets/sky/cumulus_a.png  R light from the right, G from above, B from the viewer, A opacity
        assets/sky/cumulus_b.png  R light from the left,  G from below, B from behind
        4 clouds across, 5 views down: from straight below, below, level, above and straight above
usage: cumulus.py [scale] [preview.png] [cloud 0..3]   (scale 0.5 for a quick look; with a cloud number only
that one is redone and dropped into the existing sheets)
"""
import os, sys, time
import cv2
import numpy as np
from numba import njit, prange

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'sky')
K = float(sys.argv[1]) if len(sys.argv) > 1 else 1.0
W, H, D = int(512 * K), int(320 * K), int(320 * K)
VIEWS = (-88.0, -42.0, 0.0, 42.0, 88.0)


@njit(parallel=True, cache=True)
def splat(f, sph):
    """Signed distance to a union of spheres, in cloud units (width = 2)."""
    nz, ny, nx = f.shape
    s = 2.0 / nx
    for k in prange(nz):
        z = (k + .5 - nz / 2) * s
        for q in range(sph.shape[0]):
            cx, cy, cz, r = sph[q]
            R = r + 0.10
            if abs(z - cz) > R:
                continue
            y0 = max(int((cy - R) / s + ny / 2), 0); y1 = min(int((cy + R) / s + ny / 2) + 2, ny)
            x0 = max(int((cx - R) / s + nx / 2), 0); x1 = min(int((cx + R) / s + nx / 2) + 2, nx)
            for j in range(y0, y1):
                y = (j + .5 - ny / 2) * s
                for i in range(x0, x1):
                    x = (i + .5 - nx / 2) * s
                    d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2 + (z - cz) ** 2) - r
                    if d < f[k, j, i]:
                        f[k, j, i] = d


@njit(parallel=True, cache=True)
def worley(n, cells, seed):
    np.random.seed(seed)
    p = np.random.random((cells, cells, cells, 3))
    out = np.empty((n, n, n), np.float32)
    c = n / cells
    for k in prange(n):
        for j in range(n):
            for i in range(n):
                x, y, z = i / c, j / c, k / c
                ix, iy, iz = int(x), int(y), int(z)
                m = 9.0
                for a in range(-1, 2):
                    for b in range(-1, 2):
                        for e in range(-1, 2):
                            q = p[(iz + a) % cells, (iy + b) % cells, (ix + e) % cells]
                            d = (ix + e + q[0] - x) ** 2 + (iy + b + q[1] - y) ** 2 + (iz + a + q[2] - z) ** 2
                            if d < m:
                                m = d
                out[k, j, i] = np.sqrt(m)
    return out


@njit(parallel=True, cache=True)
def sample(v, x0, dx, dy, dz, shape, fill):
    """Trilinear lookup of a volume along a rotated grid."""
    nz, ny, nx = shape
    a, b, c = v.shape
    out = np.empty((nz, ny, nx), np.float32)
    for k in prange(nz):
        for j in range(ny):
            for i in range(nx):
                x = x0[0] + dx[0] * i + dy[0] * j + dz[0] * k
                y = x0[1] + dx[1] * i + dy[1] * j + dz[1] * k
                z = x0[2] + dx[2] * i + dy[2] * j + dz[2] * k
                if x < 0 or y < 0 or z < 0 or x >= c - 1 or y >= b - 1 or z >= a - 1:
                    out[k, j, i] = fill
                    continue
                ix, iy, iz = int(x), int(y), int(z)
                fx, fy, fz = x - ix, y - iy, z - iz
                p = (v[iz, iy, ix] * (1 - fx) + v[iz, iy, ix + 1] * fx) * (1 - fy) + (v[iz, iy + 1, ix] * (1 - fx) + v[iz, iy + 1, ix + 1] * fx) * fy
                q = (v[iz + 1, iy, ix] * (1 - fx) + v[iz + 1, iy, ix + 1] * fx) * (1 - fy) + (v[iz + 1, iy + 1, ix] * (1 - fx) + v[iz + 1, iy + 1, ix + 1] * fx) * fy
                out[k, j, i] = p * (1 - fz) + q * fz
    return out


@njit(parallel=True, cache=True)
def erode(f, w1, w2, amp1, amp2, soft):
    nz, ny, nx = f.shape
    n = w1.shape[0]
    out = np.empty(f.shape, np.float32)
    g = n / nx * 2.0
    for k in prange(nz):
        for j in range(ny):
            h = j / ny
            for i in range(nx):
                d = f[k, j, i]
                if d > 0.09:
                    out[k, j, i] = 0
                    continue
                a = w1[int(k * g) % n, int(j * g) % n, int(i * g) % n]
                b = w2[int(k * g * 1.7) % n, int(j * g * 1.7) % n, int(i * g * 1.7) % n]
                d += (a - 0.42) * amp1 + (b - 0.42) * amp2
                w = soft * (2.2 - 1.6 * h)                      # ragged and thin below, crisp on top
                v = min(max(-d / w, 0.0), 1.0)
                out[k, j, i] = v * v * (3 - 2 * v)
    return out


@njit(parallel=True, cache=True)
def light(rho, sigma, axis, forward):
    """Light reaching every voxel from one side: direct plus two rounds of softer, deeper scattering."""
    nz, ny, nx = rho.shape
    out = np.empty(rho.shape, np.float32)
    if axis == 0:
        na, nb, nl = nz, ny, nx
    elif axis == 1:
        na, nb, nl = nz, nx, ny
    else:
        na, nb, nl = ny, nx, nz
    for a in prange(na):
        for b in range(nb):
            t = 0.0
            for q in range(nl):
                l = nl - 1 - q if forward else q
                if axis == 0:
                    r = rho[a, b, l]
                elif axis == 1:
                    r = rho[a, l, b]
                else:
                    r = rho[l, a, b]
                t += r * sigma * 0.5
                v = 0.62 * np.exp(-t) + 0.26 * np.exp(-0.28 * t) + 0.12 * np.exp(-0.07 * t)
                t += r * sigma * 0.5
                if axis == 0:
                    out[a, b, l] = v
                elif axis == 1:
                    out[a, l, b] = v
                else:
                    out[l, a, b] = v
    return out


@njit(parallel=True, cache=True)
def view(rho, L, sigma):
    """Front to back along z; the viewer sits at high z."""
    nz, ny, nx = rho.shape
    m = L.shape[0]
    img = np.zeros((ny, nx, m + 1), np.float32)
    for j in prange(ny):
        for i in range(nx):
            T = 1.0
            for k in range(nz - 1, -1, -1):
                r = rho[k, j, i]
                if r > 0.002:
                    al = 1 - np.exp(-r * sigma)
                    for c in range(m):
                        img[j, i, c] += T * al * L[c, k, j, i]
                    T *= 1 - al
                    if T < 0.002:
                        break
            img[j, i, m] = 1 - T
    return img


def grow(seed, wide, tall):
    """Spheres: a row of big ones on a flat base, smaller ones bubbling out of their upper sides."""
    g = np.random.default_rng(seed)
    base = -0.30
    big = []
    n = g.integers(5, 8)
    for i in range(n):
        x = (i / (n - 1) * 2 - 1) * wide * g.uniform(.86, 1.06)
        r = (0.155 + 0.115 * (1 - (x / wide) ** 2) * g.uniform(.6, 1.25)) * (0.75 + 0.35 * tall)
        big.append((x, base + r * g.uniform(.55, .95) + tall * 0.10 * (1 - abs(x) / wide) * g.random(), g.uniform(-.24, .24), r))
    for i in range(3):
        x = g.uniform(-.45, .45) * wide
        big.append((x, base + 0.20 + tall * g.uniform(.10, .26), g.uniform(-.12, .12), g.uniform(.13, .19)))
    out = list(big)
    lvl = big
    for depth, (count, lo, hi) in enumerate(((13, .34, .58), (9, .34, .56), (5, .36, .55))):
        nxt = []
        for (x, y, z, r) in lvl:
            for _ in range(count):
                d = g.normal(size=3)
                d[1] = abs(d[1]) * 0.9 - 0.25
                d /= np.linalg.norm(d)
                q = r * g.uniform(lo, hi)
                k = r - q * g.uniform(.15, .45)
                nxt.append((x + d[0] * k, y + d[1] * k, z + d[2] * k, q))
        out += nxt
        lvl = nxt
    s = np.array(out)
    return s[s[:, 1] + s[:, 3] > base], base


def main():
    n = 128
    w1, w2 = worley(n, 9, 3), worley(n, 17, 4)
    A = np.zeros((H * 5, W * 4, 4), np.float32)
    B = np.zeros((H * 5, W * 4, 3), np.float32)
    only = int(sys.argv[3]) if len(sys.argv) > 3 else -1
    sig = 24.0 * 2.0 / W * 3.2
    for c, (seed, wide, tall) in enumerate(((11, .74, .85), (23, .78, .45), (37, .62, 1.25), (58, .76, .22))):
        if only >= 0 and c != only:
            continue
        t0 = time.time()
        s, base = grow(seed, wide, tall)
        f = np.full((D, H, W), 9.0, np.float32)
        splat(f, s)
        # flat, slightly ragged underside
        y = (np.arange(H) + .5 - H / 2) * 2.0 / W
        x = (np.arange(W) + .5 - W / 2) * 2.0 / W
        wob = base + 0.012 * np.sin(x * 23) + 0.010 * np.sin(x * 41 + 2)
        f = np.maximum(f, (wob[None, None, :] - y[None, :, None]).astype(np.float32) * 0.8)
        rho = erode(f, w1, w2, 0.055, 0.026, 0.045)
        cy = H * (0.5 + (base + 0.19) * W / 2.0 / H)              # turn around the middle of the cloud
        for v, e in enumerate(VIEWS):
            a = np.radians(e)
            # axes of the view (right, up, towards the viewer) in cloud space
            up = np.array([0, np.cos(a), -np.sin(a)]); to = np.array([0, np.sin(a), np.cos(a)]); rt = np.array([1.0, 0, 0])
            mid = np.array([W / 2, cy, D / 2])
            lift = 0.0
            o = mid - rt * W / 2 - up * (H * 0.5 + lift) - to * D / 2
            q = sample(rho, o, rt, up, to, (D, H, W), 0.0)
            L = np.stack([light(q, sig, 0, True), light(q, sig, 1, True), light(q, sig, 2, True), light(q, sig, 0, False), light(q, sig, 1, False), light(q, sig, 2, False)])
            for i in range(6):                                    # scattering blurs light inside the cloud
                for k in range(D):
                    L[i, k] = 0.45 * L[i, k] + 0.55 * cv2.GaussianBlur(L[i, k], (0, 0), 5.0 * K)
            im = view(q, L, sig)[::-1]
            al = im[..., 6]
            col = im[..., :6] / np.maximum(al, 1e-3)[..., None]
            m = al < 0.004                                        # bleed colour into the empty part
            for i in range(6):
                num = cv2.GaussianBlur(np.where(m, 0, col[..., i]), (0, 0), 9 * K); den = cv2.GaussianBlur((~m).astype(np.float32), (0, 0), 9 * K)
                col[..., i] = np.where(m, num / np.maximum(den, 1e-3), col[..., i])
            edge = np.minimum.reduce([np.arange(W)[None, :].repeat(H, 0), (W - 1 - np.arange(W))[None, :].repeat(H, 0), np.arange(H)[:, None].repeat(W, 1), (H - 1 - np.arange(H))[:, None].repeat(W, 1)])
            al = al * np.clip((edge - 2) / (10.0 * K), 0, 1)
            ys, xs = slice(v * H, (v + 1) * H), slice(c * W, (c + 1) * W)
            A[ys, xs, :3] = col[..., :3]; A[ys, xs, 3] = al
            B[ys, xs] = col[..., 3:6]
        print('cloud %d  %d spheres  %.1f s' % (c, len(s), time.time() - t0), flush=True)
    enc = lambda x: np.clip(np.sqrt(np.clip(x, 0, 1)) * 255 + .5, 0, 255).astype(np.uint8)       # gamma 2
    a = np.dstack([enc(A[..., :3]), np.clip(A[..., 3] * 255 + .5, 0, 255).astype(np.uint8)])
    a = a[..., [2, 1, 0, 3]]; b = enc(B)[..., ::-1]
    if only >= 0:
        import fcntl
        with open(OUT + '/.lock', 'w') as lk:                     # several clouds may be baking at once
            fcntl.flock(lk, fcntl.LOCK_EX)
            for f, new in (('/cumulus_a.png', a), ('/cumulus_b.png', b)):
                old = cv2.imread(OUT + f, cv2.IMREAD_UNCHANGED)
                if old is None or old.shape != new.shape:
                    old = np.zeros_like(new)
                old[:, only * W:(only + 1) * W] = new[:, only * W:(only + 1) * W]
                cv2.imwrite(OUT + f, old)
    else:
        cv2.imwrite(OUT + '/cumulus_a.png', a); cv2.imwrite(OUT + '/cumulus_b.png', b)
    if len(sys.argv) > 2:                                         # preview: sun from the upper right, a bit behind
        l = np.array([.45, .75, .30]); l /= np.linalg.norm(l); w = l * l
        lit = A[..., 0] * w[0] + A[..., 1] * w[1] + A[..., 2] * w[2]
        sky = np.array([.16, .30, .55]); amb = 0.45 * A[..., 1] + 0.55 * B[..., 1] * .5
        rgb = lit[..., None] * np.array([1.0, .95, .86]) * 1.05 + amb[..., None] * np.array([.30, .38, .52])
        im = rgb * A[..., 3:4] + sky * (1 - A[..., 3:4])
        cv2.imwrite(sys.argv[2], (np.clip(im, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)[..., ::-1])


main()
