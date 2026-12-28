"""Small synthesis kit: noise shaped in the frequency domain (loops without a seam), pads, plucks, bells, reverb."""
import numpy as np
from numba import njit

SR = 44100


def secs(s): return int(round(s * SR))
def tt(n): return np.arange(n) / SR
def hz(m): return 440.0 * 2 ** ((m - 69) / 12.0)
def db(x): return 10 ** (x / 20.0)


def noise(n, shape, seed=0, stereo=False):
    """Random-phase noise with amplitude shape(f). Periodic in n samples, so it loops."""
    f = np.fft.rfftfreq(n, 1 / SR)
    a = shape(np.maximum(f, 1e-3))
    a[0] = 0
    out = []
    for c in range(2 if stereo else 1):
        rng = np.random.default_rng(seed * 7 + c + 1)
        s = a * np.exp(2j * np.pi * rng.random(len(f)))
        x = np.fft.irfft(s, n)
        out.append(x / (np.sqrt(np.mean(x ** 2)) + 1e-12))
    return np.stack(out, -1) if stereo else out[0]


def band(lo, hi, slope=2.0, tilt=0.0):
    """Band-pass shape with a power tilt (dB-ish per octave as an exponent)."""
    return lambda f: 1 / np.sqrt(1 + (lo / f) ** (2 * slope)) / np.sqrt(1 + (f / hi) ** (2 * slope)) * (f / 1000.0) ** tilt


def filt(x, shape):
    n = len(x)
    f = np.fft.rfftfreq(n, 1 / SR)
    h = shape(np.maximum(f, 1e-3))
    if x.ndim == 2:
        h = h[:, None]
    return np.fft.irfft(np.fft.rfft(x, axis=0) * h, n, axis=0)


def lp(fc, s=2.0): return lambda f: 1 / np.sqrt(1 + (f / fc) ** (2 * s))
def hp(fc, s=2.0): return lambda f: 1 / np.sqrt(1 + (fc / f) ** (2 * s))


def adsr(n, a, d=0.0, s=1.0, r=0.05):
    t = tt(n); T = n / SR
    e = np.clip(t / max(a, 1e-4), 0, 1)
    e = np.sin(e * np.pi / 2) ** 2
    if d > 0:
        e *= s + (1 - s) * np.exp(-np.maximum(t - a, 0) / d)
    return e * np.clip((T - t) / max(r, 1e-4), 0, 1) ** 1.5


def decay(n, tau, a=0.002):
    t = tt(n)
    return np.exp(-t / tau) * np.clip(t / a, 0, 1)


def sweep(f):
    """Sine whose frequency follows the array f (Hz)."""
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def pad(notes, n, cents=26.0, bright=1.0, seed=0, formant=None, top=7000.0, odd=1.0):
    """PADsynth: every harmonic is a small cloud of partials, so it sounds like an ensemble. Loops in n samples."""
    f = np.fft.rfftfreq(n, 1 / SR)
    out = []
    for c in range(2):
        rng = np.random.default_rng(seed * 13 + c)
        amp = np.zeros(len(f))
        for m, g in notes:
            f0 = hz(m)
            k = 1
            while k * f0 < top:
                fc = k * f0
                bw = max(fc * (2 ** (cents / 1200.0) - 1) * k ** 0.25, 0.4)
                lo, hi = np.searchsorted(f, [fc - 4 * bw, fc + 4 * bw])
                a = g / k ** (1.9 - 0.7 * bright) * (1.0 if k % 2 else odd)
                if formant:
                    a *= sum(q * np.exp(-0.5 * ((fc - p) / w) ** 2) for p, w, q in formant) + 0.08
                amp[lo:hi] += a * np.exp(-0.5 * ((f[lo:hi] - fc) / bw) ** 2) / np.sqrt(bw)
                k += 1
        x = np.fft.irfft(amp * np.exp(2j * np.pi * rng.random(len(f))), n)
        out.append(x)
    y = np.stack(out, -1)
    return y / (np.sqrt(np.mean(y ** 2)) + 1e-12)


CHOIR = [(420, 130, 1.0), (980, 170, 0.55), (2600, 320, 0.16), (3300, 400, 0.10)]


