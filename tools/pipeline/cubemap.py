"""Cube-sphere helpers shared by the whole asset pipeline.

Conventions (must match src/world/height_field.gd and shaders/lib/cube.gdshaderinc):

* Body frame: +Y is the north pole, longitude ``lon0`` lies on +Z, east is +X there.
* Face order: +X, -X, +Y, -Y, +Z, -Z, with the usual Vulkan/GL (sc, tc) axes.
* Colour and normal cubemaps use the hardware (gnomonic) mapping.
* Height arrays and detail tiles use the *warped* mapping, an odd polynomial
  close to atan() that keeps texel size almost uniform over a face.
"""
import numpy as np
import cv2

# (major axis, U axis, V axis) for each face
FACES = np.array([
    [[1, 0, 0], [0, 0, -1], [0, -1, 0]],
    [[-1, 0, 0], [0, 0, 1], [0, -1, 0]],
    [[0, 1, 0], [1, 0, 0], [0, 0, 1]],
    [[0, -1, 0], [1, 0, 0], [0, 0, -1]],
    [[0, 0, 1], [1, 0, 0], [0, -1, 0]],
    [[0, 0, -1], [-1, 0, 0], [0, -1, 0]],
], dtype=np.float64)

WARP_A, WARP_B, WARP_C = 1.2732, -0.3647, 0.0915


def warp(t):
    t2 = t * t
    return t * (WARP_A + t2 * (WARP_B + t2 * WARP_C))


def unwarp(f):
    """Inverse of warp() by Newton iteration (converges fast on [-1.2, 1.2])."""
    f = np.asarray(f, dtype=np.float64)
    t = np.tan(f * np.pi / 4.0)
    for _ in range(8):
        t2 = t * t
        d = WARP_A + t2 * (3 * WARP_B + t2 * 5 * WARP_C)
        t = t - (warp(t) - f) / d
    return t


def face_dirs(face, n, gutter=0, warped=False, ss=1):
    """Unit direction for every (sub)texel centre of a face. Shape (m, m, 3)."""
    m = (n + 2 * gutter) * ss
    c = ((np.arange(m) + 0.5) / ss - gutter) / n * 2.0 - 1.0
    if warped:
        c = unwarp(c)
    u, v = np.meshgrid(c, c)
    ma, ua, va = FACES[face]
    d = ma[None, None, :] + u[..., None] * ua + v[..., None] * va
    return d / np.linalg.norm(d, axis=-1, keepdims=True)


def dirs_to_lonlat(d, lon0=0.0):
    lat = np.arcsin(np.clip(d[..., 1], -1, 1))
    lon = np.arctan2(d[..., 0], d[..., 2]) + np.radians(lon0)
    return lon, lat


def lonlat_to_dir(lon_deg, lat_deg, lon0=0.0):
    lo = np.radians(np.asarray(lon_deg, dtype=np.float64) - lon0)
    la = np.radians(np.asarray(lat_deg, dtype=np.float64))
    return np.stack([np.cos(la) * np.sin(lo), np.sin(la), np.cos(la) * np.cos(lo)], -1)


def polar_prefilter(img, max_w=256):
    """Widen the horizontal footprint towards the poles so they do not alias."""
    h, w = img.shape[:2]
    out = img.copy()
    lat = (0.5 - (np.arange(h) + 0.5) / h) * np.pi
    width = np.clip(1.0 / np.maximum(np.cos(lat), 1e-3), 1, max_w)
    for y in np.nonzero(width > 1.5)[0]:
        k = int(width[y]) | 1
        row = img[y]
        r = k // 2
        ext = np.concatenate([row[-r:], row, row[:r]], 0).astype(np.float64)
        cs = np.concatenate([np.zeros_like(ext[:1]), np.cumsum(ext, 0)], 0)
        out[y] = ((cs[k:] - cs[:-k]) / k).astype(img.dtype if img.dtype.kind == 'f' else np.float32)[:w]
    return out


def sample_equirect(img, d, lon0, left_edge_deg, interp=cv2.INTER_LINEAR):
    """Sample an equirectangular map (row 0 = north) in directions d."""
    h, w = img.shape[:2]
    lon, lat = dirs_to_lonlat(d, lon0)
    x = np.mod(np.degrees(lon) - left_edge_deg, 360.0) / 360.0 * w - 0.5
    y = (0.5 - lat / np.pi) * h - 0.5
    # pad one column block on both sides so wrap filtering is exact
    pad = 4
    if img.ndim == 2:
        ext = np.concatenate([img[:, -pad:], img, img[:, :pad]], 1)
    else:
        ext = np.concatenate([img[:, -pad:], img, img[:, :pad]], 1)
    return cv2.remap(ext, (x + pad).astype(np.float32), y.astype(np.float32), interp,
                     borderMode=cv2.BORDER_REPLICATE)


def box_down(a, ss):
    if ss == 1:
        return a
    h, w = a.shape[0] // ss, a.shape[1] // ss
    return a.reshape((h, ss, w, ss) + a.shape[2:]).mean((1, 3))


def equirect_to_cube(img, n, lon0, left_edge_deg, ss=2, gutter=0, warped=False, prefilter=True):
    img = np.asarray(img, dtype=np.float32)
    if prefilter:
        img = polar_prefilter(img)
    out = []
    for f in range(6):
        d = face_dirs(f, n, gutter=gutter, warped=warped, ss=ss)
        out.append(box_down(sample_equirect(img, d, lon0, left_edge_deg), ss).astype(np.float32))
    return np.stack(out, 0)


def sheet_3x2(faces):
    """Arrange six faces as 3 columns x 2 rows (Godot cubemap import layout)."""
    return np.concatenate([np.concatenate(list(faces[:3]), 1), np.concatenate(list(faces[3:]), 1)], 0)


def normals_from_height(height_fn, n, radius, ss=2):
    """Object-space normals of a displaced sphere, from a height(dir) callback in metres."""
    out = []
    for f in range(6):
        d = face_dirs(f, n, gutter=1, ss=ss)
        h = height_fn(f, d)
        p = d * (radius + h[..., None])
        du = p[1:-1, 2:] - p[1:-1, :-2]
        dv = p[2:, 1:-1] - p[:-2, 1:-1]
        nrm = np.cross(du, dv)
        nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True) + 1e-20
        s = np.sign((nrm * d[1:-1, 1:-1]).sum(-1, keepdims=True))
        nrm = nrm * s
        g = ss - 1  # gutter was ss texels wide; keep the inner n*ss block
        nrm = nrm[g:g + n * ss, g:g + n * ss]
        nn = box_down(nrm, ss)
        nn /= np.linalg.norm(nn, axis=-1, keepdims=True) + 1e-20
        out.append(nn)
    return np.stack(out, 0)
