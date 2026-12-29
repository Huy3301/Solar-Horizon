"""Simulated, seamlessly tiling terrain patches ("detail tiles").

Real DEMs stop at roughly 200 m per sample in game scale. These tiles add everything
smaller: valleys carved by a stream-power erosion solver, impact crater populations,
wind-blown dunes, ice ridges, lava lobes, convection cells...

usage: python tiles.py <out_dir> <preview_dir> [name...]

For each tile: <name>.hgt (zlib half-float heights) and <name>.png
  R,G = root of the slope along u,v ; B = albedo variation ; A = cavity / ambient occlusion
"""
import sys, os, json, zlib
import numpy as np
import cv2
from numba import njit
from scipy import ndimage as ndi

rng = np.random.default_rng


# ------------------------------------------------------------------ periodic noise
def pnoise(n, cells, seed, kind='gauss'):
    """Smooth periodic noise, unit variance, ~cells features across the tile."""
    r = rng(seed).standard_normal((n, n))
    F = np.fft.rfft2(r)
    ky = np.fft.fftfreq(n)[:, None] * n
    kx = np.fft.rfftfreq(n)[None] * n
    k = np.hypot(kx, ky)
    F *= np.exp(-0.5 * ((k - cells) / (cells * 0.35)) ** 2) if kind == 'band' else np.exp(-0.5 * (k / cells) ** 2)
    F[0, 0] = 0
    a = np.fft.irfft2(F, (n, n))
    return a / a.std()


def pfbm(n, cells, octaves, seed, beta=2.0):
    """Periodic 1/f noise: band-limited sum with amplitude ~ frequency^-(beta/2)."""
    r = rng(seed).standard_normal((n, n))
    F = np.fft.rfft2(r)
    ky = np.fft.fftfreq(n)[:, None] * n
    kx = np.fft.rfftfreq(n)[None] * n
    k = np.hypot(kx, ky)
    k[0, 0] = 1
    amp = k ** (-(beta + 1) / 2.0)
    amp *= 1 / (1 + np.exp(-(k - cells * 0.7) * 4 / cells))
    amp *= 1 / (1 + (k / (cells * 2 ** octaves)) ** 6)
    F *= amp
    F[0, 0] = 0
    a = np.fft.irfft2(F, (n, n))
    return a / a.std()


def pblur(a, s):
    return ndi.gaussian_filter(a, s, mode='wrap')


def pwarp(a, dx, dy):
    n = a.shape[0]
    y, x = np.mgrid[0:n, 0:n].astype(np.float64)
    return ndi.map_coordinates(a, [y + dy, x + dx], order=3, mode='grid-wrap')


