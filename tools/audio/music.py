#!/usr/bin/env python3
"""The score. Every piece is a loop, in D, built around the five notes of the Signal (D A E C# F#).
usage: music.py [title earth space ice dust clouds relay expedition ending]"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
from synth import *
from sfx import write, thump, MOTIF, band, noise, hiss

TRACKS = {}


def track(f):
    TRACKS[f.__name__] = f
    return f


def swell(n, a, r):
    t = tt(n); T = n / SR
    return (np.sin(np.clip(t / a, 0, 1) * np.pi / 2) ** 2 * np.sin(np.clip((T - t) / r, 0, 1) * np.pi / 2) ** 2)[:, None]


def chords(s, prog, length, gain, rev=0.45, over=2.6, **kw):
    """Pads that melt into each other."""
    for i, notes in enumerate(prog):
        n = secs(length + over)
        g = [(m, 1.0 / (1 + 0.16 * j)) for j, m in enumerate(notes)]
        s.add(i * length - over * .4, pad(g, n, seed=300 + i * 7 + len(prog), **kw) * swell(n, over * .95, over * .95), gain, 0, rev)


def bass(s, at, m, dur, gain=.3):
    n = secs(dur); t = tt(n); f = hz(m)
    x = np.sin(2 * np.pi * f * t) + .28 * np.sin(4 * np.pi * f * t + .4) + .08 * np.sin(6 * np.pi * f * t)
    s.add(at, np.tanh(x * .9) * adsr(n, .06, dur * .5, .6, dur * .3), gain, 0, .08)


def melody(s, beat, start, notes, voice, gain, pan=0.0, rev=.5, dly=.25, hold=3.6, vel=.7, seed=0):
    rng = np.random.default_rng(seed)
    for b, m in notes:
        v = vel * rng.uniform(.86, 1.08)
        s.add((start + b) * beat + rng.uniform(-.012, .012), voice(m, hold, v), gain, pan + rng.uniform(-.12, .12), rev, dly)


SIGNAL = [(0, 62), (1, 69), (2, 76), (3.5, 73), (4.5, 78)]
up = lambda ph, k: [(b, m + k) for b, m in ph]
soft = lambda m, d, v: felt(m, d, v)
glass = lambda m, d, v: bell(m, d, v, GLASS, 1.8, .006)
nylon = lambda m, d, v: string(m, d, v)


@track
def title():
    beat = 1.0; s = Song(64)
    prog = [[50, 57, 61, 64, 66], [47, 54, 57, 62, 64], [43, 55, 59, 62, 66, 73], [45, 52, 57, 59, 62, 66],
            [42, 57, 62, 64, 66, 73], [43, 55, 59, 62, 69], [40, 52, 55, 59, 62, 66], [45, 57, 62, 64, 69]]
    chords(s, prog, 8, .115, cents=20, bright=.75, top=5200)
    chords(s, [[p[-2] + 12, p[-1] + 12] for p in prog], 8, .030, .7, cents=30, bright=.9, formant=CHOIR)
    for i, r in enumerate([26, 35, 31, 33, 30, 31, 28, 33]):
        bass(s, i * 8, r, 7.6, .20)
    melody(s, beat, 0, SIGNAL, soft, .42, -.1)
    melody(s, beat, 9, [(0, 74), (1.5, 73), (3, 69), (4.5, 66)], soft, .34, -.1, seed=1)
    melody(s, beat, 16, SIGNAL, soft, .42, -.1, seed=2)
    melody(s, beat, 25, [(0, 81), (1, 78), (2.5, 76), (4, 74), (5, 76)], soft, .33, -.1, seed=3)
    melody(s, beat, 32, up(SIGNAL, 12), glass, .20, .3, .7, .4, seed=4)
    melody(s, beat, 32, SIGNAL, soft, .40, -.1, seed=5)
    melody(s, beat, 41, [(0, 71), (1.5, 74), (3, 78), (4.5, 81)], soft, .34, -.1, seed=6)
    melody(s, beat, 48, [(0, 79), (1, 78), (2, 74), (3.5, 71), (4.5, 66)], soft, .36, -.1, seed=7)
    melody(s, beat, 56, [(0, 69), (2, 74), (4, 73), (6, 69)], soft, .32, -.1, seed=8)
    s.delay(.75, .42)
    return s.mix(5.0, .55, rms=-21)


@track
def earth():
    beat = 60 / 76.0; bar = beat * 4; s = Song(bar * 16)
    prog = [[50, 57, 62, 64, 66], [49, 57, 61, 64, 69], [47, 54, 62, 66, 69], [43, 55, 59, 62, 66], [42, 57, 62, 66, 69], [43, 55, 59, 64, 67], [40, 55, 59, 62, 66], [45, 57, 61, 64, 69]] * 2
    chords(s, prog, bar, .075, cents=22, bright=.6, top=4200, over=1.6)
    rng = np.random.default_rng(3)
    for i, p in enumerate(prog):
        c = [m for m in p[1:]]
        pat = [p[0] + (12 if p[0] < 47 else 0), c[0], c[2], c[1], c[3], c[2], c[1] + 12, c[2]]
        for k, m in enumerate(pat):
            if k in (3, 6) and rng.random() < .28:
                continue
            s.add(i * bar + k * beat / 2 + rng.uniform(-.01, .012), string(m, 2.4, rng.uniform(.42, .72) * (1.15 if k == 0 else 1), seed=i * 8 + k), .30, -.28 + .1 * (k % 4), .30, .10)
        bass(s, i * bar, p[0] - (12 if p[0] > 45 else 0), bar * .95, .13)
    melody(s, beat, 0, SIGNAL, glass, .16, .25, .65, .35)
    melody(s, beat, 17, [(0, 78), (1.5, 76), (3, 74), (5, 71), (6, 74)], soft, .24, .15, seed=2)
    melody(s, beat, 32, up(SIGNAL, 0), soft, .28, .15, seed=3)
    melody(s, beat, 48, [(0, 81), (1, 78), (2, 74), (4, 76), (6, 73), (8, 74)], soft, .24, .15, seed=4)
    s.delay(beat * .75, .36)
    return s.mix(3.2, .45, rms=-22)


@track
def space():
    beat = 60 / 92.0; bar = beat * 4; s = Song(bar * 24)
    prog = [[47, 54, 59, 62, 66], [43, 55, 59, 62, 66], [50, 57, 62, 64, 69], [45, 57, 61, 64, 69]] * 3
    chords(s, prog, bar * 2, .100, cents=18, bright=.7, top=4600)
    rng = np.random.default_rng(5)
    for i, p in enumerate(prog):
        c = p[1:]
        for k in range(32):
            if k % 16 in (7, 15) or rng.random() < .10:
                continue
            m = [c[0], c[1], c[2], c[3], c[1] + 12, c[3], c[2], c[1]][k % 8] + (12 if i >= 4 and k % 8 == 4 else 0)
            lift = .5 + .5 * np.sin(2 * np.pi * (i * 32 + k) / (32 * 6.0) - 1.2)
            s.add(i * bar * 2 + k * beat / 4, synth(m, .5, rng.uniform(.4, .75) * (1.2 if k % 4 == 0 else 1), 4 + 7 * lift, .15 + .1 * lift), .17 + .07 * lift, .55 * np.sin(k * 1.3 + i), .35, .30)
        for k in range(16):
            s.add(i * bar * 2 + k * beat / 2, synth(p[0] - 12 + (12 if p[0] < 45 else 0), .4, .8, 4, .22), .20 * (1 if k % 2 == 0 else .6), 0, .08)
        for k in range(4):
            s.add(i * bar * 2 + k * beat * 2, thump(.5, 95, 40, .13, 3, .06, 60, 300), .20, 0, .15)
    melody(s, beat, 32, SIGNAL, glass, .20, .2, .7, .45, seed=2)
    melody(s, beat, 48, [(0, 78), (3, 76), (6, 74), (8, 69), (11, 73)], glass, .17, -.2, .7, .45, seed=3)
    melody(s, beat, 64, up(SIGNAL, 12), glass, .15, .2, .7, .45, seed=4)
    s.delay(beat * .75, .46, 3200)
    return s.mix(3.6, .42, rms=-21)


@track
def ice():
    s = Song(72)
    prog = [[40, 52, 59, 66, 73], [43, 50, 59, 62, 69, 73], [38, 50, 57, 64, 69, 73], [35, 47, 54, 61, 66, 69]]
    chords(s, prog, 18, .11, .55, 5.0, cents=12, bright=.45, top=3000)
    chords(s, [[m + 24 for m in p[-3:]] for p in prog], 18, .022, .85, 6.0, cents=10, bright=.6, top=9000)
    rng = np.random.default_rng(11)
    scale = [62, 64, 66, 69, 71, 73, 74, 76, 78, 81, 83, 85, 86, 88]
    t = 1.5
    while t < 70:
        k = rng.integers(3, len(scale))
        for j in range(rng.integers(1, 4)):
            m = scale[max(0, min(len(scale) - 1, k + rng.integers(-3, 4)))]
            s.add(t + j * rng.uniform(.22, .7), glass(m + (12 if rng.random() < .3 else 0), 5, rng.uniform(.3, .75)), .20, rng.uniform(-.7, .7), .85, .35)
        t += rng.uniform(3.0, 6.4)
    melody(s, 1.4, 14, SIGNAL, glass, .20, 0, .85, .3, 5)
    melody(s, 1.4, 38, up(SIGNAL, -12), soft, .26, 0, .7, .3, 5, .5, seed=5)
    for i, r in enumerate([28, 31, 26, 35]):
        bass(s, i * 18 + 1, r, 15, .13)
    s.delay(1.05, .5, 3800)
    return s.mix(7.0, .75, damp=.35, rms=-23)


@track
def dust():
    beat = 60 / 66.0; bar = beat * 4; s = Song(bar * 20)
    drone = [(26, 1), (33, .5), (38, .8), (45, .3), (50, .15)]
    s.dry += pad(drone, s.n, 9, .7, 401, None, 1700) * .13 * (1 + .25 * np.sin(2 * np.pi * tt(s.n) / (s.n / SR) * 3))[:, None]
    prog = [[50, 57, 62, 65], [50, 58, 63, 67], [48, 55, 63, 67], [50, 57, 60, 65], [46, 53, 62, 65]]
    chords(s, prog, bar * 4, .075, .5, 4.0, cents=16, bright=.55, top=2600)
    rng = np.random.default_rng(21)
    ph = [[(0, 50), (1.5, 57), (2, 60), (3, 57)], [(0, 51), (1, 58), (2.5, 57)], [(0, 48), (1.5, 55), (2, 60), (3.5, 63)], [(0, 50), (.5, 53), (2, 57), (3, 60)]]
    for b in range(20):
        if b % 5 == 4:
            continue
        for q, m in ph[(b * 3 + b // 5) % 4]:
            s.add(b * bar + q * beat + rng.uniform(-.015, .015), string(m - 12, 3.4, rng.uniform(.5, .8), .5, 2.8, b, 1500), .42, -.15, .35, .14)
        for q in range(8):
            if rng.random() < .75:
                x = noise(4096, band(3000, 9000, 1.6), 500 + b * 8 + q)[:secs(.07)]
                s.add(b * bar + q * beat / 2 + (.03 if q % 2 else 0), x * decay(len(x), .018, .006), .020 * (1.4 if q % 4 == 2 else .8), .45, .3)
        if b % 2 == 0:
            s.add(b * bar, thump(1.0, 74, 38, .26, 4, .10, 40, 250), .34, 0, .3)
            s.add(b * bar + beat * 2.5, thump(.7, 88, 46, .16, 5, .10, 40, 300), .17, .1, .3)
    melody(s, beat, 32, [(0, 74), (2, 77), (3, 75), (6, 72), (8, 69)], glass, .11, .3, .8, .4, 5, seed=3)
    melody(s, beat, 64, [(0, 62), (1, 69), (2, 75), (3.5, 72), (4.5, 77)], glass, .13, -.2, .8, .4, 5, seed=4)
    s.delay(beat * .75, .45, 1900)
    return s.mix(4.6, .5, rms=-22)


@track
def clouds():
    """Over the giants: hardly any ground under the music either."""
    s = Song(80)
    prog = [[38, 50, 57, 64, 66, 73], [43, 50, 59, 66, 69, 74], [40, 47, 59, 62, 66, 74], [45, 52, 57, 64, 71, 73], [35, 50, 57, 62, 66, 73]]
    chords(s, prog, 16, .10, .6, 6.0, cents=22, bright=.6, top=4200)
    chords(s, [[p[-3] + 12, p[-2] + 12, p[-1] + 12] for p in prog], 16, .034, .85, 7.0, cents=34, bright=.95, formant=CHOIR)
    for i, r in enumerate([26, 31, 28, 33, 23]):
        bass(s, i * 16 + .5, r, 14.5, .20)
        s.add(i * 16, thump(3.0, 62, 30, .7, 31 + i, .08, 25, 200), .30, 0, .55)
    melody(s, 1.6, 2.5, SIGNAL, soft, .30, -.15, .75, .35, 5, .55, seed=1)
    melody(s, 1.6, 13, [(0, 78), (2, 81), (3.5, 76), (6, 74)], glass, .15, .3, .85, .45, 6, seed=2)
    melody(s, 1.6, 22.5, [(0, 66), (1.5, 69), (3, 74), (5, 73)], soft, .28, -.15, .75, .35, 5, .55, seed=3)
    melody(s, 1.6, 32.5, up(SIGNAL, 12), glass, .15, .25, .85, .45, 6, seed=4)
    melody(s, 1.6, 41, [(0, 73), (2, 71), (3.5, 66), (5.5, 62)], soft, .26, -.1, .75, .35, 5, .5, seed=5)
    s.delay(1.2, .5, 3400)
    return s.mix(8.0, .7, damp=.4, rms=-22)


@track
def relay():
    beat = 60 / 124.0; bar = beat * 4; s = Song(bar * 16)
    prog = [[50, 57, 62, 64], [50, 57, 61, 66], [47, 57, 62, 66], [43, 57, 62, 66]]
    chords(s, prog, bar * 4, .085, cents=16, bright=.95, top=5200, over=1.6)
    rng = np.random.default_rng(7)
    for i in range(16):
        r = [38, 38, 35, 31][i // 4]
        line = [62, 69, 74, 76, 74, 69, 73, 78] if i % 2 == 0 else [62, 69, 76, 73, 78, 76, 73, 69]
        for k in range(16):
            m = line[k % 8] - (12 if k % 4 == 3 else 0)
            s.add(i * bar + k * beat / 4, synth(m, .3, rng.uniform(.5, .8) * (1.25 if k % 4 == 0 else .85), 5 + 5 * (i / 15.0), .10 + .05 * (i / 15.0)), .22, .5 * (-1) ** k, .3, .22)
        for k in range(8):
            s.add(i * bar + k * beat / 2, synth(r, .3, .9, 5, .16), .28 * (1 if k % 2 == 0 else .75), 0, .05)
        for k in range(4):
            s.add(i * bar + k * beat, thump(.35, 120, 45, .085, 3, .15, 60, 500), .42 if k % 2 == 0 else .26, 0, .1)
            x = noise(4096, band(4000, 11000, 1.6), 600 + k)[:secs(.06)]
            s.add(i * bar + (k + .5) * beat, x * decay(len(x), .013, .002), .030, .3, .2)
    s.delay(beat * .75, .4, 3000)
    return s.mix(2.2, .32, rms=-19)


@track
def expedition():
    """A quiet 5/4 loop for following a transmission on foot."""
    s = Song(40)
    prog = [[40, 47, 54, 62, 67], [43, 50, 59, 64, 69],
            [35, 47, 54, 61, 62], [38, 45, 52, 59, 64]]
    chords(s, prog, 10, .11, .58, 3.7, cents=13, bright=.45, top=2700)
    for bar, note in enumerate([28, 31, 35, 26]):
        bass(s, bar * 10 + .32, note, 8.4, .15)
        for j, at in enumerate([0, 3, 5.5, 8]):
            s.add(bar*10 + at, thump(.7, 102, 54, .11, 180+bar*4+j, .065, 80, 310),
                  .09 if j == 0 else .045, 0, .26)
    melody(s, 1, .5, [(0, 71), (1.75, 66), (2.5, 67), (5.5, 62), (7, 64),
                      (10.5, 69), (12, 67), (15.25, 59), (16, 64)], soft, .32, -.22, .54, .24, 4, .66, 12)
    melody(s, 1, 8, [(0, 78), (3.25, 76), (6, 74), (12, 73), (14.5, 78),
                     (16, 71), (23, 76), (26, 74)], glass, .125, .33, .75, .39, 4.9, .52, 13)
    melody(s, 1, 21, [(0, 54), (1, 59), (1.5, 62), (3.25, 66), (6.75, 61),
                      (10, 57), (13, 64), (14.25, 62), (16.5, 59)], nylon, .18, -.12, .48, .22, 3.1, .61, 14)
    s.delay(.75, .40, 2800)
    return s.mix(5.8, .58, damp=.46, rms=-22)


@track
def ending():
    beat = 1.0; s = Song(96)
    prog = [[50, 57, 61, 64, 66], [47, 54, 57, 62, 64], [43, 55, 59, 62, 66, 73], [45, 52, 57, 62, 64], [42, 57, 62, 64, 66, 73], [43, 55, 59, 62, 69], [40, 52, 55, 59, 62, 66], [45, 57, 61, 64, 69],
            [43, 55, 59, 62, 66, 74], [42, 54, 57, 62, 66, 69], [40, 52, 59, 62, 67, 74], [38, 50, 57, 62, 66, 69, 76]]
    chords(s, prog, 8, .105, cents=22, bright=.85, top=6000)
    chords(s, [[m + 12 for m in p[-3:]] for p in prog], 8, .050, .7, cents=34, bright=1.0, formant=CHOIR)
    chords(s, [[p[1], p[2], p[3]] for p in prog], 8, .050, .5, cents=40, bright=1.0, formant=CHOIR)
    for i, r in enumerate([26, 35, 31, 33, 30, 31, 28, 33, 31, 30, 28, 26]):
        bass(s, i * 8, r, 7.8, .22)
        if i % 2 == 0:
            s.add(i * 8, thump(2.2, 70, 34, .5, 7, .12, 30, 260), .32, 0, .4)
        c = prog[i][-4:]
        for k in range(16):
            if i < 4 and k % 2:
                continue
            s.add(i * 8 + k * .5, string(c[(k * 3) % 4] + 12 * (k % 4 == 3), 2.6, .45 + .15 * (k % 4 == 0), seed=i * 16 + k), .15, .5 * np.sin(k * 2.1), .45, .2)
    for a, k, v, g in ((0, 0, soft, .42), (16, 0, soft, .44), (32, 12, glass, .22), (32, 0, soft, .44), (48, 12, soft, .30), (64, 0, soft, .46), (64, 12, glass, .24), (80, 12, glass, .22), (80, 0, soft, .42)):
        melody(s, beat, a, up(SIGNAL, k), v, g, -.1 if v is soft else .3, .55, .3, seed=a + k)
    melody(s, beat, 9, [(0, 74), (1.5, 73), (3, 69), (4.5, 66)], soft, .34, seed=1)
    melody(s, beat, 25, [(0, 81), (1, 78), (2.5, 76), (4, 74), (5, 76)], soft, .35, seed=3)
    melody(s, beat, 41, [(0, 71), (1.5, 74), (3, 78), (4.5, 81)], soft, .36, seed=6)
    melody(s, beat, 57, [(0, 81), (1, 83), (2, 81), (3.5, 78), (4.5, 76)], soft, .36, seed=7)
    melody(s, beat, 73, [(0, 86), (1.5, 85), (3, 81), (4.5, 78), (6, 74)], soft, .34, seed=8)
    s.delay(.75, .4)
    return s.mix(5.5, .55, rms=-20)


if __name__ == '__main__':
    for k in sys.argv[1:] or list(TRACKS):
        write('music_' + k, TRACKS[k](), 3, True)
