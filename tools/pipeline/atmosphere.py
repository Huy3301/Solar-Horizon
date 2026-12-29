"""Pre-computed atmospheric scattering tables, after Hillaire 2020 (UE sky atmosphere).

usage: python atmosphere.py <out_dir> [preview_dir [name...]]

For each world with air, writes <out_dir>/<body>.atm with three half-float RGBA tables:
  transmittance 128x32, multiple scattering 32x32, sky irradiance 32x16
The same tables light the sky dome, the terrain haze, the clouds and (sampled on the CPU) the ship.
"""
import sys, os, json
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(HERE, '..', '..', 'data', 'atmospheres.json')) as fh:
    ATM = json.load(fh)
with open(os.path.join(HERE, '..', '..', 'data', 'bodies.json')) as fh:
    BODIES = json.load(fh)


class Atmo:
    def __init__(s, name):
        a = ATM[name]
        s.R = BODIES[name.split('_')[0]]['radius_km'] * 20.0 + a.get('base', 0)     # a world with closed clouds has a second air above them
        s.cover = a.get('cover', 1.0)                                               # what closed clouds let through
        s.top = s.R + a['height']
        s.HR, s.HM = a['h_rayleigh'], a['h_mie']
        s.bR = np.array(a['rayleigh']) * 1e-6
        s.bMs = np.array(a['mie_scatter']) * 1e-6
        s.bMe = s.bMs + np.array(a['mie_absorb']) * 1e-6
        s.bO = np.array(a.get('ozone', [0, 0, 0])) * 1e-6
        s.Oc, s.Ow = a.get('ozone_center', 1.0), a.get('ozone_width', 1.0)
        s.g = np.array(a['g'])
        s.albedo = np.array(a.get('ground_albedo', [0.2, 0.2, 0.2]))

    def dens(s, h):
        h = np.maximum(h, 0)
        return np.exp(-h / s.HR), np.exp(-h / s.HM), np.clip(1 - np.abs(h - s.Oc) / s.Ow, 0, 1)

    def ext(s, h):
        r, m, o = s.dens(h)
        return r[..., None] * s.bR + m[..., None] * s.bMe + o[..., None] * s.bO

    def dist_top(s, r, mu):
        return np.maximum(0, -r * mu + np.sqrt(np.maximum(0, r * r * (mu * mu - 1) + s.top ** 2)))

    def dist_ground(s, r, mu):
        disc = r * r * (mu * mu - 1) + s.R ** 2
        d = -r * mu - np.sqrt(np.maximum(disc, 0))
        return np.where((disc >= 0) & (mu < 0) & (d > 0), d, np.inf)

    # Bruneton mapping
    def lut_params(s, nu, nv):
        H = np.sqrt(s.top ** 2 - s.R ** 2)
        xmu, xr = np.meshgrid((np.arange(nu) + 0.0) / (nu - 1), (np.arange(nv) + 0.0) / (nv - 1))
        rho = H * xr
        r = np.sqrt(rho ** 2 + s.R ** 2)
        dmin, dmax = s.top - r, rho + H
        d = dmin + xmu * (dmax - dmin)
        mu = np.where(d == 0, 1.0, (H * H - rho ** 2 - d * d) / (2 * r * np.maximum(d, 1e-9)))
        return r, np.clip(mu, -1, 1)

    def transmittance_table(s, nu=128, nv=32, steps=160):
        r, mu = s.lut_params(nu, nv)
        d = s.dist_top(r, mu)
        tau = np.zeros(r.shape + (3,))
        for i in range(steps):
            t = d * (i + 0.5) / steps
            h = np.sqrt(r * r + t * t + 2 * r * mu * t) - s.R
            tau += s.ext(h) * (d / steps)[..., None]
        s.T = np.exp(-tau) * s.cover
        return s.T

    def sample_T(s, r, mu):
        nv, nu = s.T.shape[:2]
        H = np.sqrt(s.top ** 2 - s.R ** 2)
        r = np.clip(r, s.R, s.top)
        rho = np.sqrt(np.maximum(r * r - s.R ** 2, 0))
        d = s.dist_top(r, mu)
        dmin, dmax = s.top - r, rho + H
        x = np.clip((d - dmin) / np.maximum(dmax - dmin, 1e-9), 0, 1) * (nu - 1)
        y = np.clip(rho / H, 0, 1) * (nv - 1)
        x0 = np.minimum(x.astype(int), nu - 2); y0 = np.minimum(y.astype(int), nv - 2)
        fx, fy = (x - x0)[..., None], (y - y0)[..., None]
        T = s.T
        v = (T[y0, x0] * (1 - fx) + T[y0, x0 + 1] * fx) * (1 - fy) + (T[y0 + 1, x0] * (1 - fx) + T[y0 + 1, x0 + 1] * fx) * fy
        # soft terminator: the sun is not a point
        muh = -np.sqrt(np.maximum(0, 1 - (s.R / r) ** 2))
        k = np.clip((mu - muh) / 0.012 * 0.5 + 0.5, 0, 1)
        return v * (k * k * (3 - 2 * k))[..., None]

    def march(s, r0, mu, mus, nu_, steps, ms=None, isotropic=False):
        """In-scattered radiance for unit sun illuminance. Shapes broadcast."""
        r0, mu, mus, nu_ = np.broadcast_arrays(r0, mu, mus, nu_)
        dg = s.dist_ground(r0, mu)
        hit = np.isfinite(dg)
        d = np.where(hit, dg, s.dist_top(r0, mu))
        T = np.ones(r0.shape + (3,)); L = np.zeros_like(T); fms = np.zeros_like(T)
        if isotropic:
            pR = pM = np.full(r0.shape + (1,), 1 / (4 * np.pi))
        else:
            pR = (3 / (16 * np.pi) * (1 + nu_ ** 2))[..., None]
            g = s.g
            c = nu_[..., None]
            pM = 3 / (8 * np.pi) * (1 - g * g) * (1 + c * c) / ((2 + g * g) * np.maximum(1 + g * g - 2 * g * c, 1e-4) ** 1.5)
        tp = 0
        for i in range(steps):
            a = ((i + 1) / steps) ** 2
            t1 = d * a; t = (tp + t1) / 2; dt = (t1 - tp); tp = t1
            r = np.sqrt(r0 * r0 + t * t + 2 * r0 * mu * t)
            ms_i = np.clip((r0 * mus + t * nu_) / r, -1, 1)
            dr, dm, do = s.dens(r - s.R)
            sR, sM = dr[..., None] * s.bR, dm[..., None] * s.bMs
            e = sR + dm[..., None] * s.bMe + do[..., None] * s.bO + 1e-12
            Ts = s.sample_T(r, ms_i)
            src = Ts * (sR * pR + sM * pM)
            if ms is not None:
                src = src + (sR + sM) * s.sample_MS(r, ms_i)
            st = np.exp(-e * dt[..., None])
            L += T * (src - src * st) / e
            f = sR + sM
            fms += T * (f - f * st) / e
            T = T * st
        if isotropic and True:
            # light bounced by the ground
            rg = s.R
            t = np.where(hit, dg, 0)
            mg = np.clip((r0 * mus + t * nu_) / rg, -1, 1)
            L += np.where(hit[..., None], T * s.sample_T(np.full_like(r0, rg), mg) * np.maximum(mg, 0)[..., None] * s.albedo / np.pi, 0)
        return L, T, fms

    def multiscatter_table(s, n=32):
        x, y = np.meshgrid(np.arange(n) / (n - 1), np.arange(n) / (n - 1))
        mus = x * 2 - 1
        r = s.R + 1 + (s.top - s.R - 2) * y ** 2
        k = 8
        i = (np.arange(k * k) + 0.5) / (k * k)
        phi = np.arange(k * k) * 2.399963
        ct = 1 - 2 * i; st = np.sqrt(1 - ct * ct)
        mu = ct[None, None]; ms = mus[..., None]
        nu_ = mu * ms + st[None, None] * np.sqrt(np.maximum(0, 1 - ms * ms)) * np.cos(phi)[None, None]
        L, T, f = s.march(r[..., None], np.broadcast_to(mu, nu_.shape), np.broadcast_to(ms, nu_.shape), nu_, 24, isotropic=True)
        L2 = L.mean(2); F = f.mean(2)
        s.MS = L2 / np.maximum(1 - F, 0.05)
        return s.MS

    def sample_MS(s, r, mus):
        n = s.MS.shape[0]
        x = np.clip(mus * 0.5 + 0.5, 0, 1) * (n - 1)
        y = np.sqrt(np.clip((r - s.R) / (s.top - s.R), 0, 1)) * (n - 1)
        x0 = np.minimum(x.astype(int), n - 2); y0 = np.minimum(y.astype(int), n - 2)
        fx, fy = (x - x0)[..., None], (y - y0)[..., None]
        T = s.MS
        return (T[y0, x0] * (1 - fx) + T[y0, x0 + 1] * fx) * (1 - fy) + (T[y0 + 1, x0] * (1 - fx) + T[y0 + 1, x0 + 1] * fx) * fy

    def irradiance_table(s, nx=32, ny=16):
        """Cosine-weighted sky light on a horizontal surface, by sun elevation and altitude."""
        x, y = np.meshgrid(np.arange(nx) / (nx - 1), np.arange(ny) / (ny - 1))
        mus = x * 2 - 1
        r = s.R + 1 + (s.top - s.R - 2) * y ** 2
        k = 144
        i = (np.arange(k) + 0.5) / k
        phi = np.arange(k) * 2.399963
        ct = np.sqrt(1 - i); st = np.sqrt(i)   # cosine distribution
        ms = mus[..., None]
        nu_ = ct * ms + st * np.sqrt(np.maximum(0, 1 - ms * ms)) * np.cos(phi)
        L, T, f = s.march(r[..., None], np.broadcast_to(ct, nu_.shape), np.broadcast_to(ms, nu_.shape), nu_, 24, ms=True)
        s.E = L.mean(2) * np.pi
        return s.E