def upsample(a, k):
    n = a.shape[0]
    F = np.fft.rfft2(a)
    m = n * k
    G = np.zeros((m, m // 2 + 1), complex)
    h = n // 2
    G[:h, :h] = F[:h, :h]; G[-h:, :h] = F[-h:, :h]
    return np.fft.irfft2(G, (m, m)) * k * k


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ river erosion (stream power law)
@njit(cache=True)
def fastscape(h, base, uplift, K, m, dt, dx, steps, layers, lay_amp, slope_max):
    """Implicit stream-power erosion (Braun & Willett 2013) on a periodic grid."""
    n = h.shape[0]
    N = n * n
    rec = np.empty(N, np.int32)
    dist = np.empty(N, np.float64)
    area = np.empty(N, np.float64)
    ndon = np.empty(N + 1, np.int32)
    don = np.empty(N, np.int32)
    order = np.empty(N, np.int32)
    H = h.ravel().copy(); Bm = base.ravel(); U = uplift.ravel(); Kf = K.ravel()
    ox = np.array([1, 1, 0, -1, -1, -1, 0, 1]); oy = np.array([0, 1, 1, 1, 0, -1, -1, -1])
    od = np.array([1, 1.41421356, 1, 1.41421356, 1, 1.41421356, 1, 1.41421356]) * dx
    for it in range(steps):
        for i in range(N):
            if not Bm[i]:
                H[i] += U[i] * dt
        for i in range(N):
            y = i // n; x = i - y * n
            best = 0.0; r = i; dd = 1.0
            if not Bm[i]:
                for k in range(8):
                    j = ((y + oy[k]) % n) * n + (x + ox[k]) % n
                    s = (H[i] - H[j]) / od[k]
                    if s > best:
                        best = s; r = j; dd = od[k]
            rec[i] = r; dist[i] = dd
        ndon[:] = 0
        for i in range(N):
            if rec[i] != i:
                ndon[rec[i] + 1] += 1
        for i in range(N):
            ndon[i + 1] += ndon[i]
        fill = ndon[:-1].copy()
        for i in range(N):
            if rec[i] != i:
                don[fill[rec[i]]] = i; fill[rec[i]] += 1
        c = 0
        for i in range(N):
            if rec[i] == i:
                order[c] = i; c += 1
        q = 0
        while q < c:
            i = order[q]; q += 1
            for k in range(ndon[i], ndon[i + 1]):
                order[c] = don[k]; c += 1
        area[:] = dx * dx
        for q in range(c - 1, -1, -1):
            i = order[q]
            if rec[i] != i:
                area[rec[i]] += area[i]
        for q in range(c):
            i = order[q]; r = rec[i]
            if r == i:
                continue
            kk = Kf[i]
            if lay_amp > 0:
                z = H[i] / layers
                f = z - np.floor(z)
                kk = kk * (lay_amp if f > 0.55 else 1.0)
            F = kk * dt * area[i] ** m / dist[i]
            H[i] = (H[i] + F * H[r]) / (1 + F)
            # hillslopes fail beyond the angle of repose
            lim = H[r] + slope_max * dist[i]
            if H[i] > lim:
                H[i] = lim
    return H.reshape(n, n), area.reshape(n, n)


def eroded(n, dx, seed, relief, plains=0.25, steps=260, cells=2.2, m=0.45, layers=0.0, lay_amp=0.0, slope_max=0.9, kvar=0.5, diff=0.6):
    """Mountains rising between low plains, carved by rivers. n is the solver resolution."""
    lo = pfbm(n, cells, 4, seed)
    base = lo < np.quantile(lo, plains)
    up = smooth(np.quantile(lo, plains), np.quantile(lo, 0.97), lo) ** 0.8 * 0.9 + 0.1
    h = np.maximum(lo - lo[base].max(), 0) * 0.2 + rng(seed + 1).random((n, n)) * 0.5
    K = np.exp(pfbm(n, 6, 5, seed + 2) * kvar)
    H, A = fastscape(h.astype(np.float64), base, (up * 1.0).astype(np.float64), K.astype(np.float64) * 0.012, m, 1.0, dx, steps, layers, lay_amp, slope_max)
    H = pblur(H, diff)
    H = H * (relief / np.quantile(H, 0.995)) if layers == 0 else H
    return H, A


# ------------------------------------------------------------------ craters
@njit(cache=True)
def stamp_craters(h, alb, cx, cy, rad, fresh, ray, dx):
    n = h.shape[0]
    for c in range(cx.shape[0]):
        R = rad[c]; f = fresh[c]
        ext = 2.6 + 3.4 * ray[c]
        r = int(np.ceil(R * ext / dx)) + 1
        r = min(r, n // 2 - 1)
        depth = R * 2 * (0.045 + 0.150 * f)
        rim = R * 2 * (0.010 + 0.032 * f)
        # local reference level so the bowl is cut relative to its surroundings
        ref = 0.0; cnt = 0
        for a in range(16):
            ang = a * 0.392699
            x = int(cx[c] + np.cos(ang) * R / dx) % n; y = int(cy[c] + np.sin(ang) * R / dx) % n
            ref += h[y, x]; cnt += 1
        ref /= cnt
        ph = c * 1.7
        for j in range(-r, r + 1):
            for i in range(-r, r + 1):
                X = (i - (cx[c] - np.floor(cx[c]))) * dx; Y = (j - (cy[c] - np.floor(cy[c]))) * dx
                d = np.sqrt(X * X + Y * Y)
                a = np.arctan2(Y, X)
                wob = 1 + 0.035 * np.sin(3 * a + ph) + 0.025 * np.sin(5 * a + 2.1 * ph) + 0.015 * np.sin(9 * a + ph * 3)
                t = d / (R * wob)
                if t > ext:
                    continue
                y = (int(np.floor(cy[c])) + j) % n; x = (int(np.floor(cx[c])) + i) % n
                if t < 1:
                    # bowl: parabola with a softened floor, joined to the rim
                    p = t * t
                    bowl = -depth * (1 - p) * (1 - 0.18 * p) + rim * p * t
                    if R > 60 and f > 0.45:       # bigger ones slump into flat floors with a small peak
                        fl = -depth * 0.62
                        if bowl < fl:
                            bowl = fl + (bowl - fl) * 0.15
                        bowl += depth * 0.22 * np.exp(-(t / 0.13) ** 2)
                    k = 1 - 0.75 * p * p
                    h[y, x] = h[y, x] * (1 - k) + (ref + (h[y, x] - ref) * 0.15) * k + bowl
                    alb[y, x] = alb[y, x] * (1 - 0.5 * f * (1 - p)) + 0.35 * f * f * (0.4 + 0.6 * p)
                else:
                    e = rim * t ** -3.2
                    fade = min(1.0, (2.6 - t) / 0.8) if t > 1.8 else 1.0
                    if fade > 0:
                        h[y, x] += e * fade
                    if f > 0.55:
                        streak = 0.5 + 0.5 * np.sin(a * 11 + ph + 2 * np.sin(a * 4 + ph)) * np.sin(a * 17 + 3 * ph)
                        g = f * f * (np.exp(-(t - 1) * 1.6) * 0.55 + ray[c] * streak * np.exp(-(t - 1) * 0.75) * 0.6)
                        alb[y, x] += g
    return h, alb


def craters(n, dx, seed, count, rmin, rmax, b=1.9, soften=0.0, base=None, fresh_pow=2.2):
    g = rng(seed)
    h = np.zeros((n, n)) if base is None else base.copy()
    alb = np.zeros((n, n))
    u = g.random(count)
    rad = (rmin ** -b + u * (rmax ** -b - rmin ** -b)) ** (-1 / b)
    rad = np.sort(rad)[::-1]
    # mostly big-to-small, with shuffling so some big ones overprint small ones
    key = np.arange(count) + g.normal(0, count * 0.10, count)
    rad = rad[np.argsort(key)]
    fresh = g.random(count) ** fresh_pow
    ray = np.where(fresh > 0.85, g.random(count), 0.0)
    cx, cy = g.random(count) * n, g.random(count) * n
    k = 6 if soften > 0 else 1
    for i in range(k):   # diffusion between generations: old craters end up smooth
        s = slice(i * count // k, (i + 1) * count // k)
        h, alb = stamp_craters(h, alb, cx[s], cy[s], rad[s], fresh[s], ray[s], dx)
        if soften > 0 and i < k - 1:
            h = pblur(h, soften); alb = pblur(alb, soften) * 0.8
    return h, alb


# ------------------------------------------------------------------ dunes (Werner's sand slab automaton)
@njit(cache=True)
def werner(n, sand0, hop, p_sand, p_bare, iters, seed):
    np.random.seed(seed)
    z = np.empty((n, n), np.int32)
    for y in range(n):
        for x in range(n):
            z[y, x] = sand0 + np.random.randint(0, 3)
    shadow_t = 0.2679 * 3.0
    for it in range(iters):
        for _ in range(n * n):
            y = np.random.randint(0, n); x = np.random.randint(0, n)
            if z[y, x] <= 0:
                continue
            sh = False
            for k in range(1, 24):
                if z[y, (x - k) % n] - z[y, x] > shadow_t * k:
                    sh = True; break
            if sh:
                continue
            z[y, x] -= 1
            # avalanche into the hole
            cy = y; cx = x
            while True:
                moved = False
                for (oy, ox) in ((0, -1), (0, 1), (1, 0), (-1, 0)):
                    yy = (cy + oy) % n; xx = (cx + ox) % n
                    if z[yy, xx] - z[cy, cx] > 2:
                        z[yy, xx] -= 1; z[cy, cx] += 1; cy = yy; cx = xx; moved = True
                        break
                if not moved:
                    break
            tx = x
            while True:
                tx = (tx + hop) % n
                sh = False
                for k in range(1, 24):
                    if z[y, (tx - k) % n] - z[y, tx] > shadow_t * k:
                        sh = True; break
                if sh or np.random.random() < (p_sand if z[y, tx] > 0 else p_bare):
                    break
            z[y, tx] += 1
            cy = y; cx = tx
            while True:
                moved = False
                for (oy, ox) in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                    yy = (cy + oy) % n; xx = (cx + ox) % n
                    if z[cy, cx] - z[yy, xx] > 2:
                        z[cy, cx] -= 1; z[yy, xx] += 1; cy = yy; cx = xx; moved = True
                        break
                if not moved:
                    break
    return z


# ------------------------------------------------------------------ helpers for line/cell patterns
def torus_lines(n, p, q, phase, warp):
    """Signed distance (0..1 tile units) to a straight line that closes on itself on the torus."""
    y, x = np.mgrid[0:n, 0:n] / n
    L = np.hypot(p, q)
    v = (q * x - p * y) + phase + warp * L
    return (v - np.round(v)) / L


def voronoi(n, count, seed, jitterless=False):
    """Periodic Voronoi: returns F1, F2 (tile units) and cell id."""
    g = rng(seed)
    pts = g.random((count, 2))
    for _ in range(3):  # relax towards even cells
        t = np.concatenate([pts + o for o in [(i, j) for i in (-1, 0, 1) for j in (-1, 0, 1)]])
        from scipy.spatial import cKDTree
        tr = cKDTree(t)
        s = g.random((count * 60, 2))
        idx = tr.query(s)[1]
        off = t[idx] - pts[idx % count]
        acc = np.zeros((count, 2)); c = np.zeros(count)
        np.add.at(acc, idx % count, s - off); np.add.at(c, idx % count, 1)
        pts = np.where(c[:, None] > 0, acc / np.maximum(c, 1)[:, None], pts) % 1.0
    voronoi.pts = pts
    t = np.concatenate([pts + o for o in [(i, j) for i in (-1, 0, 1) for j in (-1, 0, 1)]])
    tr = cKDTree(t)
    y, x = np.mgrid[0:n, 0:n] / n
    d, i = tr.query(np.stack([x.ravel(), y.ravel()], -1), k=2, workers=-1)
    pa, pb = t[i[:, 0]], t[i[:, 1]]
    P = np.stack([x.ravel(), y.ravel()], -1)
    mid = (pa + pb) / 2; nrm = pb - pa; nrm /= np.linalg.norm(nrm, axis=1, keepdims=True) + 1e-12
    edge = ((mid - P) * nrm).sum(1)
    return d[:, 0].reshape(n, n), edge.reshape(n, n), (i[:, 0] % count).reshape(n, n)


# ------------------------------------------------------------------ the tiles
def t_alpine():
    n, size = 1024, 4096.0
    H, A = eroded(512, size / 512, 11, 235.0, plains=0.20, steps=300, cells=1.9, slope_max=0.80, diff=0.9)
    H = upsample(H, 2)
    rough = pfbm(n, 40, 5, 12, beta=1.7)
    H += rough * (0.7 + 1.5 * smooth(20, 160, H))
    ridg = 1 - np.abs(pfbm(n, 24, 5, 13, beta=1.9)) * 1.2
    H += ridg * 3.6 * smooth(40, 200, H)
    alb = -0.10 * np.log1p(upsample(np.log1p(A), 2) * 0 + 1) + pfbm(n, 10, 6, 14) * 0.12
    return H, alb, size


def t_hills():
    n, size = 1024, 4096.0
    H, A = eroded(512, size / 512, 23, 95.0, plains=0.18, steps=240, cells=2.6, slope_max=0.42, diff=2.4, kvar=0.35)
    H = upsample(H, 2)
    H += pfbm(n, 30, 4, 24, beta=2.2) * 0.5 + pfbm(n, 4, 3, 25) * 6.0
    alb = pfbm(n, 8, 6, 26) * 0.16
    return H, alb, size


def t_mesa():
    n, size = 1024, 4096.0
    m = 512
    lo = pfbm(m, 2.4, 4, 31)
    base = lo < np.quantile(lo, 0.30)
    up = smooth(np.quantile(lo, 0.30), np.quantile(lo, 0.62), lo)
    K = np.exp(pfbm(m, 7, 5, 32) * 0.45) * 0.010
    h = up * 40 + rng(33).random((m, m))
    H, A = fastscape(h, base, up * 1.0, K, 0.42, 1.0, size / m, 220, 26.0, 0.12, 2.2)
    H = H * (230.0 / np.quantile(H, 0.99))
    H = upsample(H, 2)
    H += pfbm(n, 26, 5, 34, beta=1.9) * 1.6
    # strata: cliffs on hard beds, talus on soft ones
    lay = 23.0
    z = (H + pfbm(n, 3, 3, 35) * 3.0) / lay
    f = z - np.floor(z)
    st = np.where(f < 0.62, f * 0.55 / 0.62, 0.55 + (f - 0.62) * 0.45 / 0.38)
    st = np.floor(z) + (0.30 * f + 0.70 * smooth(0.30, 0.80, f))
    T = st * lay
    k = smooth(12, 40, H)
    H = H * (1 - k) + T * k
    H = pblur(H, 0.6)
    H += pfbm(n, 90, 3, 36, beta=1.4) * 0.45
    alb = 0.17 * np.sin(H / lay * 2 * np.pi * 1.0) * k + 0.10 * np.sin(H / 7.1) * k + pfbm(n, 9, 5, 37) * 0.08
    return H, alb, size


def t_crater_high():
    n, size = 1024, 4096.0
    dx = size / n
    base = pfbm(n, 2, 4, 41, beta=2.4) * 24
    H, alb = craters(n, dx, 42, 5200, 9.0, 520.0, b=1.75, soften=0.8, base=base)
    H = pblur(H, 0.5) + pfbm(n, 60, 4, 43, beta=1.8) * 0.45
    return H, alb * 0.8 + pfbm(n, 6, 6, 44) * 0.10, size


def t_crater_mare():
    n, size = 1024, 4096.0
    dx = size / n
    y, x = np.mgrid[0:n, 0:n] / n
    # wrinkle ridges cross the lava plain
    d = torus_lines(n, 1, 2, 0.3, pnoise(n, 3, 50) * 0.03 + pnoise(n, 9, 51) * 0.006)
    ridge = np.exp(-(d / 0.012) ** 2) * 14 + np.exp(-(d / 0.045) ** 2) * 9
    base = pfbm(n, 2, 3, 52, beta=2.6) * 6 + ridge * (0.6 + 0.4 * pnoise(n, 4, 53).clip(-1, 1))
    H, alb = craters(n, dx, 54, 2300, 7.0, 190.0, b=2.1, soften=0.6, base=base, fresh_pow=1.7)
    H += pfbm(n, 60, 4, 55, beta=1.8) * 0.3
    return H, alb * 0.9 + pfbm(n, 6, 6, 56) * 0.10, size


def t_dunes():
    n, size = 1024, 2048.0
    z = werner(512, 9, 5, 0.6, 0.35, 420, 7).astype(np.float64)
    # the automaton works in whole slabs: smooth away the steps, then re-sharpen the crests
    z = pblur(z, 2.3)
    z = z + (z - pblur(z, 5.0)) * 0.55
    H = upsample(z, 2)
    H = (H - np.quantile(H, 0.02)) * 1.05
    y, x = np.mgrid[0:n, 0:n].astype(np.float64)
    H = pwarp(H, pnoise(n, 3, 64) * 18, pnoise(n, 3, 65) * 18)
    H += pfbm(n, 5, 4, 62) * 0.8
    alb = pfbm(n, 7, 5, 63) * 0.07 + (H - H.mean()) / H.std() * 0.05
    return H, alb, size


def t_lava():
    n, size = 1024, 4096.0
    H = pfbm(n, 2, 4, 71, beta=2.6) * 9
    alb = np.zeros((n, n))
    g = rng(72)
    for i in range(26):
        blob = pnoise(n, 1.6 + g.random() * 2.2, 300 + i) + pfbm(n, 9, 4, 340 + i, beta=2.8) * 0.13
        th = 0.75 + g.random() * 0.9
        thick = 3 + g.random() * 10
        e = smooth(th - 0.035, th + 0.035, blob)
        lev = np.exp(-((blob - th - 0.05) / 0.06) ** 2)
        H = H * (1 - 0.35 * e) + 0.35 * pblur(H, 10) * e + thick * e + lev * thick * 0.25
        alb = alb * (1 - e) + e * (g.random() * 0.9 - 0.45)
    H += np.abs(pfbm(n, 40, 4, 73, beta=1.9)) * 0.8
    d = torus_lines(n, 1, -1, 0.1, pnoise(n, 4, 74) * 0.04)
    H -= 26 * np.exp(-(d / 0.010) ** 2) * smooth(-0.3, 0.8, pnoise(n, 3, 75))
    return H, alb * 0.45 + pfbm(n, 10, 5, 76) * 0.06, size


def t_ridges():
    n, size = 1024, 4096.0
    g = rng(81)
    H = pfbm(n, 3, 4, 82, beta=2.5) * 5
    alb = np.zeros((n, n))
    fam = [(1, 0), (0, 1), (1, 1), (1, -1), (2, 1), (1, 2), (2, -1), (1, -2), (3, 1), (3, -2), (1, 3), (2, 3), (3, 2), (1, -3)]
    for i in range(54):
        p, q = fam[g.integers(len(fam))]
        w = pnoise(n, 1.5 + g.random() * 3, 500 + i) * (0.006 + 0.03 * g.random()) + pnoise(n, 12, 700 + i) * 0.0008
        d = np.abs(torus_lines(n, p, q, g.random(), w)) * size
        big = g.random()
        if big > 0.82:             # wide band with fine parallel grooves
            W = 90 + 160 * g.random()
            e = smooth(W, W * 0.86, d)
            H = H * (1 - 0.85 * e) + e * (4 + 2.6 * np.cos(d * 2 * np.pi / (16 + 14 * g.random())))
            alb = alb * (1 - e) + e * (-0.25 + 0.5 * g.random())
        else:                      # classic double ridge
            W = 9 + 34 * g.random() ** 2
            hgt = W * (0.34 + 0.2 * g.random())
            prof = np.exp(-((d - W) / (W * 0.52)) ** 2) - 0.45 * np.exp(-(d / (W * 0.42)) ** 2)
            cut = np.exp(-(d / (W * 1.9)) ** 4)
            H = H * (1 - 0.85 * cut) + pblur(H, 12) * 0.85 * cut + prof * hgt
            alb = alb * (1 - 0.8 * cut) - 0.42 * np.exp(-(d / (W * 1.7)) ** 2) * (0.4 + 0.6 * g.random())
    H += pfbm(n, 70, 4, 83, beta=1.7) * 0.35
    return H, alb + pfbm(n, 7, 5, 84) * 0.06, size


def t_chaos():
    n, size = 1024, 4096.0
    w1, w2 = pfbm(n, 6, 4, 90) * 10, pfbm(n, 6, 4, 91) * 10
    f1, e, cid = voronoi(n, 150, 92)
    g = rng(93)
    k = 150
    keep = g.random(k) < 0.62
    tilt = g.normal(0, 0.030, (k, 2)); lev = g.random(k) * 16 + 4
    H0 = pfbm(n, 16, 6, 94, beta=1.7) * 4.5
    tops = lev[cid] + pblur(pfbm(n, 9, 4, 95), 1) * 1.2
    t = np.random.default_rng(1)
    y, x = np.mgrid[0:n, 0:n] / n
    slab = smooth(0.0045, 0.0105, e) * keep[cid]
    tops += (pnoise(n, 7, 96) * tilt[cid, 0] + pnoise(n, 7, 97) * tilt[cid, 1]) * 90
    H = H0 * (1 - slab) + (tops + 6) * slab
    H = pwarp(H, w1, w2)
    slab = pwarp(slab, w1, w2).clip(0, 1)
    H = pblur(H, 0.6)
    H += pfbm(n, 80, 3, 98, beta=1.6) * 0.4
    return H, 0.32 * slab - 0.20 + pfbm(n, 8, 5, 99) * 0.09, size


def t_cells():
    n, size = 1024, 4096.0
    f1, e, cid = voronoi(n, 34, 101)
    w1, w2 = pfbm(n, 5, 3, 102) * 14, pfbm(n, 5, 3, 103) * 14
    E = pwarp(e, w1, w2)
    dome = smooth(0.0, 0.085, E)
    H = dome * 26 - 15 * np.exp(-(E / 0.0045) ** 2) - 6 * np.exp(-(E / 0.014) ** 2)
    # sublimation pits crowd the cell interiors
    g = rng(104)
    pits = np.zeros((n, n))
    v1, pe, pid = voronoi(n, 5200, 105)
    pit = smooth(0.0, 0.006, pe)
    amp = smooth(0.25, 1.0, pnoise(n, 5, 106) * 0.5 + 0.5) * smooth(0.012, 0.05, E)
    H -= pit * 3.4 * amp
    H += pfbm(n, 40, 4, 107, beta=1.9) * 0.35
    alb = -0.34 * np.exp(-(E / 0.008) ** 2) + 0.05 * dome - 0.10 * pit * amp + pfbm(n, 7, 5, 108) * 0.05
    return H, alb, size


def t_grooves():
    """Ganymede's bright lanes: the crust pulled apart into packs of parallel ridges, each pack with its own direction."""
    n, size = 1024, 4096.0
    f1, e, cid = voronoi(n, 17, 201)
    pts = voronoi.pts
    g = rng(202)
    y, x = np.mgrid[0:n, 0:n] / n
    k = len(pts)
    th = g.random(k) * np.pi; lam = 62 + 95 * g.random(k) ** 1.4; amp = 5 + 10 * g.random(k); lev = g.random(k) * 26
    old = g.random(k) < 0.24                              # dark, older ground between the lanes: craters instead of ridges
    ox = (x - pts[cid, 0] + 0.5) % 1.0 - 0.5; oy = (y - pts[cid, 1] + 0.5) % 1.0 - 0.5
    bend = pnoise(n, 3, 203) * 26 + pnoise(n, 9, 204) * 7
    ph = ((ox * np.cos(th[cid]) + oy * np.sin(th[cid])) * size + bend) / lam[cid]
    f = ph - np.floor(ph)
    ridge = np.where(f < 0.60, f / 0.60, (1 - f) / 0.40)  # tilted fault blocks: one flank steeper
    ridge = ridge * ridge * (3 - 2 * ridge)
    fine = 0.5 + 0.5 * np.cos(ph * 2 * np.pi * 3.02 + pnoise(n, 6, 205))
    swell = 0.55 + 0.45 * np.clip(pnoise(n, 5, 206), -1, 1)
    edge = smooth(0.0, 0.016, e)
    lanes = (ridge * amp[cid] + fine * 1.6) * swell * edge + lev[cid] * 0.55
    hc, ac = craters(n, size / n, 207, 1500, 9.0, 170.0, b=1.9, soften=0.7, base=pfbm(n, 3, 4, 208, beta=2.4) * 5)
    o = pblur(old[cid].astype(np.float64), 5)
    H = lanes * (1 - o) + (hc + 5) * o - 13 * np.exp(-(e / 0.0065) ** 2) * (0.4 + 0.6 * smooth(-0.6, 0.8, pnoise(n, 4, 209)))
    h2, a2 = craters(n, size / n, 210, 260, 9.0, 120.0, b=1.9, base=pblur(H, 0.8), fresh_pow=1.1)
    H = h2 + pfbm(n, 70, 4, 211, beta=1.7) * 0.35
    alb = (0.16 * ridge - 0.02) * (1 - o) - 0.42 * o + a2 * 0.7 + pfbm(n, 7, 5, 212) * 0.07
    return H, alb, size


def t_knobs():
    """Callisto close up: every old crater rim has crumbled into bright icy spires that stand in smooth dark dust."""
    n, size = 1024, 4096.0
    hc, ac = craters(n, size / n, 221, 2300, 16.0, 420.0, b=1.7, soften=1.3, base=pfbm(n, 2, 4, 222, beta=2.5) * 14)
    rim = smooth(0.5, 5.0, hc - pblur(hc, 13))
    f1, e, cid = voronoi(n, 5200, 223)
    lev = rng(224).random(5200) ** 2.2
    cone = np.clip(1 - f1 / 0.0085, 0, 1) ** 0.85
    where = np.clip(rim * 0.95 + smooth(1.1, 2.4, pnoise(n, 11, 225)) * 0.7, 0, 1)
    spire = pwarp(cone * lev[cid], pfbm(n, 40, 3, 226) * 1.6, pfbm(n, 40, 3, 227) * 1.6).clip(0, 1) * pblur(where, 1.5)
    H = pblur(hc, 2.2) + spire * 52 + where * 3 + pfbm(n, 50, 4, 228, beta=1.9) * 0.4
    H = pblur(H, 0.6)
    alb = -0.16 + 1.25 * smooth(0.02, 0.30, spire) + 0.34 * pblur(where, 2) + np.clip(ac, 0, 1) * 0.3 + pfbm(n, 7, 5, 229) * 0.07
    return H, alb, size


def t_peaks():
    """Isolated, blocky massifs: Pluto's water-ice mountains and Io's tilted crustal blocks."""
    n, size = 1024, 4096.0
    H, A = eroded(512, size / 512, 113, 215.0, plains=0.42, steps=230, cells=2.7, slope_max=0.98, m=0.40, diff=0.9)
    H = upsample(H, 2)
    f1, e, cid = voronoi(n, 70, 111)
    lev = rng(112).random(70) ** 1.3 * 46
    w1, w2 = pfbm(n, 4, 3, 114, beta=2.6) * 14, pfbm(n, 4, 3, 115, beta=2.6) * 14
    blocks = pwarp(smooth(0.0, 0.040, e) * lev[cid], w1, w2)
    m = smooth(6, 60, H)
    H = H + blocks * m
    H += (1 - np.abs(pfbm(n, 18, 5, 116, beta=2.1))) * 4 * m
    H += pfbm(n, 40, 4, 117, beta=1.9) * 0.4
    return H, pfbm(n, 9, 6, 118) * 0.10, size


# --- metre-scale tiles
def t_regolith():
    n, size = 512, 256.0
    dx = size / n
    base = pfbm(n, 3, 5, 121, beta=2.2) * 0.45
    H, alb = craters(n, dx, 122, 1500, 0.8, 17.0, b=2.0, soften=0.7, base=base, fresh_pow=2.4)
    H += pfbm(n, 40, 4, 123, beta=1.5) * 0.035
    return H, alb * 0.6 + pfbm(n, 9, 5, 124) * 0.07, size


def t_rubble():
    n, size = 512, 256.0
    H = pfbm(n, 3, 6, 131, beta=2.3) * 0.60
    H += (1 - np.abs(pfbm(n, 7, 5, 132, beta=2.3))) * 0.40
    f1, e, cid = voronoi(n, 900, 133)
    lev = rng(134).random(900)
    m = smooth(0.2, 1.1, pnoise(n, 6, 135))
    H += smooth(0.0, 0.008, e) * lev[cid] * 0.75 * m
    return pblur(H, 0.5), pfbm(n, 9, 6, 136) * 0.10 + 0.10 * lev[cid] * m, size


def t_ripples():
    n, size = 512, 256.0
    y, x = np.mgrid[0:n, 0:n] / n
    ph = x * 38 + pnoise(n, 2.2, 141) * 0.85 + pnoise(n, 7, 142) * 0.16
    s = (ph - np.floor(ph))
    r = np.where(s < 0.68, s / 0.68, (1 - s) / 0.32)
    r = pblur(r * r * (3 - 2 * r), 1.0)
    amp = 0.30 + 0.70 * smooth(-0.8, 1.0, pnoise(n, 4, 143))
    H = r * amp * 0.95 + pfbm(n, 3, 4, 144, beta=2.4) * 0.6
    return H, (r - 0.5) * 0.10 + pfbm(n, 8, 5, 145) * 0.05, size


def t_icecrack():
    n, size = 512, 256.0
    f1, e, cid = voronoi(n, 260, 151)
    w1, w2 = pfbm(n, 8, 4, 152) * 5, pfbm(n, 8, 4, 153) * 5
    E = pwarp(e, w1, w2)
    lev = rng(154).random(260)
    H = pfbm(n, 3, 5, 155, beta=2.3) * 0.45 - 0.55 * np.exp(-(E / 0.0035) ** 2) + pblur(lev[cid], 2) * 0.22
    sast = np.abs(pwarp(pnoise(n, 22, 156), w1 * 3, w2 * 0))
    H += sast * 0.06
    return H, -0.22 * np.exp(-(E / 0.004) ** 2) + pfbm(n, 8, 5, 157) * 0.06, size


# ------------------------------------------------------------------ clouds
def bubbles(n, count, seed, stretch=1.0, spread=(0.55, 1.35), near=7, power=0.5):
    """The top of a heap of balls of different size, like a cauliflower. 1 = as high as they are apart. stretch draws it out along x,
    a power of 1 makes hills with a foot out of the balls."""
    from scipy.spatial import cKDTree
    g = rng(seed)
    pts = g.random((count, 2)) * [1 / stretch, 1.0]
    gap = 1 / np.sqrt(count * stretch)
    r = gap * (spread[0] + (spread[1] - spread[0]) * g.random(count) ** 1.6)
    t = np.concatenate([pts + [i / stretch, j] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    y, x = np.mgrid[0:n, 0:n] / n
    d, i = cKDTree(t).query(np.stack([x.ravel() / stretch, y.ravel()], -1), k=near, workers=-1)
    b = r[i % count]
    return (np.maximum(1 - (d / b) ** 2, 0) ** power * b / gap).max(1).reshape(n, n)


def heap(H):
    """How bright: heads stand out, hollows are lit less and by warmer light."""
    return np.clip((H - np.median(H)) / (np.quantile(H, 0.97) - np.quantile(H, 0.03)), -0.5, 0.5) * 0.95


def t_towers():
    """Storm clouds and the canyons between them, 33 km across."""
    n, size = 1024, 32768.0
    bank = pfbm(n, 3, 5, 401, beta=2.6)
    storm = smooth(0.0, 1.5, pfbm(n, 3, 3, 402, beta=2.4))
    big = pwarp(bubbles(n, 70, 403, 1.4, power=1.0), pfbm(n, 8, 3, 404) * 9, pfbm(n, 8, 3, 405) * 9)
    mid = pwarp(bubbles(n, 620, 406, 1.3, power=0.75), pfbm(n, 22, 3, 407) * 4, pfbm(n, 22, 3, 408) * 4)
    low = bubbles(n, 6000, 409)
    big = np.maximum(big, 0); mid = np.maximum(mid, 0)
    H = bank * 130 + 950 * storm * big + (90 + 260 * storm * big) * mid + (26 + 50 * storm) * low
    H -= 420 * smooth(0.7, 1.9, pnoise(n, 3, 410)) * (1 - storm)
    H = pblur(H, 1.0)
    return H - np.median(H), heap(H), size


def t_billows():
    """A closed deck of heaped clouds, rolled out along the wind."""
    n, size = 1024, 8192.0
    big = pwarp(bubbles(n, 46, 421, 2.6), pfbm(n, 9, 3, 422) * 12, pfbm(n, 9, 3, 423) * 9)
    mid = pwarp(bubbles(n, 420, 424, 1.7), pfbm(n, 24, 3, 425) * 4, pfbm(n, 24, 3, 426) * 4)
    low = bubbles(n, 4200, 427, 1.2)
    H = pfbm(n, 2.5, 4, 428, beta=2.4) * 34 + 190 * big + (24 + 62 * big) * mid + (7 + 15 * mid) * low
    H = pblur(H, 0.7)
    return H - np.median(H), heap(H), size


def t_puffs():
    """The heads themselves."""
    n, size = 1024, 2048.0
    big = pwarp(bubbles(n, 150, 441, 1.25), pfbm(n, 16, 3, 442) * 5, pfbm(n, 16, 3, 443) * 5)
    mid = pwarp(bubbles(n, 1500, 444), pfbm(n, 40, 3, 445) * 2, pfbm(n, 40, 3, 446) * 2)
    low = bubbles(n, 11000, 447)
    H = 34 * big + (5 + 9 * big) * mid + (1.4 + 2.2 * mid) * low + pfbm(n, 5, 4, 448) * 3
    H = pblur(H, 0.8)
    return H - np.median(H), heap(H), size


TILES = {k[2:]: v for k, v in list(globals().items()) if k.startswith('t_')}
SMAX = 1.6


def slopes(H, dx):
    gx = (np.roll(H, -1, 1) - np.roll(H, 1, 1)) / (2 * dx)
    gy = (np.roll(H, -1, 0) - np.roll(H, 1, 0)) / (2 * dx)
    return gx, gy


def finish(name, H, alb, size, out, prev):
    n = H.shape[0]
    dx = size / n
    H = H - H.mean()
    gx, gy = slopes(H, dx)
    sl = np.hypot(gx, gy)
    cav = np.zeros((n, n))
    for s, w in ((2, 0.30), (6, 0.35), (18, 0.35)):
        c = (H - pblur(H, s)) / (s * dx)
        cav += w * np.clip(c * 2.2, -1, 1)
    ao = np.clip(0.80 + cav * 0.9, 0, 1)
    # A sun ten degrees high turns a step of 1/100 in the slope into 6 % of light. The root puts the fine steps where the
    # ground is flat. For the same reason these pictures are not compressed in graphics memory: that alone was a step of
    # 5/100, in squares of four pixels. What needs no such care has six bits, which makes the files smaller.
    root = lambda g: np.sign(g) * np.sqrt(np.clip(np.abs(g) / SMAX, 0, 1)) * .5 + .5
    rest = lambda v: np.round(np.clip(v, 0, 1) * 63) / 63
    rgba = np.stack([root(gx), root(gy), rest(alb * 0.9 + 0.5), rest(ao)], -1)
    im = np.clip(np.round(rgba * 255), 0, 255).astype(np.uint8)
    cv2.imwrite(f'{out}/{name}.png', im[..., [2, 1, 0, 3]], [cv2.IMWRITE_PNG_COMPRESSION, 9])
    # half floats, exactly as the GPU will read them
    raw = H.astype('<f2').tobytes()
    comp = zlib.compress(raw, 9)
    with open(f'{out}/{name}.hgt', 'wb') as f:
        f.write(np.array([n, len(raw)], '<u4').tobytes() + np.array([size], '<f4').tobytes() + comp)
    L = np.array([-0.62, -0.62, 0.48]); L /= np.linalg.norm(L)
    nz = 1 / np.sqrt(1 + sl ** 2)
    sh = np.clip((-gx * L[0] - gy * L[1] + L[2]) * nz, 0, 1)
    pv = np.clip(sh * (0.62 + alb * 0.6) * (0.35 + 0.65 * ao) * 1.5, 0, 1) ** (1 / 2.2)
    pv = np.roll(pv, (n // 3, n // 3), (0, 1))
    pv = cv2.resize((pv * 255).astype(np.uint8), (512, 512), interpolation=cv2.INTER_AREA)
    cv2.putText(pv, name, (8, 24), cv2.FONT_HERSHEY_SIMPLEX, 0.8, 255, 2)
    cv2.imwrite(f'{prev}/tile_{name}.png', pv)
    print(f'{name:12s} size {size:.0f} m  height {H.min():.1f}..{H.max():.1f} m  slope p50 {np.degrees(np.arctan(np.median(sl))):.1f} p95 {np.degrees(np.arctan(np.quantile(sl, .95))):.1f} max {np.degrees(np.arctan(sl.max())):.0f} deg  {os.path.getsize(f"{out}/{name}.hgt") / 1e6:.2f}+{os.path.getsize(f"{out}/{name}.png") / 1e6:.2f} MB', flush=True)


if __name__ == '__main__':
    out, prev = sys.argv[1:3]
    os.makedirs(out, exist_ok=True); os.makedirs(prev, exist_ok=True)
    for nm in (sys.argv[3:] or TILES):
        H, alb, size = TILES[nm]()
        finish(nm, H, alb, size, out, prev)