def felt(m, dur, vel=0.7, seed=0):
    """A soft upright piano with felt on the hammers."""
    f0 = hz(m); n = secs(dur); t = tt(n)
    x = np.zeros(n)
    B = 0.00035 * (f0 / 220.0) ** 0.7
    T = 2.6 * (220.0 / f0) ** 0.45
    rng = np.random.default_rng(seed + m)
    for k in range(1, 16):
        fk = f0 * k * np.sqrt(1 + B * k * k)
        if fk > 9000:
            break
        a = k ** -1.25 * np.exp(-k * 0.33 * (1.45 - vel)) * (0.55 if k == 7 else 1.0)
        tk = T / (1 + 0.32 * (k - 1))
        for d in (-0.35, 0.4):
            x += a * 0.5 * (0.7 * np.exp(-t / tk) + 0.3 * np.exp(-t / (tk * 3))) * np.sin(2 * np.pi * (fk + d * 0.4) * t + rng.random() * 6.28)
    th = noise(max(n, 2048), band(80, 700, 1.5), seed + m)[:n] * np.exp(-t / 0.018) * 0.10
    e = np.clip(t / (0.007 - 0.003 * vel), 0, 1) * np.clip((dur - t) / 0.25, 0, 1)
    return (x * 0.32 + th) * e * vel


def bell(m, dur, vel=0.7, parts=((1, 1, 1), (2.0, .42, .7), (2.74, .26, .45), (4.07, .16, .3), (5.43, .10, .2), (8.2, .04, .1)), tau=1.6, attack=0.002):
    f0 = hz(m); n = secs(dur); t = tt(n)
    x = np.zeros(n)
    for r, a, d in parts:
        if f0 * r < 15000:
            x += a * np.exp(-t / (tau * d)) * np.sin(2 * np.pi * f0 * r * t)
    return x * np.clip(t / attack, 0, 1) * np.clip((dur - t) / 0.1, 0, 1) * vel * 0.5


GLASS = ((1, 1, 1), (1.004, .5, .9), (2.0, .20, .6), (3.0, .10, .35), (4.2, .05, .2))


@njit(cache=True)
def _ks(n, period, burst, damp, blend):
    L = int(period)
    frac = period - L
    buf = burst[:L + 2].copy()
    out = np.zeros(n)
    i = 0
    last = 0.0
    ap = 0.0
    prev = 0.0
    for k in range(n):
        x = buf[i]
        y = damp * ((1 - blend) * x + blend * last)
        last = x
        # one-pole allpass for the fractional part of the period
        c = (1 - frac) / (1 + frac)
        z = c * y + prev - c * ap
        prev = y
        ap = z
        buf[i] = z
        out[k] = x
        i += 1
        if i >= L:
            i = 0
    return out


def string(m, dur, vel=0.7, blend=0.42, tau=2.2, seed=0, soft=2600.0):
    """Plucked nylon string (Karplus-Strong)."""
    f0 = hz(m); n = secs(dur)
    P = SR / f0 - blend
    rng = np.random.default_rng(seed + m * 3)
    b = rng.uniform(-1, 1, int(P) + 4)
    b -= b.mean()
    k = max(int(SR / (soft * (0.5 + vel))), 1)
    b = np.convolve(np.concatenate([b, b, b]), np.hanning(k + 2)[1:-1] / np.hanning(k + 2)[1:-1].sum(), 'same')[len(b):2 * len(b)]
    q = int(P * 0.21)
    b = b - 0.8 * np.roll(b, q)
    x = _ks(n, P, np.concatenate([b, b[:4]]), 0.001 ** (1.0 / (tau * f0)), blend)
    x /= np.abs(x[:4000]).max() + 1e-9
    t = tt(n)
    return x * np.clip((dur - t) / 0.15, 0, 1) * vel * 0.5


def synth(m, dur, vel=0.7, bright=9.0, tau=0.35):
    """Short bright pluck whose top end dies first."""
    f0 = hz(m); n = secs(dur); t = tt(n)
    x = np.zeros(n)
    for k in range(1, 26):
        if f0 * k > 9000:
            break
        x += np.sin(2 * np.pi * f0 * k * t * 1.0008) / k * np.exp(-t * k / bright / tau) + 0.6 * np.sin(2 * np.pi * f0 * k * t * 0.9988 + k) / k * np.exp(-t * k / bright / tau)
    return x * np.exp(-t / tau) * np.clip(t / 0.003, 0, 1) * np.clip((dur - t) / 0.05, 0, 1) * vel * 0.4