def rgba16(a):
    b = np.ones(a.shape[:2] + (4,), np.float32); b[..., :3] = a
    return np.minimum(b, 60000).astype('<f2').tobytes()


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name in sys.argv[3:] or ATM:
        a = Atmo(name)
        T = a.transmittance_table(); M = a.multiscatter_table(); E = a.irradiance_table()
        with open(os.path.join(out, name + '.atm'), 'wb') as f:
            f.write(rgba16(T) + rgba16(M) + rgba16(E))
        z = a.sample_T(np.array(a.R + 1.0), np.array(1.0)); hz = a.sample_T(np.array(a.R + 1.0), np.array(0.02))
        print(name, 'zenith T', z.round(3), 'horizon T', hz.round(3), 'sky E noon', E[0, -4].round(3), 'sunset', E[0, 16].round(3))
        if len(sys.argv) > 2:
            preview(a, name, sys.argv[2])


def tonemap(x):
    x = np.maximum(x, 0)
    x = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14)
    return np.clip(x, 0, 1) ** (1 / 2.2)


def preview(a, name, d):
    import cv2
    W, H = 360, 150
    rows = []
    for alt in (2.0, 1500.0):
        ims = []
        for el in (45, 12, 1.0, -4):
            s = np.radians(el)
            az = (np.arange(W) + .5) / W * 2 * np.pi - np.pi
            r = a.R + alt
            hz = -np.arccos(a.R / r)
            ele = hz + (np.pi / 2 - hz) * ((np.arange(H) + .5) / H)[::-1] ** 1.6
            A, El = np.meshgrid(az, ele)
            mu = np.sin(El); nu_ = mu * np.sin(s) + np.cos(El) * np.cos(s) * np.cos(A)
            L, T, _ = a.march(np.full(mu.shape, r), mu, np.full(mu.shape, np.sin(s)), nu_, 32, ms=True)
            L = L + np.where(nu_[..., None] > 0.9996, T * 30, 0)
            ims.append(tonemap(L * 12.0 * ATM[name].get('preview_gain', 1.0)))
        rows.append(np.concatenate(ims, 1))
    im = np.concatenate(rows, 0)
    cv2.imwrite(os.path.join(d, f'atmo_{name}.png'), (im[..., ::-1] * 255).astype(np.uint8))


main()
