"""The open service deck and broken cargo truss of the freighter Meridian."""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import cyl, export, reset
from dock_parts import (band, bar, coat, finish, label, modules, panel,
                        gold, graphite, ice, metal, porcelain, rubber, saffron, solar, white)

reset()
out = sys.argv[-1]
rust = (.62, .22, .13)
teal = (.10, .46, .48)
red = (1., .16, .07)
rng = random.Random(1701)

# A long broken keel. One of the two radiator booms has torn away at its root.
panel((32, 148, 14), (0, 54, -10), metal, 3)
panel((46, 72, 11), (0, 77, -4), graphite, 2)
for side in (-1, 1):
    for i in range(4):
        x = side * (12 + 15*(i % 2))
        z = (i//2)*16 + 2
        panel((14, 61, 15.4), (x, 78, z), (rust, porcelain, teal, gold)[(i+side) % 4], 1.2)
        for y in range(50, 109, 8):
            panel((14.4, 1, 15.78), (x, y, z), graphite, .5)
        for j in range(5):
            panel((.65, .36, 11.5), (x + (j-2)*2.3, 47.4, z), graphite, .13)
    for x in (11, 26):
        coat(cyl('drive', 7, 31, (x*side, 120, -5), 'Y', 24, .4, 5), metal)
        for y in (113, 118, 123):
            band('Y', (side*x, y, -5), 7.3, 1.5, 2, rubber)
    panel((34, 13, 11), (side*31, 69, -7), rust, 2)
    for j in range(4):
        panel((1.1, 104, 1.1), (side*35, 63, j*6.8), metal)
    for i in range(7):
        y = 15 + i*15
        bar((side*35, y, 0), (side*35, y+15, 21), .59, gold)
        bar((side*35, y, 21), (side*35, y+15, 0), .59, gold)
        panel((1.8, 2, 24), (side*35, y, 10), graphite, .3)
    length = 108 if side < 0 else 38
    panel((length, 4, 4), (side*(28+length/2), 79, 11), porcelain, .6)
    for j in range(5 if side < 0 else 1):
        x = side * (52 + j*18)
        for sign in (-1, 1):
            panel((16.5, 1.1, 37), (x, 79, 11+sign*22), metal, .4)
            for k in range(5):
                panel((15.9, 1.3, 6.85), (x, 79, 11+sign*(7.5+k*7.2)), solar)
            panel((.42, 1.5, 37), (x, 79, 11+sign*22), gold)
# Bridge, broken starboard array and a frozen spray of torn panels.
panel((18, 31, 53), (0, 85, 24), porcelain, 2.1)
panel((42, 17, 13), (0, 77, 50), graphite, 2.6)
panel((41, 15.5, 2), (0, 77, 56), rust, .8)
for i in range(-6, 7):
    panel((2.4, .45, 3.2), (i*2.9, 68.35, 51), gold if i % 4 == 0 else rubber, .1, .66 if i % 4 == 0 else 0)
for x in (-16, -9, 11):
    bar((x, 77, 56), (x, 77, 68+abs(x)), .42, metal)
    panel((.9, .9, 1.3), (x, 77, 68+abs(x)), red, light=2)
panel((38, 2, 68), (97, 85, 4), solar, .55, rot=(.42, .52, -.23))
for i in range(58):
    x = rng.uniform(58, 154)
    p = (x, rng.uniform(46, 113), rng.uniform(-51, 58))
    panel((rng.uniform(.6, 5), .7, rng.uniform(1, 11)), p, rng.choice((solar, metal, porcelain, rust)),
          .13, rot=tuple(rng.uniform(-2, 2) for _ in range(3)))
finish('Hull', 8)

# The docking circle is a traffic marking painted onto the freight lift.
panel((39, 60, 2), (0, 11, -1.01), graphite, .4)
for r, c, w in ((14, saffron, .43), (12, white, .08), (9.3, metal, .35)):
    band('Z', (0, 0, .002), r, .02, w, c, .85 if c == white else 0)
for i in range(20):
    a = i * math.tau / 20
    panel((1.7, .42, .044), (15.3*math.cos(a), 15.3*math.sin(a), 0), gold, light=1.4, rot=(0, 0, a))
for side in (-1, 1):
    for y in (0, 25):
        panel((13, 24, 8), (side*26, y, 2), teal if y else rust, 1.3)
        for k in range(-5, 6):
            panel((.6, 1.2, 6.3), (side*19.47, y+k*2, 2), graphite, .15)
    panel((1.28, 58, 1.36), (side*19, 11, .44), graphite, .12)
    for y in range(-16, 40, 4):
        panel((.5, 1.45, .11), (side*18.85, y, 1.15), gold, light=1.5)
    for y in (-18.4, 40):
        panel((19, .6, 1.12), (side*9.5, y, .48), metal, .15)
    for i in range(9):
        panel((.2, 1.22, .04), (side*2.9, 14+i*1.65, 0), ice, light=1.05)
    for i in range(5):
        panel((17, .055, .02), (side*9, 16+i*3.4, 0), rubber)
    panel((7.4, .95, 8.7), (side*14.6, 35, 4.25), rust, .22)
    for i in range(8):
        panel((.5, 1.35, 7.2), (side*(11.4+i*.9), 35, 4.4), metal, .11)
panel((23, 1.8, 9), (0, 35.1, 4.4), graphite, .4)
panel((22, .4, 2.55), (0, 34.1, 6.9), rubber, .08)
label('M E R I D I A N', (0, 33.86, 6.94), 1.84, white)
for side in (-1, 1):
    panel((9.3, .26, .13), (side*5.4, 33.82, 5.43), ice, light=1.7)
# A battered registry panel by the freight lift.
panel((3.6, 1.35, 1.02), (0, 18, .5), rust, .16)
panel((3.35, .21, 1.23), (0, 18.1, 1.42), rubber, .055)
for side in (-1, 1):
    panel((.13, .21, 1.32), (side*1.68, 18.04, 1.4), metal, .035)
    panel((.45, .28, .74), (side*1.39, 17.93, .6), graphite, .05)
for i in range(8):
    panel((.16, .038, .15), (-1+i*.28, 17.92, .49), gold, rot=(0, .45, 0))
for i in range(4):
    panel((.07, .047, .67), (1.04+i*.13, 17.95, 1.67-i*.08), graphite, rot=(0, .47, 0))
label('MH - 17', (0, 17.97, 1.58), .58, gold)
label('FLIGHT   RECORD', (0, 17.97, 1.14), .22, white)
for side in (-1, 1):
    x = side * 6
    safe = side == 1
    color = ice if safe else red
    panel((6.8, 1.6, 4.94), (x, 33.45, 2.48), metal, .23)
    panel((6, .35, 4.42), (x, 32.6, 2.28), rubber, .08)
    label('B   /   0 kPa' if safe else 'A   /   98 kPa', (x, 32.37, 3.86), .68, color)
    for d in (-1, 1):
        panel((.26, .46, 3.12), (x+d*2.4, 32.32, 1.77), graphite, .05)
        for j in range(5):
            panel((.22, .08, .32), (x+d*2.4, 32.06, .72+.52*j), color if not safe else metal, light=1.3 if not safe else 0)
    for j in range(6):
        panel((.24, 1.16, .05), (x+1.3, 22+j*1.7, .012), color, light=1)
    if not safe:
        panel((4, .45, 2.86), (x, 32.27, 1.75), rust, .15)
        label('SEALED', (x, 32, 1.76), .6, white)
    else:
        panel((3.4, .48, .23), (x, 32.16, .83), graphite, .08)
        label('R  /  17', (x, 32.38, 2.86), .31, metal)
finish('Deck', 2)

# The hatch slides up as its last retaining bolt gives way.
panel((4, .33, 2.86), (6, 31.66, 1.75), teal, .14)
label('VENTED', (6, 31.45, 1.76), .58, white)
for sign in (-1, 1):
    panel((.19, .14, 2.5), (6+sign*1.72, 31.46, 1.76), metal)
panel((3.66, .08, .08), (6, 31.44, 1.02), saffron, light=1.4)
finish('Hatch', 1)
# Origin on the first fastener. Local X scale records the length of the cut.
panel((3.6, .05, .085), (1.8, 0, 0), white, light=1.8)
finish('Seam', .1)
panel((2.12, .33, 1.35), (6, 32.1, 1.73), gold, .15)
for i in range(6):
    panel((.19, .24, 1), (5.3+i*.28, 31.85, 1.73), graphite, .04)
panel((1.82, .1, .26), (6, 31.69, 1.73), ice, light=1.7)
finish('Relay', 1)
export(os.path.join(out, 'meridian.glb'), modules)
