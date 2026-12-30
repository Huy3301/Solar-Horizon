#!/usr/bin/env python3
"""Makes every sound effect and loop of the game. usage: sfx.py [name...]"""
import os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from synth import *

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'audio')
ALL = {}
MOTIF = [62, 69, 76, 73, 78]          # the Signal: D A E C# F#


def sfx(q=3, loop=False):
    def deco(f):
        ALL[f.__name__.rstrip('_')] = (f, q, loop)
        return f
    return deco


def mixdown(n, *parts):
    st = any(p[1].ndim == 2 for p in parts)
    y = np.zeros((n, 2) if st else n)
    for at, x, g in parts:
        i = secs(at)
        if st and x.ndim == 1:
            x = np.stack([x, x], -1)
        k = min(len(x), n - i)
        y[i:i + k] += x[:k] * g
    return y


def thump(dur, f0, f1, tau, seed=0, hiss=0.3, lo=60, hi=900):
    n = secs(dur); t = tt(n)
    f = f1 + (f0 - f1) * np.exp(-t / (tau * 0.4))
    return sweep(f) * np.exp(-t / tau) + noise(max(n, 4096), band(lo, hi, 1.5), seed)[:n] * np.exp(-t / (tau * 0.6)) * hiss


def metal(dur, base, seed, tau=0.25, n_=14):
    rng = np.random.default_rng(seed); n = secs(dur); t = tt(n); x = np.zeros(n)
    for i in range(n_):
        f = base * (1 + 5.5 * rng.random() ** 1.3)
        x += np.sin(2 * np.pi * f * t + rng.random() * 6) * np.exp(-t / (tau * rng.uniform(.3, 1.0))) * rng.uniform(.3, 1) / (f / base)
    return x / 3


def hiss(dur, lo, hi, seed, a=0.01, r=0.2):
    n = secs(dur)
    return noise(max(n, 8192), band(lo, hi, 2), seed)[:n] * adsr(n, a, 0, 1, r)


def room(x, t60=0.9, amount=0.25, seed=3, damp=0.6):
    y = np.stack([x, x], -1) if x.ndim == 1 else x
    w = wet(y, ir(t60, seed, damp, 0.008))
    y = np.concatenate([y, np.zeros((len(w) - len(y), 2))])
    y = y + w * amount
    e = np.abs(y).max(-1)
    last = np.nonzero(e > e.max() * 0.002)[0][-1]
    return fade(y[:last], 0.001, 0.08)


# ------------------------------------------------------------- interface

@sfx()
def fracture():
    """A short granular split heard through the cutter handle."""
    n = secs(.36)
    parts = [(0, thump(.22, 222, 74, .055, 122, .2, 150, 1100), .75)]
    for i, at in enumerate([0, .009, .032, .081, .136]):
        parts.append((at, hiss(.08, 920+i*230, 4900, 310+i, .0007, .079), .32 / (1+i)))
        parts.append((at, metal(.19, 491+i*119, 250+i, .05), .46 / (1+i)))
    return peak(mixdown(n, *parts), .70)


@sfx()
def return_ping():
    n = secs(.42)
    t = tt(n)
    echo = np.sin(2*np.pi*(865*t + 1.55*(1-np.exp(-37*t))))
    return peak(echo * (1-np.exp(-420*t))*np.exp(-18*t), .31)


@sfx(2)
def tick():
    n = secs(0.06); t = tt(n)
    return peak(np.sin(2 * np.pi * 1750 * t) * np.exp(-t / 0.006) + 0.5 * np.sin(2 * np.pi * 620 * t) * np.exp(-t / 0.012), 0.35)

@sfx(2)
def blip_c():
    n = secs(0.055); t = tt(n)
    x = sum(np.sin(2 * np.pi * 235 * k * t) / k * np.exp(-0.5 * ((235 * k - 700) / 420) ** 2) for k in range(1, 9))
    return peak(x * np.hanning(n), 0.30)

@sfx(2)
def blip_h():
    n = secs(0.05); t = tt(n)
    return peak((np.sin(2 * np.pi * 520 * t) + 0.35 * np.sin(2 * np.pi * 1040 * t)) * np.hanning(n), 0.26)

@sfx()
def objective():
    y = mixdown(secs(1.5), (0, bell(74, 1.4, .8, GLASS, 0.9), 1), (0.13, bell(81, 1.3, .8, GLASS, 1.1), .9))
    return peak(room(y, 1.4, .35), 0.40)

@sfx()
def discover():
    y = mixdown(secs(1.8), (0, bell(69, 1.6, .7, GLASS, .9), 1), (0.09, bell(76, 1.6, .7, GLASS, 1.0), .9), (0.18, bell(85, 1.5, .6, GLASS, 1.2), .7), (0.18, bell(88, 1.2, .5, GLASS, .6), .3))
    return peak(room(y, 1.8, .45), 0.6)

