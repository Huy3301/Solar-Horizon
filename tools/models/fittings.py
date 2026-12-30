"""Visible equipment for S.V. Horizon. Run with the same Blender as ship.py, passing the models directory."""
import os
import sys
import math

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lib import bake_vertex_ao, box, export, join, lathe, paint, reset, tube, xform

reset()
dark = (0.135, 0.16, 0.20)
alloy = (0.51, 0.55, 0.62)
porcelain = (0.86, 0.87, 0.88)
stripe = (0.96, 0.43, 0.10)
ice = (0.28, 0.86, 1.0)
parts = []


def fit(tier, piece, col):
    paint(piece, col, 0.29 if col == alloy else 0.46, 0.76 if col == alloy else 0.2,
          2.5 if col == ice else 0)
    # UV0 records the unlock and whether this face takes the player's paint.
    for loop in piece.data.uv_layers['UVMap'].data:
        loop.uv = (tier, 0.0 if col == stripe else 1.0)
    parts.append(piece)


def plate(tier, size, at, col, edge=0.02, rot=(0, 0, 0), taper=(1, 1)):
    fit(tier, box('panel', size, at, edge, 1, rot=rot, taper=taper), col)


for side in [-1, 1]:
    # Drive Mk II to V. The paired ferrites grow inboard of the vertical tails.
    x = side * 1.32
    plate(1, (0.49, 4.44, 0.57), (x, -3.1, 0.89), dark, 0.08, taper=(0.75, 0.88))
    plate(1, (0.32, 3.91, 0.12), (x, -3.08, 1.18), alloy, 0.035)
    plate(1, (0.12, 3.66, 0.05), (x, -3.09, 1.25), ice, 0.012)
    for i in range(3):
        y = -1.8 - i * 1.15
        plate(2, (0.62, 0.68, 0.49), (x, y, 1.27), porcelain, 0.065, (0.21, 0, 0), (0.86, 0.72))
        plate(2, (0.45, 0.19, 0.04), (x, y - 0.08, 1.51), stripe, 0.008, (0.21, 0, 0))
    for i in range(2):
        y = -2.44 - i * 1.15
        fit(3, tube('bus', [(x, y, 1.21), (x, y, 1.65), (side * 0.42, y, 1.83),
                             (side * 0.29, y, 1.33)], 0.088, 8), alloy)
        plate(3, (0.48, 0.28, 0.25), (side * 0.48, y, 1.77), dark, 0.045)
        plate(3, (0.33, 0.12, 0.05), (side * 0.48, y, 1.91), ice, 0.01)
    plate(4, (0.5, 2.48, 0.98), (side * 0.82, -5.27, 1.32), dark, 0.09,
          (-0.21, side * 0.23, 0), (0.59, 0.63))
    for i in range(3):
        plate(4, (0.22, 1.36, 0.09), (side * (1.01 + 0.055*i), -5.68, 1.59 + 0.16*i),
              ice if i == 1 else alloy, 0.018, (-0.21, side * 0.23, 0))

    # Engine upgrades. Recessed annuli surround the existing exhausts.
    def collar(tier, y, r, thickness, col):
        profile = [(r - 0.08, y), (r, y), (r + 0.035, y - 0.04),
                   (r + 0.035, y - thickness), (r - 0.09, y - thickness), (r - 0.08, y)]
        fit(tier, lathe('ring', profile, 32, 'Y', (side*2.62, 0, 0.22), sz=0.97, sharp=26), col)

    collar(5, -6.11, 1.02, 0.28, alloy)
    collar(5, -6.21, 1.068, 0.09, ice)
    for i in range(8):
        a = i * math.tau / 8
        blade = box('vane', (0.16, 0.97, 0.32), (0, 0, 0), 0.026, 1, taper=(0.68, 0.75))
        xform(blade, rot=(0.24, 0, 0), loc=(0, -6.67, 1.0))
        xform(blade, rot=(0, a, 0), loc=(side*2.62, 0, 0.22))
        fit(6, blade, porcelain if i%2 == 0 else alloy)
    collar(7, -7.06, 0.96, 0.26, dark)
    collar(7, -7.20, 0.975, 0.09, ice)
    collar(7, -7.29, 0.89, 0.1, ice)

    # Two ranks of swept heat tiles on the wing. Keep the trailing flaps clear.
    for i in range(4):
        span = 4.02 + 0.51*i
        y = 2.6 - 6.6 * ((span - 1.35)/5)**0.92 - 0.56
        plate(8, (0.46, 1.54, 0.26), (side*span, y, -0.27-i*0.04), dark, 0.05,
              (0.03, side*0.065, 0), (0.78, 0.84))
        plate(8, (0.28, 0.62, 0.05), (side*span, y+0.08, -0.13-i*0.04), alloy, 0.016)
        length = y + 5.12
        plate(9, (0.46, length, 0.24), (side*span, y-0.74-length/2, -0.23-i*0.05),
              porcelain, 0.045, taper=(0.90, 0.88))
        plate(9, (0.34, 0.24, 0.055), (side*span, -5.36, -0.105-i*0.05), stripe, 0.012)

equipment = join(parts, 'Fittings')
bake_vertex_ao(equipment, 32, 0.75, 0.85)
export(os.path.join(sys.argv[1], 'fittings.glb'), [equipment])
