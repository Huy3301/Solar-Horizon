"""Turns CC0 Poly Haven rock scans into phone-sized meshes that share one texture atlas.

usage: python -I rocks.py <download_dir> <out_dir> <work_dir>

assets/scatter/rocks.glb       meshes rock0..rock7 (LOD0) and rock0_lo.. (LOD1), about 1 m wide, sitting on y=0
assets/scatter/rocks_c.png     RGB = colour divided by its mean (0.22 linear), A = ambient occlusion
assets/scatter/rocks_n.png     RG = tangent normal, B = roughness
"""
import sys, os, json, subprocess
import numpy as np
import cv2
import bpy, bmesh
from mathutils import Matrix, Vector

IDS = [('moon_rock_01', 420), ('moon_rock_02', 420), ('moon_rock_05', 380), ('moon_rock_07', 380),
       ('boulder_01', 1000), ('namaqualand_boulder_04', 1000), ('namaqualand_boulder_05', 900), ('rock_07', 420)]
T = 512


def curl(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 200:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    subprocess.run(['curl', '-sS', '-L', '--fail', '--retry', '3', '--max-time', '120', '-o', path, url], check=True)


def fetch(dl, i):
    d = os.path.join(dl, i)
    curl('https://api.polyhaven.com/files/' + i, d + '/files.json')
    f = json.load(open(d + '/files.json'))
    g = f['gltf']['1k']['gltf']
    main = d + '/' + os.path.basename(g['url'])
    curl(g['url'], main)
    for rel, inc in g['include'].items():
        p = os.path.normpath(os.path.join(d, rel))
        assert p.startswith(os.path.normpath(d) + os.sep)
        curl(inc['url'], p)
    return main


def lin(x):
    return np.where(x <= 0.04045, x / 12.92, ((x + 0.055) / 1.055) ** 2.4)


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)


def image(n):
    w, h = n.size
    a = np.empty(w * h * 4, np.float32)
    n.pixels.foreach_get(a)
    a = a.reshape(h, w, 4)[..., :3]
    return cv2.resize(a, (T, T), interpolation=cv2.INTER_AREA)      # row 0 = v 0


def main():
    dl, out, work = sys.argv[1:4]
    os.makedirs(out, exist_ok=True); os.makedirs(work, exist_ok=True)
    C = np.zeros((2 * T, 4 * T, 4), np.float32); N = np.zeros((2 * T, 4 * T, 3), np.float32)
    keep = []
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for k, (i, tris) in enumerate(IDS):
        path = fetch(dl, i)
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        new = [o for o in bpy.data.objects if o not in before]
        ms = [o for o in new if o.type == 'MESH']
        ms.sort(key=lambda o: -len(o.data.polygons))
        ob = ms[0]
        mat = ob.data.materials[0]
        dif = nor = arm = None
        for n in mat.node_tree.nodes:
            if n.type == 'TEX_IMAGE' and n.image:
                nm = n.image.name.lower() + os.path.basename(n.image.filepath).lower()
                if 'diff' in nm or 'col' in nm:
                    dif = image(n.image)
                elif 'nor' in nm:
                    nor = image(n.image)
                elif 'arm' in nm or 'rough' in nm or 'ao' in nm:
                    arm = image(n.image)
        assert dif is not None and nor is not None, [n.image.name for n in mat.node_tree.nodes if n.type == 'TEX_IMAGE']
        if arm is None:
            arm = np.dstack([np.ones((T, T)), np.full((T, T), .9), np.zeros((T, T))])
        c = lin(dif)
        c = c / np.maximum(c.reshape(-1, 3).mean(0), 1e-3) * 0.22
        x, y = (k % 4) * T, (k // 4) * T
        C[y:y + T, x:x + T, :3] = c; C[y:y + T, x:x + T, 3] = arm[..., 0]
        N[y:y + T, x:x + T, :2] = nor[..., :2]; N[y:y + T, x:x + T, 2] = arm[..., 1]
        bpy.ops.object.select_all(action='DESELECT')
        ob.select_set(True); bpy.context.view_layer.objects.active = ob
        me = ob.data.copy()
        me.transform(ob.matrix_world)
        bm = bmesh.new(); bm.from_mesh(me)
        size = max(ob.dimensions); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=size * 1e-4)
        bmesh.ops.dissolve_degenerate(bm, dist=size * 1e-4, edges=bm.edges)
        bm.to_mesh(me); bm.free()
        for lod, t in ((0, tris), (1, max(tris // 5, 90))):
            o2 = bpy.data.objects.new('rock%d%s' % (k, '_lo' if lod else ''), me.copy())
            bpy.context.scene.collection.objects.link(o2)
            bpy.context.view_layer.objects.active = o2
            md = o2.modifiers.new('d', 'DECIMATE')
            md.ratio = min(1.0, t / max(1, sum(len(p.vertices) - 2 for p in o2.data.polygons)))
            dg = bpy.context.evaluated_depsgraph_get()
            m2 = bpy.data.meshes.new_from_object(o2.evaluated_get(dg))
            o2.modifiers.clear(); o2.data = m2
            v = np.array([q.co for q in m2.vertices])
            lo, hi = v.min(0), v.max(0)
            s = 1.0 / max(hi[0] - lo[0], hi[1] - lo[1])
            if lod == 0:
                norm = (lo.copy(), hi.copy(), s)
            lo, hi, s = norm
            m2.transform(Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2]))))
            uv = m2.uv_layers[0]
            for l in uv.data:
                u, w = l.uv
                u = u - np.floor(u) if not 0 <= u <= 1 else u
                w = w - np.floor(w) if not 0 <= w <= 1 else w
                l.uv = ((k % 4 + 0.004 + u * 0.992) / 4, (k // 4 + 0.004 + w * 0.992) / 2)
            for p in m2.polygons:
                p.use_smooth = True
            m2.materials.clear()
            keep.append(o2)
            print(i, 'lod', lod, len(m2.polygons), 'polys', np.round((hi - lo) * s, 2))
        for o in new:
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.object.select_all(action='DESELECT')
    for o in keep:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=out + '/rocks.glb', use_selection=True, export_yup=True, export_materials='NONE', export_tangents=False)
    # images are stored bottom-up in Blender: flip for PNG
    c8 = np.dstack([srgb(C[..., :3]), C[..., 3]])[::-1]
    cv2.imwrite(out + '/rocks_c.png', (np.clip(c8[..., [2, 1, 0, 3]], 0, 1) * 255 + .5).astype(np.uint8))
    cv2.imwrite(out + '/rocks_n.png', (np.clip(N[::-1][..., ::-1], 0, 1) * 255 + .5).astype(np.uint8))
    print('done')


main()
