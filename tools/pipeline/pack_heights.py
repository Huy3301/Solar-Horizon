#!/usr/bin/env python3
"""Shrinks the height data for shipping. Run once after maps.py and tiles.py.
planets/<body>/height.png -> height.webp   lossless, rounded to a step that is far below what you can see
tiles/<name>.hgt          -> <name>_h.webp lossless; red and green are the two bytes of a half float
"""
import glob, json, os, sys, zlib
import cv2
import numpy as np
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets')
STEP = {'earth': 0.5, 'moon': 0.5, 'mars': 0.5, 'io': 0.5, 'europa': 0.25, 'titan': 0.1, 'pluto': 0.25,
        'mercury': 0.5, 'venus': 0.5, 'ganymede': 0.25, 'callisto': 0.25, 'enceladus': 0.05, 'triton': 0.1, 'charon': 0.25,
        'jupiter': 0.5, 'saturn': 0.5, 'uranus': 0.5, 'neptune': 0.5}


def save(path, rgb):
    ok, buf = cv2.imencode('.webp', rgb[..., ::-1], [cv2.IMWRITE_WEBP_QUALITY, 101])
    back = cv2.imdecode(buf, cv2.IMREAD_COLOR)[..., ::-1]
    assert ok and np.array_equal(back, rgb), path
    open(path, 'wb').write(buf.tobytes())
    return len(buf) / 1e6


def planet(p):
    d = os.path.dirname(p)
    a = cv2.imread(p)[..., ::-1]
    m = json.load(open(d + '/height.json'))
    h = (a[..., 0].astype(np.float64) + a[..., 1] * 256.0) * m['step']
    st = max(STEP[os.path.basename(d)], m['step'])
    q = np.round(h / st).astype(np.uint32)
    k = np.clip(np.round(a[..., 2] / 8.0) * 8, 0, 255)
    s = save(d + '/height.webp', np.stack([q & 255, q >> 8, k], -1).astype(np.uint8))
    m['step'] = st
    json.dump(m, open(d + '/height.json', 'w'))
    was = os.path.getsize(p) / 1e6
    os.remove(p)
    if os.path.exists(p + '.import'): os.remove(p + '.import')
    return '%s %.2f -> %.2f MB' % (d[-8:], was, s)


def tile(p):
    d = open(p, 'rb').read()
    n = int(np.frombuffer(d[:4], np.uint32)[0])
    size = float(np.frombuffer(d[8:12], np.float32)[0])
    h = np.frombuffer(zlib.decompress(d[12:]), np.float16).reshape(n, n).astype(np.float32)
    st = 0.005 if size <= 512 else 0.01
    by = (np.round(h / st) * st).astype(np.float16).view(np.uint8).reshape(n, n, 2)
    rgb = np.zeros((n, n, 3), np.uint8)
    rgb[..., :2] = by
    s = save(p[:-4] + '_h.webp', rgb)
    os.remove(p)
    return os.path.basename(p)[:-4], size, '%.2f -> %.2f MB' % (len(d) / 1e6, s)


if __name__ == '__main__':
    with ThreadPoolExecutor(4) as ex:
        for r in ex.map(planet, sorted(glob.glob(ROOT + '/planets/*/height.png'))): print(r)
        out = list(ex.map(tile, sorted(glob.glob(ROOT + '/tiles/*.hgt'))))
    for o in out: print(*o)
    if out:
        table = ROOT + '/../data/tiles.json'
        known = json.load(open(table)) if os.path.exists(table) else {}
        json.dump(dict(sorted((known | {o[0]: o[1] for o in out}).items())), open(table, 'w'), indent=1)