@sfx()
def upgrade():
    n = secs(0.55); t = tt(n)
    servo = sweep(190 + 520 * (t / t[-1]) ** 1.5) * (0.6 + 0.4 * np.sign(np.sin(2 * np.pi * 42 * t))) * adsr(n, .05, 0, 1, .06)
    y = mixdown(secs(2.6), (0, filt(servo, lp(1500)), .35), (0.5, thump(.5, 170, 70, .12, 3, .5), .9), (0.5, metal(.8, 620, 4, .3), .35),
                (0.56, bell(62, 2, .7, tau=1.1), .6), (0.64, bell(69, 2, .7, tau=1.1), .6), (0.72, bell(74, 2, .7, tau=1.2), .6), (0.80, bell(78, 1.8, .7, tau=1.3), .6))
    return peak(room(y, 1.5, .3), 0.7)

@sfx()
def medal():
    y = mixdown(secs(2.8), *[(0.10 * i, synth(m, 1.6, .7, 12, .8) + bell(m + 12, 1.6, .4, tau=.9), .7) for i, m in enumerate([62, 66, 69, 74, 78])], (0.5, pad([(62, 1), (69, .8), (74, .6), (78, .5)], secs(2.2), 14, 1.1, 4) * adsr(secs(2.2), .15, .8, .3, 1.0)[:, None], .16))
    return peak(room(y, 1.8, .35), 0.7)

@sfx()
def warning():
    n = secs(0.16); t = tt(n)
    b = (np.sin(2 * np.pi * 880 * t) + .4 * np.sin(2 * np.pi * 1760 * t) + .25 * np.sin(2 * np.pi * 1318 * t)) * adsr(n, .006, 0, 1, .04)
    return peak(room(mixdown(secs(.7), (0, b, 1), (.24, b, 1)), .5, .15), 0.32)

@sfx()
def fail():
    y = mixdown(secs(1.6), (0, synth(62, .9, .8, 6, .35), 1), (0.22, synth(56, 1.2, .8, 5, .5), 1), (0.22, bell(44, 1.3, .7, tau=.7), .5))
    return peak(filt(room(y, 1.2, .35), lp(2600)), 0.6)

# ------------------------------------------------------------- on foot

@sfx()
def scan():
    n = secs(1.0); t = tt(n)
    f = 420 * 2 ** (2.3 * (t / t[-1]) ** 0.6)
    x = sweep(f) * np.exp(-t / .32) * np.clip(t / .01, 0, 1) + .35 * sweep(f * 2.01) * np.exp(-t / .2)
    y = mixdown(secs(1.7), (0, x, 1), (0.30, x, .35), (0.60, x, .13), (0, hiss(.6, 2500, 9000, 5, .02, .5), .10))
    return peak(room(y, 1.3, .3), 0.55)

@sfx()
def pickup():
    y = mixdown(secs(.7), (0, synth(74, .4, .8, 14, .16), 1), (.055, synth(81, .5, .9, 14, .2), 1), (.055, bell(93, .5, .5, GLASS, .3), .6))
    return peak(room(y, .7, .2), 0.55)

@sfx()
def shatter():
    rng = np.random.default_rng(8); y = np.zeros(secs(1.1))
    for i in range(46):
        a = rng.random() ** 2.2 * .55; f = 900 * 2 ** (rng.random() * 3.0); n = secs(.22); t = tt(n)
        x = np.sin(2 * np.pi * f * t) * np.exp(-t / rng.uniform(.015, .09)) * rng.uniform(.2, 1) / (1 + a * 3)
        k = secs(a); y[k:k + n] += x
    y += mixdown(len(y), (0, thump(.5, 210, 80, .09, 2, 1.2, 200, 3500), 2.2), (0, hiss(.5, 1800, 8000, 6, .002, .45), .9))
    return peak(room(y, .9, .25), 0.75)

def contact(t, attack, release):
    """A strike with a short attack and a longer decay. Silent before t=0."""
    t = np.maximum(t, 0)
    return -np.expm1(-t / attack) * np.exp(-t / release)


@sfx(4)
def land_foot():
    # Both heels arrive together. The ankle stops and suit follow as the knees bend.
    n = secs(.54)
    t = tt(n) - .012
    body = np.sin(2 * np.pi * (48 * t + 1.37 * (1 - np.exp(-t / .018))))
    y = (body + .45 * noise(n, band(55, 380), 301)) * contact(t, .003, .067)
    y += .14 * noise(n, band(1700, 6200), 302) * contact(t, .001, .010)
    y += .24 * noise(n, band(440, 1660), 303) * contact(t - .057, .002, .027)
    y += .21 * noise(n, band(190, 1070), 304) * (contact(t - .09, .05, .094) + .44 * contact(t - .16, .006, .043))
    return level(fade(y, .001, .045), -19, .74)