def ir(t60, seed=5, damp=0.45, pre=0.018, size=None):
    """Stereo reverb tail: noise whose high bands fade sooner."""
    n = secs(size or t60 * 1.15)
    t = tt(n)
    y = np.zeros((n, 2))
    for i, (lo, hi) in enumerate([(60, 250), (250, 900), (900, 2800), (2800, 9000)]):
        T = t60 * (1 - damp * i / 3.0)
        y += noise(n, band(lo, hi, 3), seed + i, True) * np.exp(-6.91 * t / T)[:, None] * (0.9, 1.0, 0.7, 0.38)[i]
    y *= (1 - np.exp(-t / 0.02))[:, None]
    p = secs(pre)
    y = np.concatenate([np.zeros((p, 2)), y])[:n]
    return y / np.sqrt(np.sum(y ** 2) / 2)


def wet(x, h, circular=False):
    if x.ndim == 1:
        x = np.stack([x, x], -1)
    n = len(x) if circular else len(x) + len(h)
    if circular and len(h) > n:
        k = int(np.ceil(len(h) / n))
        h = np.concatenate([h, np.zeros((k * n - len(h), 2))]).reshape(k, n, 2).sum(0)
    return np.fft.irfft(np.fft.rfft(x, n, axis=0) * np.fft.rfft(h, n, axis=0), n, axis=0)


class Song:
    """A stereo loop: whatever runs past the end comes back in at the start."""
    def __init__(self, length):
        self.n = secs(length)
        self.dry = np.zeros((self.n, 2)); self.send = np.zeros((self.n, 2)); self.echo = np.zeros((self.n, 2))

    def add(self, at, x, gain=1.0, pan=0.0, rev=0.3, dly=0.0):
        if x.ndim == 1:
            a = (pan + 1) * np.pi / 4
            x = np.stack([x * np.cos(a), x * np.sin(a)], -1) * 1.2
        i = secs(at) % self.n
        idx = (np.arange(len(x)) + i) % self.n
        g = gain
        np.add.at(self.dry, idx, x * g * (1 - rev * 0.5))
        np.add.at(self.send, idx, x * g * rev)
        if dly:
            np.add.at(self.echo, idx, x * g * dly)

    def delay(self, time, fb=0.45, tone=2600.0, reps=7, rev=0.4):
        e = self.echo
        for r in range(1, reps):
            e = filt(e, lp(tone, 1.0))[:, ::-1] * fb
            y = np.roll(e, secs(time * r), axis=0)
            self.dry += y; self.send += y * rev

    def mix(self, t60=4.0, amount=0.5, seed=5, damp=0.45, rms=-20.0, low=28.0):
        y = self.dry + wet(filt(self.send, hp(140, 1.0)), ir(t60, seed, damp), True) * amount
        y = filt(y, lambda f: hp(low, 2)(f) * lp(15000, 2)(f))
        return level(y, rms)


def level(y, rms=-20.0, ceiling=0.89):
    """To a target loudness, with a soft ceiling."""
    k = filt(y, lambda f: hp(90, 1.0)(f) * (1 + 0.6 * f ** 2 / (f ** 2 + 1700.0 ** 2)))
    w = secs(0.4)
    e = np.mean(k.reshape(len(k), -1) ** 2, -1)
    e = e[:len(e) // w * w].reshape(-1, w).mean(-1) if len(e) > w else np.array([e.mean()])
    e = np.sort(e)[len(e) // 3:].mean()
    y = y * db(rms) / np.sqrt(e + 1e-12)
    return limit(y, ceiling)


def limit(y, c=0.89):
    a = np.abs(y)
    k = c * 0.7
    over = a > k
    out = y.copy()
    out[over] = np.sign(y[over]) * (k + (c - k) * np.tanh((a[over] - k) / (c - k)))
    return out


def peak(y, p=0.8):
    return y / (np.abs(y).max() + 1e-9) * p


def fade(y, a=0.002, b=0.02):
    n = len(y); t = tt(n)
    e = np.clip(t / a, 0, 1) * np.clip((n / SR - t) / b, 0, 1)
    return y * (e[:, None] if y.ndim == 2 else e)
