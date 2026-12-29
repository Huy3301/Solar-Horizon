"""Io's plume. Without air, everything a vent throws out falls along a parabola, and where the parabolas pile up
the dust looks like an umbrella. This follows a few million grains and adds them up along the line of sight.

  python tools/pipeline/plume.py assets/fx/plume.png

The picture is one half of the plume: x = 0..1.75 and y = 0..1.1, both in plume heights; grey = square root of the dust.
"""
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

W, H = 256, 160
X_MAX, Y_MAX = 1.75, 1.1
CONE = np.radians(29.0)          # how far from vertical the vent throws

rng = np.random.default_rng(7)
dust = np.zeros((H, W))
for _ in range(24):
    n = 1_000_000
    angle = np.arccos(rng.uniform(np.cos(CONE), 1.0, n))
    speed = np.sqrt(2.0) * rng.normal(1.0, 0.030, n)       # gravity 1 and plume height 1
    life = 2.0 * speed * np.cos(angle)
    t = rng.uniform(0.0, 1.0, n) * life
    x = np.abs(speed * np.sin(angle) * t * np.cos(rng.uniform(0.0, 2.0 * np.pi, n)))
    y = speed * np.cos(angle) * t - 0.5 * t * t
    dust += np.histogram2d(y, x, bins=(H, W), range=((0.0, Y_MAX), (0.0, X_MAX)), weights=life)[0]
both = np.concatenate([dust[:, ::-1], dust], axis=1)       # smooth across the axis, not up against it
dust = gaussian_filter(both, 0.8)[:, W:]
dust /= np.percentile(dust, 99.0)
Image.fromarray((np.sqrt(np.clip(dust, 0.0, 1.0)) * 255.0 + 0.5).astype(np.uint8)[::-1]).save(sys.argv[1])