@sfx()
def hurt():
    n = secs(.35); t = tt(n)
    b = np.tanh(3 * np.sin(2 * np.pi * 330 * t) + 2 * np.sin(2 * np.pi * 349 * t)) * adsr(n, .005, .1, .4, .1)
    return peak(mixdown(secs(.6), (0, thump(.45, 150, 48, .12, 9, .7), 1.2), (.05, filt(b, lp(2200)), .28)), 0.75)

@sfx()
def faint():
    n = secs(1.9); t = tt(n)
    x = sweep(300 * np.exp(-t * 1.1) + 40) * np.exp(-t / .9)
    h = thump(.4, 80, 42, .09, 4, .25)
    y = mixdown(n, (0, filt(x, lp(900)), .5), (.1, h, 1), (.38, h, .7), (1.05, h, .8), (1.33, h, .5))
    return peak(room(y, 1.6, .4), 0.75)

@sfx()
def hatch():
    y = mixdown(secs(1.2), (0, thump(.2, 260, 120, .04, 1, .8, 200, 2500), .8), (.03, hiss(.55, 1500, 9000, 2, .01, .45), .45), (.55, thump(.4, 130, 62, .08, 3, .8, 90, 1400), 1.1), (.55, metal(.5, 480, 6, .14), .5))
    return peak(room(y, .5, .2), 0.65)

# Heel frequency, boot weight, scuff, edge, texture frequency and grains per step.
SURFACES = {
    'step_metal': (93, .82, .12, .22, 1250, 11),
    'step_dust':  (76, .69, .67, .22, 1940, 120),
    'step_grass': (70, .55, .74, .13, 1120, 81),
    'step_ice':   (105, .55, .32, .36, 3390, 71),
    'step_wet':   (71, .60, .42, .18, 1460, 82),
}
for surface in SURFACES:
    ALL[surface] = (None, 4, False)


def step(kind, v):
    base, force, roughness, edge, colour, count = SURFACES[kind]
    seed = 98447 * (v + 11) + count * 234239
    rng = np.random.default_rng(seed)
    n = secs(.48)
    t = tt(n) - .014
    base *= rng.uniform(.92, 1.08)
    toe = [.087, .070, .099][v] + rng.uniform(-.006, .006)
    fall = rng.uniform(.9, 1.08)
    # The ankle bears the load first, then the sole comes down.
    heel = np.sin(2 * np.pi * base * (.76 * t + .010 * (1 - np.exp(-t / .013))))
    body = noise(n, band(55, 190), seed)
    shell = noise(n, band(270, 580), seed + 1)
    y = (.55 * heel + .31 * body + .22 * shell) * contact(t, .0024, .048 * fall)
    y += (.19 * body + .15 * shell) * contact(t - toe, .005, .041 * fall)
    y *= force
    y += edge * noise(n, band(2200, 5200), seed + 2) * (contact(t, .0004, .006) + .85 * contact(t - toe, .0006, .010))
    tread = noise(n, band(colour * .32, colour * 1.4, 2.5), seed + 3)
    y += .29 * roughness * tread * (contact(t - .017, .036, .08 * fall) + .38 * contact(t - toe + .006, .008, .044))
    y += .064 * noise(n, band(320, 900), seed + 4) * contact(t - toe - .04, .012, .058)

    if kind == 'step_metal':
        # The same hollow plate rings twice, more softly under the toe.
        for f, d, a in [(126, .074, .18), (217, .079, .135), (354, .049, .096),
                        (653, .040, .10), (1154, .029, .065), (2050, .021, .053)]:
            w = 2 * np.pi * f * rng.uniform(.98, 1.02)
            y += a * np.sin(w * t) * contact(t, .001, d)
            y += a * .53 * np.sin(w * (t - toe)) * contact(t - toe, .001, d * .76)

    # Gravel gives way in short bursts. Ice splinters ring longer and water bubbles rise.
    for _ in range(count):
        at = .011 + .173 * rng.random() ** 1.7 + (toe if rng.random() > .53 else 0)
        f = colour * rng.uniform(.35, 1.83)
        d = rng.uniform(.0009, .0036)
        a = rng.uniform(.03, .116) * np.exp(-at * 5.5)
        if kind == 'step_ice' and rng.random() > .72:
            d *= 3.4
            a *= 1.64
        elif kind == 'step_grass':
            d *= 1.7
            a *= .54
            at += rng.uniform(0, .04)
        elif kind == 'step_wet':
            f *= .55
            d *= 3.5
            at += rng.uniform(0, .07)
        start = secs(at)
        u = tt(min(secs(7 * d), n - start))
        bend = .96 if kind == 'step_wet' else -.14
        y[start:start + len(u)] += a * sweep(f * (1 + bend * (1 - np.exp(-u / d)))) * contact(u, .00023, d)
    return level(fade(y, .003, .03), -22, .68)


