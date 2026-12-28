"""Downloads CC0 Poly Haven ground scans and packs them for the terrain shader.

usage: python -I materials.py <download_dir> <out_dir>

<name>_c.webp  RGB = albedo divided by its own mean (stored at linear 0.22), A = height
<name>_n.webp  RG = tangent normal, B = roughness, A = ambient occlusion
"""
import sys, os, json, subprocess
import numpy as np
import cv2

MATS = {
    # game name: (Poly Haven id, contrast of the colour variation)
    'regolith': ('moon_02', 1.0),
    'dust': ('moon_dusted_05', 1.0),
    'gravel': ('gravelly_sand', 0.9),
    'laterite': ('red_laterite_soil_stones', 0.9),
    'sand': ('red_sand', 1.0),
    'strata': ('cliff_side', 0.9),
    'rock': ('rock_face_03', 0.9),
    'crust': ('rock_boulder_dry', 0.9),
    'snow': ('snow_02', 1.2),
    'grass': ('leafy_grass', 0.8),
    'stony': ('rock_ground_02', 0.9),
    'drymud': ('dry_ground_01', 0.9),
}
N = 1024


def curl(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 1000:
        return
    subprocess.run(['curl', '-sS', '-L', '--fail', '--retry', '3', '--max-time', '120', '-o', path, url], check=True)


def lin(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)


def read(p, gray=False):
    a = cv2.imread(p, cv2.IMREAD_UNCHANGED)
    a = a.astype(np.float32) / (65535.0 if a.dtype == np.uint16 else 255.0)
    if a.ndim == 3:
        a = a[..., 2::-1]
        if gray:
            a = a.mean(-1)
    if a.shape[0] != N:
        a = cv2.resize(a, (N, N), interpolation=cv2.INTER_AREA)
    return a


def main():
    dl, out = sys.argv[1:3]
    os.makedirs(dl, exist_ok=True); os.makedirs(out, exist_ok=True)
    info = {}
    for name, (pid, contrast) in MATS.items():
        if len(sys.argv) > 3 and name not in sys.argv[3:]:
            continue
        js = os.path.join(dl, pid + '.json')
        curl(f'https://api.polyhaven.com/files/{pid}', js)
        files = json.load(open(js))
        got = {}
        for key, tag in (('Diffuse', 'diff'), ('nor_gl', 'nor'), ('arm', 'arm'), ('Displacement', 'disp')):
            if key not in files:
                print('  ', pid, 'has no', key, list(files)); continue
            r = files[key]['1k']
            ext = 'png' if 'png' in r and tag in ('nor', 'disp') else 'jpg'
            p = os.path.join(dl, f'{pid}_{tag}.{ext}')
            curl(r[ext]['url'], p); got[tag] = p
        c = lin(read(got['diff']))
        # flatten large-scale brightness drift so tiling is less visible
        low = cv2.GaussianBlur(np.tile(c, (3, 3, 1)), (0, 0), N / 7)[N:2 * N, N:2 * N]
        c = c / low
        m = c.mean((0, 1), keepdims=True)
        c = np.exp(np.log(np.maximum(c / m, 1e-3)) * contrast)
        c = c / c.mean((0, 1), keepdims=True) * 0.22
        h = read(got['disp'], True) if 'disp' in got else np.full((N, N), 0.5, np.float32)
        lo, hi = np.quantile(h, 0.005), np.quantile(h, 0.995)
        h = np.clip((h - lo) / (hi - lo + 1e-6), 0, 1)
        nr = read(got['nor'])
        arm = read(got['arm'])
        rgba = np.concatenate([srgb(c), h[..., None]], -1)
        nn = np.stack([nr[..., 0], nr[..., 1], arm[..., 1], arm[..., 0]], -1)
        for suffix, a in (('c', rgba), ('n', nn)):
            im = np.clip(np.round(a * 255), 0, 255).astype(np.uint8)[..., [2, 1, 0, 3]]
            cv2.imwrite(os.path.join(out, f'{name}_{suffix}.webp'), im, [cv2.IMWRITE_WEBP_QUALITY, 92])
        info[name] = [round(float(arm[..., 1].mean()), 2), round(float((nr[..., 2]).mean()), 3)]
        print(name, pid, 'rough %.2f nz %.3f' % tuple(info[name]), os.path.getsize(os.path.join(out, name + '_c.webp')) // 1024, os.path.getsize(os.path.join(out, name + '_n.webp')) // 1024, 'KB', flush=True)


main()