@sfx(2, True)
def beam():
    n = secs(2.0); t = tt(n)
    x = sum(np.sin(2 * np.pi * 110 * k * t + k * k) / k ** .8 for k in range(1, 22))
    am = 1 + .5 * np.sin(2 * np.pi * 31 * t) + .35 * np.sin(2 * np.pi * 47 * t)
    y = filt(np.tanh(x * am * .6), band(180, 3800, 1.5)) + noise(n, band(2500, 8500, 2), 3) * .16 * am + .5 * np.sin(2 * np.pi * 55 * t)
    return level(y, -21)

@sfx(4, True)
def jet():
    # Shared low pressure and a separate jet at each shoulder. Every layer is
    # periodic over the same interval, including the fluctuation of the valves.
    n = secs(3.0)
    t = tt(n)
    pressure = noise(n, band(53, 155, 2.5), 401)[:, None]
    burn = noise(n, band(155, 1450, 1.5, -.25), 402, True)
    air = noise(n, band(1650, 6800, 2.0), 403, True)
    flow = 1 + .08 * np.sin(2 * np.pi * 2 * t) + .067 * noise(n, band(4, 16), 404)
    return level((.75 * pressure + .62 * burn + .21 * air) * flow[:, None], -21, .72)


@sfx(2, True)
def breath():
    n = secs(4.6); t = tt(n)
    a = np.clip(np.sin(np.pi * np.clip((t - .15) / 1.55, 0, 1)), 0, 1) ** 1.3
    b = np.clip(np.sin(np.pi * np.clip((t - 2.15) / 1.9, 0, 1)), 0, 1) ** 1.6
    y = noise(n, band(500, 2300, 1.6), 21) * a * .8 + noise(n, band(260, 1300, 1.6), 22) * b
    return level(np.stack([y, y], -1), -27)

# ------------------------------------------------------------- ship

def turbine(n, base, seed, bright):
    t = tt(n); x = np.zeros(n); rng = np.random.default_rng(seed)
    T = n / SR
    for r, g in ((1, 1), (2, .5), (3.02, .4), (4.51, .22), (7.1, .14 * bright), (11.3, .08 * bright)):
        for d in (-.4, 0, .5):
            f = round((base * r + d * r) * T) / T
            x += g * np.sin(2 * np.pi * f * t + rng.random() * 6.28) / 3
    return x

@sfx(3, True)
def engine_low():
    n = secs(4.0)
    y = noise(n, band(38, 420, 1.3, -.7), 31, True) * .9 + turbine(n, 52, 3, .3)[:, None] * .55
    return level(y * (1 + .10 * noise(n, band(3, 11, 2), 33))[:, None], -18)

@sfx(3, True)
def engine_high():
    n = secs(4.0)
    y = noise(n, band(700, 5200, 1.3, -.3), 41, True) * .55 + filt(turbine(n, 410, 5, 1.0), band(300, 6000, 1))[:, None] * .22
    return level(y * (1 + .10 * noise(n, band(6, 22, 2), 43))[:, None], -21)

@sfx(3, True)
def drive():
    n = secs(8.0); t = tt(n)
    y = pad([(26, 1), (38, .9), (45, .5), (50, .35), (57, .22)], n, 9, 1.0, 51, None, 4200)
    s = 1 + .30 * np.sin(2 * np.pi * t * 6.0) * .6 + .2 * np.sin(2 * np.pi * t * .25)
    return level(y * s[:, None] + noise(n, band(1200, 6000, 1.5, -.4), 52, True) * .22 + noise(n, band(30, 110, 2), 53)[:, None] * .5, -18)

@sfx(2, True)
def cabin():
    n = secs(8.0); t = tt(n)
    y = noise(n, band(60, 360, 1.2, -.5), 61, True) + .16 * sum(np.sin(2 * np.pi * f * t) for f in (100, 120, 200.5, 300))[:, None] * (1 + .3 * np.sin(2 * np.pi * .125 * t))[:, None]
    return level(y, -26)

@sfx(3, True)
def rush():
    n = secs(6.0)
    y = noise(n, band(140, 1900, 1.1, -.45), 71, True)
    return level(y * (1 + .22 * noise(n, band(.4, 3.5, 2), 72))[:, None], -19)

@sfx()
def takeoff():
    n = secs(3.4); t = tt(n)
    e = np.clip(t / .9, 0, 1) ** 1.6 * np.clip((3.4 - t) / 1.7, 0, 1) ** 1.4
    y = noise(n, band(45, 700, 1.2, -.5), 81, True) * e[:, None] * 1.2 + noise(n, band(900, 5000, 1.4), 82, True) * (e ** 2)[:, None] * .35
    y += (sweep(48 + 130 * (t / 3.4) ** 1.7) * e * .55 + .22 * sweep(330 + 900 * (t / 3.4) ** 1.5) * e)[:, None]
    return peak(room(y, 1.4, .2), 0.85)

@sfx()
def spool():
    """The lift engines run up while the ship still stands on its legs."""
    n = secs(2.2); t = tt(n); u = t / t[-1]
    e = np.clip(t / 1.1, 0, 1) ** 1.8 * np.clip((2.2 - t) / .7, 0, 1) ** 1.2
    y = noise(n, band(60, 900, 1.2, -.4), 201, True) * e[:, None] * .8
    y += (sweep(140 + 620 * u ** 1.4) * .34 + sweep(281 + 1230 * u ** 1.4) * .16 + sweep(60 + 60 * u) * .5)[:, None] * e[:, None]
    y *= (1 + .3 * np.sin(2 * np.pi * 23 * t) * (1 - u))[:, None]
    return peak(room(y, .9, .2), .62)

@sfx()
def burn():
    """The main engines light."""
    y = mixdown(secs(2.6), (0, thump(1.6, 88, 30, .42, 11, .9, 30, 900), 1.3), (0, hiss(2.0, 180, 4200, 12, .012, 1.8), .55), (.01, noise(secs(1.8), band(40, 300, 1.2, -.5), 203) * np.exp(-tt(secs(1.8)) / .5), .5))
    return peak(np.tanh(peak(room(y, 1.4, .25), 1.5)), .8)

@sfx(3, True)
def lift():
    """The four jets that carry it near the ground."""
    n = secs(4.0)
    y = noise(n, band(120, 1700, 1.2, -.35), 205, True) + filt(turbine(n, 190, 9, .8), band(150, 3000, 1))[:, None] * .35
    return level(y * (1 + .14 * noise(n, band(5, 18, 2), 206))[:, None], -20)

@sfx()
def creak():
    """A hull that is squeezed."""
    y = np.zeros(secs(2.4)); rng = np.random.default_rng(208)
    for i in range(5):
        m = secs(rng.uniform(.25, .8)); u = tt(m); f = rng.uniform(70, 170)
        x = filt(np.sign(sweep(f * (1 + .35 * np.sin(np.pi * u / u[-1]) + .05 * noise(max(m, 2048), band(8, 40, 2), 210 + i)[:m]))), band(200, 1500, 1.2)) * np.hanning(m)
        k = secs(rng.uniform(0, 1.5)); y[k:k + m] += x * rng.uniform(.4, 1)
    return peak(room(y, 1.6, .35, damp=.4), .6)

@sfx()
def land_ship():
    y = mixdown(secs(1.7), (0, thump(1.0, 95, 34, .20, 4, .7, 40, 700), 1.3), (.02, metal(.9, 210, 7, .3), .5), (.12, hiss(1.2, 900, 6500, 8, .03, 1.0), .28), (.34, thump(.4, 120, 60, .06, 6, .6), .45))
    return peak(room(y, 1.0, .25), 0.8)

@sfx()
def gear():
    n = secs(.75); t = tt(n)
    m = filt(np.sign(np.sin(2 * np.pi * np.cumsum(120 + 80 * np.sin(np.pi * t / .75)) / SR)), band(200, 2200, 1.2)) * adsr(n, .05, 0, 1, .08)
    return peak(room(mixdown(secs(1.3), (0, m, .35), (0, hiss(.7, 1500, 6000, 9, .1, .3), .15), (.74, thump(.4, 170, 70, .07, 7, .8, 100, 1500), 1), (.74, metal(.5, 380, 9, .12), .5)), .6, .2), 0.6)

@sfx()
def impact():
    y = mixdown(secs(1.4), (0, thump(1.0, 130, 32, .22, 2, 1.0, 60, 2200), 1.4), (0, metal(1.1, 170, 3, .35, 18), .9), (0, hiss(.5, 700, 7000, 4, .001, .45), .5))
    return peak(np.tanh(peak(room(y, 1.0, .25), 1.7)), 0.66)

@sfx()
def drive_on():
    n = secs(1.6); t = tt(n); u = t / t[-1]
    rise = (sweep(70 + 900 * u ** 3) + .5 * sweep(141 + 1810 * u ** 3) + .3 * sweep(212 + 3600 * u ** 3)) * u ** 1.5 * np.clip((1.6 - t) / .02, 0, 1)
    suck = noise(n, band(400, 7000, 1.2), 91) * u ** 4 * .8
    y = mixdown(secs(4.2), (0, filt(rise, lp(5000)), .5), (0, suck, .6), (1.58, thump(1.8, 110, 27, .55, 5, .8, 30, 500), 1.7), (1.58, hiss(2.2, 200, 5000, 6, .002, 2.1), .6))
    return peak(np.tanh(peak(room(y, 2.2, .3), 1.6)), 0.85)

@sfx()
def drive_off():
    n = secs(1.3); t = tt(n); u = t / t[-1]
    y = mixdown(secs(2.6), (0, sweep(760 * np.exp(-t * 2.8) + 42) * (1 - u) ** .7, .5), (0, noise(n, band(300, 5000, 1.2), 92) * (1 - u) ** 2, .4), (.9, thump(1.3, 85, 30, .3, 8, .5, 30, 400), 1.2))
    return peak(room(y, 1.8, .3), 0.75)

@sfx()
def ring():
    y = mixdown(secs(1.3), (0, hiss(.4, 900, 7000, 3, .05, .3), .22), (0, bell(74, 1.1, .8, GLASS, .5), 1), (.03, bell(81, 1.1, .8, GLASS, .6), .8), (.03, synth(62, .6, .6, 8, .3), .5))
    return peak(room(y, 1.2, .3), 0.55)

# ------------------------------------------------------------- the relays and the gate

@sfx(4)
def node():
    y = mixdown(secs(2.4), (0, bell(62, 2.2, .8, ((1, 1, 1), (1.003, .5, 1), (2, .5, .7), (3, .22, .5), (4.02, .12, .3), (6.1, .05, .2)), 1.1, .004), 1), (0, bell(74, 1.4, .5, GLASS, .5), .4))
    return peak(room(y, 2.2, .4), 0.5)

@sfx()
def relay_start():
    n = secs(3.2)
    g = sum(bell(m, 3.2, .8, ((1, 1, 1), (1.48, .5, .7), (2.02, .45, .6), (2.9, .3, .4), (4.3, .15, .3)), 1.8, .01) * a for m, a in ((26, 1), (38, .8), (45, .4)))
    p = pad([(62, 1), (69, .7), (76, .6), (81, .4)], n, 12, 1.2, 95, CHOIR) * (np.clip(tt(n) / 1.4, 0, 1) ** 2 * np.clip((3.2 - tt(n)) / 1.4, 0, 1))[:, None]
    return peak(room(mixdown(n, (0, g, 1), (0, p, .22), (0, thump(1, 80, 30, .3, 3, .3), .8)), 2.6, .35), 0.8)

@sfx(4)
def relay_solved():
    n = secs(4.6)
    parts = [(.15 * i, bell(m, 3.5, .8, GLASS, 1.6), .8) for i, m in enumerate(MOTIF)]
    p = pad([(50, 1), (57, .8), (62, .7), (66, .5), (69, .5), (76, .35)], n, 16, 1.1, 97, CHOIR) * (np.clip((tt(n) - .4) / .8, 0, 1) * np.clip((4.6 - tt(n)) / 2.4, 0, 1))[:, None]
    return peak(room(mixdown(n, *parts, (0, p, .3), (.7, thump(1.5, 90, 36, .4, 4, .2), .8)), 3.0, .35), 0.8)

@sfx(4)
def shard():
    n = secs(5.4)
    parts = [(.34 * i, bell(m + 12, 3.5, .7, GLASS, 1.5), .55) for i, m in enumerate(MOTIF)] + [(.34 * i, felt(m, 3.5, .7), .9) for i, m in enumerate(MOTIF)]
    p = pad([(38, .8), (50, 1), (57, .8), (64, .5), (66, .5), (73, .3)], n, 18, 1.0, 99, CHOIR) * (np.clip(tt(n) / 1.6, 0, 1) * np.clip((5.4 - tt(n)) / 2.6, 0, 1))[:, None]
    return peak(room(mixdown(n, *parts, (0, p, .26)), 3.4, .4), 0.75)

@sfx(4)
def gate_open():
    n = secs(7.0); t = tt(n)
    y = pad([(26, 1), (33, .7), (38, .8)], n, 14, .9, 101, None, 1500) * (np.clip(t / 2.5, 0, 1) ** 1.5 * np.clip((7 - t) / 2.5, 0, 1))[:, None] * .5
    y += pad([(50, 1), (57, .9), (64, .7), (61 + 12, .5), (78, .4)], n, 20, 1.2, 102, CHOIR) * (np.clip((t - 1.8) / 2.6, 0, 1) ** 1.5 * np.clip((7 - t) / 2.4, 0, 1))[:, None] * .4
    r = sweep(30 + 40 * (t / 7) ** 2) * np.clip(t / 2, 0, 1) * np.clip((7 - t) / 2, 0, 1)
    y = mixdown(n, (0, y, 1), (0, r, .4), (3.4, thump(2.5, 75, 26, .7, 5, .5, 30, 300), 1.3), *[(3.5 + .22 * i, bell(m + 12, 3, .7, GLASS, 1.4), .4) for i, m in enumerate(MOTIF)])
    return peak(room(y, 3.5, .35), 0.85)

@sfx(4)
def gate_cross():
    n = secs(5.5); t = tt(n)
    w = noise(n, band(200, 9000, 1, -.2), 111, True) * (np.exp(-((t - .9) / .55) ** 2) + .25 * np.clip((5.5 - t) / 4.5, 0, 1) * np.clip(t, 0, 1))[:, None]
    p = pad([(50, 1), (57, 1), (62, .9), (66, .8), (69, .7), (76, .6), (81, .4)], n, 24, 1.3, 112, CHOIR) * (np.clip(t / 1.0, 0, 1) * np.clip((5.5 - t) / 3.2, 0, 1))[:, None]
    return peak(room(mixdown(n, (0, w, .5), (0, p, .5), (.75, thump(2.5, 95, 26, .7, 6, .6, 30, 300), 1.2)), 4.0, .4), 0.9)

@sfx(3, True)
def relay_hum():
    n = secs(6.0); t = tt(n)
    y = pad([(38, 1), (45, .6), (50, .5), (62, .3), (69, .2)], n, 5, .8, 121, None, 2600)
    return level(y * (1 + .35 * np.sin(2 * np.pi * t / 1.5))[:, None], -22)

# ------------------------------------------------------------- weather

@sfx(3, True)
def wind_earth():
    n = secs(14.0); t = tt(n)
    g = 1 + .45 * noise(n, band(.08, .5, 2), 131)
    y = noise(n, band(160, 1100, 1.2, -.4), 132, True) * g[:, None] * .7 + noise(n, band(2200, 7000, 1.5), 133, True) * (np.clip(g, .2, 3) ** 2)[:, None] * .11
    rng = np.random.default_rng(6)                              # a few birds and crickets, far away
    for i in range(9):
        a = rng.random() * 13.0; f = rng.uniform(2300, 3900); m = secs(.09); u = tt(m)
        for j in range(rng.integers(2, 6)):
            c = sweep(f * (1 + .18 * np.sin(np.pi * u / u[-1] * rng.uniform(.6, 2.0)))) * np.hanning(m) * .055
            k = (secs(a + j * .13) + np.arange(m)) % n
            y[k, 0] += c * rng.uniform(.2, 1); y[k, 1] += c * rng.uniform(.2, 1)
    cr = np.sin(2 * np.pi * 4350 * t) * np.clip(np.sin(2 * np.pi * 28 * t), 0, 1) ** 2 * np.clip(np.sin(2 * np.pi * t * (10 / 14.0)) * 3, 0, 1)
    y += cr[:, None] * np.array([.012, .006])
    return level(y, -25)

@sfx(3, True)
def wind_thin():
    n = secs(12.0)
    g = 1 + .5 * noise(n, band(.08, .6, 2), 141)
    y = noise(n, band(420, 1500, 1.8, -.1), 142, True) * g[:, None] + noise(n, band(70, 260, 1.5), 143, True) * .5
    w = noise(n, lambda f: np.exp(-0.5 * ((f - 640) / 26) ** 2) + .5 * np.exp(-0.5 * ((f - 905) / 30) ** 2), 144, True) * np.clip(g - 1, 0, 2)[:, None] * .7
    return level(y + w, -25)

@sfx(3, True)
def wind_deep():
    n = secs(12.0)
    g = 1 + .4 * noise(n, band(.06, .4, 2), 151)
    y = noise(n, band(45, 420, 1.2, -.5), 152, True) * g[:, None] + noise(n, band(500, 1700, 1.5), 153, True) * .16
    return level(y, -22)

@sfx(3, True)
def wind_high():
    """The jet stream over the cloud tops, and a deck that sings in it."""
    n = secs(14.0)
    g = 1 + .45 * noise(n, band(.07, .45, 2), 221)
    y = noise(n, band(90, 900, 1.2, -.45), 222, True) * g[:, None] + noise(n, band(1500, 5200, 1.5), 223, True) * (np.clip(g, .2, 3) ** 2)[:, None] * .10
    w = noise(n, lambda f: np.exp(-0.5 * ((f - 311) / 9) ** 2) + .6 * np.exp(-0.5 * ((f - 466) / 12) ** 2) + .35 * np.exp(-0.5 * ((f - 698) / 16) ** 2), 224, True) * np.clip(g - .9, 0, 2)[:, None] * .55
    return level(y + w, -23)

@sfx(3, True)
def rumble():
    n = secs(12.0); rng = np.random.default_rng(9)
    y = noise(n, band(22, 120, 1.5, -.4), 161, True) * (1 + .55 * noise(n, band(.1, .8, 2), 162))[:, None]
    for i in range(7):
        m = secs(1.6); x = noise(secs(2), band(40, 500, 1.2, -.6), 170 + i)[:m] * decay(m, .4, .03) * rng.uniform(.3, 1)
        k = (secs(rng.random() * 12) + np.arange(m)) % n
        y[k] += x[:, None] * np.array([rng.uniform(.4, 1), rng.uniform(.4, 1)])
    return level(y, -20)

@sfx(3, True)
def hum_ice():
    n = secs(14.0); t = tt(n); rng = np.random.default_rng(12)
    y = pad([(40, .7), (52, .6), (59, .5), (71, .22), (78, .12)], n, 8, .6, 181, None, 2200) * (.7 + .3 * np.sin(2 * np.pi * t / 14))[:, None]
    for i in range(8):                                          # the ice talking, kilometres below
        m = secs(1.4); u = tt(m); f = rng.uniform(160, 520)
        x = sweep(f * (1 + rng.uniform(1.0, 2.5) * np.exp(-u * 22))) * np.exp(-u / .22) * rng.uniform(.3, 1.0)
        k = (secs(rng.random() * 14) + np.arange(m)) % n
        y[k] += x[:, None] * np.array([rng.uniform(.3, 1), rng.uniform(.3, 1)])
    y = y + wet(y, ir(4.0, 7, .5), True) * .25
    return level(y, -24)


def encode(p, y, q):
    ch = 2 if y.ndim == 2 else 1
    raw = (np.clip(y, -1, 1).astype('<f4')).tobytes()
    subprocess.run(['ffmpeg', '-y', '-v', 'error', '-f', 'f32le', '-ar', str(SR), '-ac', str(ch), '-i', '-', '-c:a', 'libvorbis', '-q:a', str(q), '-map_metadata', '-1', '-fflags', '+bitexact', '-flags:a', '+bitexact', p], input=raw, check=True)


def seam(p, ch):
    """How far the signal jumps where the encoded loop starts again, over the 99.9th percentile of such steps inside.
    Steps below 1/2000 of full scale cannot be heard in any sound."""
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', p, '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    y = np.frombuffer(raw, '<f4').reshape(-1, ch)
    bend = lambda a: np.abs(a[2:-1] - a[1:-2] - (a[1:-2] - a[:-3] + a[3:] - a[2:-1]) / 2).max(1)
    return float(bend(np.concatenate([y[-2:], y[:2]]))[0] / max(np.quantile(bend(y), .999), .001))


def write(name, y, q, loop):
    os.makedirs(OUT, exist_ok=True)
    y = np.asarray(y)
    if not loop:
        y = fade(y, .0006, min(.03, len(y) / SR * .2))
    y = y - y.mean(0)
    ch = 2 if y.ndim == 2 else 1
    p = os.path.join(OUT, name + '.ogg')
    encode(p, y, q)
    j = back = 0
    if loop:
        # The encoder treats end and start each on its own, and that can click. The sound is a perfect loop, so
        # the file may start anywhere: a little earlier, until both ends meet.
        tries = [(seam(p, ch), 0)]
        while tries[-1][0] > .5 and len(tries) < 400:
            encode(p, np.roll(y, secs(len(tries) * .013), axis=0), q)
            tries.append((seam(p, ch), len(tries)))
        j, back = min(tries)
        if back != tries[-1][1]:
            encode(p, np.roll(y, secs(back * .013), axis=0), q)
    r = np.sqrt(np.mean(y ** 2))
    print('%-14s %5.2f s  %d ch  rms %5.1f dB  peak %4.2f  %s %4d kB' % (name, len(y) / SR, ch, 20 * np.log10(r + 1e-9), np.abs(y).max(), 'seam %.2f, %3d ms earlier' % (j, back * 13) if loop else '', os.path.getsize(p) // 1024), flush=True)


if __name__ == '__main__':
    want = sys.argv[1:] or list(ALL)
    for k in want:
        f, q, loop = ALL[k]
        if k.startswith('step_'):
            for v in range(3):
                write('%s%d' % (k, v), step(k, v), q, False)
        else:
            write(k, f(), q, loop)
