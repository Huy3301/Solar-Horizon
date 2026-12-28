"""Small modelling kit on top of Blender's Python module (bpy).

Conventions: metres, Z up, forward = +Y (glTF export turns that into Godot's -Z).
Two texturing styles:
  * hero assets (ship, astronaut): unique UVs, procedural materials baked to 2K textures
  * everything else: vertex colours (RGB albedo, A = ambient occlusion) and UV2 = (roughness, metallic + emission code)
"""
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Vector, Matrix

TAU = math.tau


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.render.threads_mode = 'FIXED'
    sc.render.threads = 4
    return sc


def new_obj(name, verts, faces, smooth=True, uvs=None, mat=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = smooth
    if uvs is not None:
        l = me.uv_layers.new(name='par')
        for p in me.polygons:
            us = [uvs[me.loops[i].vertex_index][0] for i in p.loop_indices]
            wrap = max(us) - min(us) > 0.5 * _uspan(uvs)
            for i in p.loop_indices:
                u, v = uvs[me.loops[i].vertex_index]
                if wrap and u < 0.5 * _uspan(uvs):
                    u += _uspan(uvs)
                l.data[i].uv = (u, v)
    if mat is not None:
        me.materials.append(mat)
    return ob


_span_cache = {}


def _uspan(uvs):
    k = id(uvs)
    if k not in _span_cache:
        _span_cache[k] = max(u for u, _ in uvs)
    return _span_cache[k]


def superellipse(n, w, h_top, h_bot, e_top=2.4, e_bot=2.4):
    """Points around a cross-section, starting at +X going counter-clockwise (seen from behind)."""
    pts = []
    for i in range(n):
        a = TAU * i / n
        c, s = math.cos(a), math.sin(a)
        e = e_top if s >= 0 else e_bot
        h = h_top if s >= 0 else h_bot
        r = (abs(c) ** e + abs(s) ** e) ** (-1 / e)
        pts.append((w * r * c, h * r * s))
    return pts


def catmull(keys, t):
    """Smooth interpolation of a list of (t, v0, v1, ...) rows (monotone cubic)."""
    ks = keys
    if t <= ks[0][0]:
        return np.array(ks[0][1:], float)
    if t >= ks[-1][0]:
        return np.array(ks[-1][1:], float)
    for i in range(len(ks) - 1):
        if ks[i][0] <= t <= ks[i + 1][0]:
            break
    x0, x1 = ks[i][0], ks[i + 1][0]
    a, b = np.array(ks[i][1:], float), np.array(ks[i + 1][1:], float)
    def slope(j):
        if j == 0 or j == len(ks) - 1:
            return np.zeros_like(a)
        p, q, r = (np.array(ks[k][1:], float) for k in (j - 1, j, j + 1))
        d0 = (q - p) / (ks[j][0] - ks[j - 1][0]); d1 = (r - q) / (ks[j + 1][0] - ks[j][0])
        return np.where(d0 * d1 <= 0, 0, 2 * d0 * d1 / np.where(np.abs(d0 + d1) < 1e-9, 1e-9, d0 + d1))
    m0, m1 = slope(i) * (x1 - x0), slope(i + 1) * (x1 - x0)
    u = (t - x0) / (x1 - x0)
    return (2 * u ** 3 - 3 * u ** 2 + 1) * a + (u ** 3 - 2 * u ** 2 + u) * m0 + (-2 * u ** 3 + 3 * u ** 2) * b + (u ** 3 - u ** 2) * m1


def loft(name, keys, n=48, steps=60, cap0=True, cap1=True, ys=None, mat=None):
    """Hull through cross-sections. keys rows: (y, half width, top, bottom, exp top, exp bottom, x0, z0)"""
    ys = ys if ys is not None else np.linspace(keys[0][0], keys[-1][0], steps + 1)
    v, uv, f = [], [], []
    for y in ys:
        w, ht, hb, et, eb, x0, z0 = catmull(keys, y)
        ring = superellipse(n, w, ht, hb, et, eb)
        per = 0.0
        pr = ring[0]
        for i, (x, z) in enumerate(ring):
            if i:
                per += math.hypot(x - pr[0], z - pr[1])
            pr = (x, z)
            v.append((x + x0, y, z + z0))
            uv.append((i / n * TAU * 1.2, y))
    m = len(ys)
    for j in range(m - 1):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f.append((a, a + n, b + n, b))
    if cap0:
        f.append(tuple(range(n)))
    if cap1:
        f.append(tuple(reversed(range((m - 1) * n, m * n))))
    return new_obj(name, v, f, True, uv, mat)


def lathe(name, prof, n=40, axis='Y', center=(0, 0, 0), sx=1.0, sz=1.0, mat=None, close=False, sharp=35):
    """Revolves profile points (radius, along) around an axis."""
    v, uv, f = [], [], []
    d = 0.0
    for j, (r, h) in enumerate(prof):
        if j:
            d += math.hypot(r - prof[j - 1][0], h - prof[j - 1][1])
        for i in range(n):
            a = TAU * i / n
            x, z = math.cos(a) * r * sx, math.sin(a) * r * sz
            p = {'Y': (x, h, z), 'Z': (x, -z, h), 'X': (h, x, z)}[axis]
            v.append((p[0] + center[0], p[1] + center[1], p[2] + center[2]))
            uv.append((i / n * TAU, d))
    m = len(prof)
    for j in range(m - 1):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f.append((a, a + n, b + n, b))
    ob = new_obj(name, v, f, True, uv, mat)
    merge(ob, 1e-5)
    fix_normals(ob)
    auto_smooth(ob, sharp)
    return ob


def box(name, size, loc=(0, 0, 0), bevel=0.03, seg=2, rot=(0, 0, 0), mat=None, taper=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        k = 1.0
        if taper and v.co.z > 0:
            v.co.x *= taper[0]; v.co.y *= taper[1]
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bevel, 0.45 * min(size)), segments=seg, profile=0.5, affect='EDGES')
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.matrix_world = Matrix.Translation(loc) @ Matrix.Rotation(rot[2], 4, 'Z') @ Matrix.Rotation(rot[1], 4, 'Y') @ Matrix.Rotation(rot[0], 4, 'X')
    apply(ob)
    if mat: me.materials.append(mat)
    auto_smooth(ob, 40)
    return ob


def cyl(name, r, h, loc=(0, 0, 0), axis='Z', n=24, bevel=0.02, r2=None, mat=None):
    r2 = r if r2 is None else r2
    b = min(bevel, 0.4 * h, 0.4 * max(r, r2)) if bevel else 0
    prof = [(0, -h / 2), (max(r - b, 0), -h / 2)] + ([(r, -h / 2 + b)] if b else []) + ([(r2, h / 2 - b)] if b else [(r2, h / 2)]) + [(max(r2 - b, 0), h / 2), (0, h / 2)]
    return lathe(name, prof, n, axis, loc, mat=mat)


def tube(name, pts, r, n=10, mat=None, caps=True):
    """Round pipe through a polyline."""
    pts = [Vector(p) for p in pts]
    v, f, uv = [], [], []
    up = None
    d = 0
    for j, p in enumerate(pts):
        t = (pts[min(j + 1, len(pts) - 1)] - pts[max(j - 1, 0)]).normalized()
        if up is None:
            up = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
        s = t.cross(up).normalized(); up = s.cross(t).normalized()
        rr = r[j] if isinstance(r, (list, tuple)) else r
        if j: d += (p - pts[j - 1]).length
        for i in range(n):
            a = TAU * i / n
            v.append(p + s * math.cos(a) * rr + up * math.sin(a) * rr)
            uv.append((i / n * TAU, d))
    for j in range(len(pts) - 1):
        for i in range(n):
            a = j * n + i; b = j * n + (i + 1) % n
            f.append((a, b, b + n, a + n))
    if caps:
        f.append(tuple(reversed(range(n))))
        f.append(tuple(range((len(pts) - 1) * n, len(pts) * n)))
    ob = new_obj(name, v, f, True, uv, mat)
    fix_normals(ob)
    auto_smooth(ob, max(50, 360 / n + 6))        # round, however few sides: a flat side in the sun is a row of sparks from afar
    return ob


def sphere(name, r, loc=(0, 0, 0), n=32, m=16, scale=(1, 1, 1), mat=None):
    prof = [(math.sin(math.pi * j / m) * r, -math.cos(math.pi * j / m) * r) for j in range(m + 1)]
    prof[0] = (0, -r); prof[-1] = (0, r)
    ob = lathe(name, prof, n, 'Z', (0, 0, 0), mat=mat, sharp=180)
    ob.matrix_world = Matrix.Translation(loc) @ Matrix.Diagonal((*scale, 1))
    apply(ob)
    return ob


def prism(name, outline, depth, loc=(0, 0, 0), bevel=0.02, axis='X', mat=None, seg=2):
    """Extrudes a 2D outline. axis X: outline is (y, z); axis Z: outline is (x, y)."""
    bm = bmesh.new()
    def p3(p, d):
        return {'X': (d, p[0], p[1]), 'Z': (p[0], p[1], d), 'Y': (p[0], d, p[1])}[axis]
    a = [bm.verts.new(p3(p, -depth / 2)) for p in outline]
    b = [bm.verts.new(p3(p, depth / 2)) for p in outline]
    n = len(outline)
    bm.faces.new(list(reversed(a))); bm.faces.new(b)
    for i in range(n):
        bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=seg, profile=0.5, affect='EDGES', clamp_overlap=True)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.matrix_world = Matrix.Translation(loc)
    apply(ob)
    if mat: me.materials.append(mat)
    auto_smooth(ob, 40)
    return ob


# ---------------------------------------------------------------- editing helpers

def apply(ob):
    ob.data.transform(ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)
    if ob.data.polygons and False:
        pass


def xform(ob, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    m = Matrix.Translation(loc) @ Matrix.Rotation(rot[2], 4, 'Z') @ Matrix.Rotation(rot[1], 4, 'Y') @ Matrix.Rotation(rot[0], 4, 'X') @ Matrix.Diagonal((*scale, 1))
    ob.data.transform(m)
    if scale[0] * scale[1] * scale[2] < 0:
        ob.data.flip_normals()
    ob.data.update()
    return ob


def dup(ob, name=None, **kw):
    o = ob.copy(); o.data = ob.data.copy()
    if name: o.name = name
    bpy.context.collection.objects.link(o)
    if kw: xform(o, **kw)
    return o


def mirror_x(ob, name=None):
    return dup(ob, name, scale=(-1, 1, 1))


def merge(ob, dist=1e-4):
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-6)
    bm.to_mesh(ob.data); bm.free()


def fix_normals(ob):
    bm = bmesh.new(); bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(ob.data); bm.free()


def auto_smooth(ob, deg=35):
    me = ob.data
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(deg))


def join(obs, name):
    obs = [o for o in obs if o]
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    return ob


def modifier_apply(ob, mod):
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def boolean(a, b, op='DIFFERENCE', keep=False):
    m = a.modifiers.new('b', 'BOOLEAN'); m.operation = op; m.object = b; m.solver = 'EXACT'
    modifier_apply(a, m)
    if not keep:
        bpy.data.objects.remove(b, do_unlink=True)
    return a


def subdivide(ob, levels=1, simple=False):
    m = ob.modifiers.new('s', 'SUBSURF'); m.levels = levels
    if simple: m.subdivision_type = 'SIMPLE'
    modifier_apply(ob, m)
    return ob


def tris(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


# ---------------------------------------------------------------- vertex-colour materials

def paint(ob, rgb, rough=0.7, metal=0.0, emit=0.0, fn=None):
    """Colours a whole part. rgb is sRGB 0..1. emit > 0 marks a light (stored as metallic 1.0 + strength)."""
    me = ob.data
    if 'Col' not in me.color_attributes:
        me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER')
    if 'UVMap' not in me.uv_layers:
        for l in list(me.uv_layers): me.uv_layers.remove(l)
        me.uv_layers.new(name='UVMap')
    if 'mat' not in me.uv_layers:
        me.uv_layers.new(name='mat')
    col = me.color_attributes['Col']; m = me.uv_layers['mat']; uv = me.uv_layers['UVMap']
    lin = [((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92 for c in rgb]
    for p in me.polygons:
        n = p.normal; ax = max(range(3), key=lambda k: abs(n[k]))
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            c = lin if fn is None else [((x + 0.055) / 1.055) ** 2.4 if x > 0.04045 else x / 12.92 for x in fn(co, n)]
            col.data[li].color = (c[0], c[1], c[2], 1.0)
            m.data[li].uv = (rough, 1.0 - (metal if emit <= 0 else 1.0 + emit))   # glTF flips V
            uv.data[li].uv = {0: (co.y, co.z), 1: (co.x, co.z), 2: (co.x, co.y)}[ax]
    return ob


def bake_vertex_ao(ob, samples=48, dist=6.0, strength=1.0, others=()):
    """Ambient occlusion into the alpha of the vertex colours (own BVH ray casts, no render)."""
    from mathutils.bvhtree import BVHTree
    import random
    rnd = random.Random(7)
    deps = bpy.context.evaluated_depsgraph_get()
    verts, faces = [], []
    for o in (ob, *others):
        b = len(verts)
        verts += [o.matrix_world @ v.co for v in o.data.vertices]
        faces += [tuple(i + b for i in p.vertices) for p in o.data.polygons]
    bvh = BVHTree.FromPolygons(verts, faces)
    dirs = []
    for i in range(samples):
        z = math.sqrt((i + 0.5) / samples); a = TAU * i * 0.61803; r = math.sqrt(1 - z * z)
        dirs.append((r * math.cos(a), r * math.sin(a), z))
    me = ob.data
    col = me.color_attributes['Col']
    cache = {}
    mw = ob.matrix_world; mr = mw.to_3x3()
    nrms = me.corner_normals
    for p in me.polygons:
        for li in p.loop_indices:
            vi = me.loops[li].vertex_index
            n = (mr @ Vector(nrms[li].vector)).normalized()
            key = (vi, round(n.x, 1), round(n.y, 1), round(n.z, 1))
            if key not in cache:
                co = mw @ me.vertices[vi].co + n * 0.012 + ((mw @ p.center) - (mw @ me.vertices[vi].co)) * 0.02
                t = n.orthogonal().normalized(); b = n.cross(t)
                occ = 0.0
                for d in dirs:
                    w = t * d[0] + b * d[1] + n * d[2]
                    h = bvh.ray_cast(co, w, dist)
                    if h[0] is not None:
                        occ += (1 - h[3] / dist) ** 0.7
                cache[key] = 1.0 - strength * occ / samples
            c = col.data[li].color
            col.data[li].color = (c[0], c[1], c[2], max(cache[key], 0.05))


def export(path, obs, tangents=False, colors=True, materials=False):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_apply=True,
                              export_yup=True, export_tangents=tangents, export_normals=True, export_texcoords=True,
                              export_materials='EXPORT' if materials else 'PLACEHOLDER',
                              export_vertex_color='ACTIVE' if colors else 'NONE', export_all_vertex_colors=False,
                              export_animations=False, export_cameras=False, export_lights=False, export_extras=True)
    print('exported', os.path.basename(path), sum(tris(o) for o in obs if o.type == 'MESH'), 'tris', os.path.getsize(path) // 1024, 'KB')


# ---------------------------------------------------------------- previews

def preview(path, target=(0, 0, 0), dist=20, az=35, el=18, res=(960, 540), samples=24, fov=35, vcol=False, sun=(40, -50), ground=None, bg=0.35):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = samples
    sc.cycles.use_denoising = False
    sc.render.resolution_x, sc.render.resolution_y = res
    if vcol:
        for ob in bpy.data.objects:
            if ob.type == 'MESH' and 'Col' in ob.data.color_attributes and not ob.data.materials:
                ob.data.materials.append(vcol_material())
    w = bpy.data.worlds.get('pv') or bpy.data.worlds.new('pv')
    sc.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs[0].default_value = (0.45 * bg / 0.35, 0.55 * bg / 0.35, 0.7 * bg / 0.35, 1)
    w.node_tree.nodes['Background'].inputs[1].default_value = 0.8
    for n in ('pvcam', 'pvsun', 'pvgr'):
        if n in bpy.data.objects: bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)
    l = bpy.data.lights.new('pvsun', 'SUN'); l.energy = 4.5; l.angle = 0.02
    lo = bpy.data.objects.new('pvsun', l); bpy.context.collection.objects.link(lo)
    lo.rotation_euler = (math.radians(90 - sun[0]), 0, math.radians(sun[1]))
    if ground is not None:
        g = new_obj('pvgr', [(-300, -300, ground), (300, -300, ground), (300, 300, ground), (-300, 300, ground)], [(0, 1, 2, 3)], False)
        gm = bpy.data.materials.new('pvgr'); gm.use_nodes = True; gm.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.2, 0.17, 0.13, 1); g.data.materials.append(gm)
    cd = bpy.data.cameras.new('pvcam'); cd.angle = math.radians(fov)
    co = bpy.data.objects.new('pvcam', cd); bpy.context.collection.objects.link(co)
    a, e = math.radians(az), math.radians(el)
    t = Vector(target)
    co.location = t + Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e))) * dist
    co.rotation_euler = (t - co.location).to_track_quat('-Z', 'Y').to_euler()
    sc.camera = co
    sc.view_settings.view_transform = 'AgX'
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    for n in ('pvcam', 'pvsun', 'pvgr'):
        if n in bpy.data.objects: bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)


def vcol_material():
    m = bpy.data.materials.get('vcol')
    if m: return m
    m = bpy.data.materials.new('vcol'); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    a = nt.nodes.new('ShaderNodeVertexColor'); a.layer_name = 'Col'
    u = nt.nodes.new('ShaderNodeUVMap'); u.uv_map = 'mat'
    s = nt.nodes.new('ShaderNodeSeparateXYZ')
    mm = nt.nodes.new('ShaderNodeMix'); mm.data_type = 'RGBA'; mm.blend_type = 'MULTIPLY'; mm.inputs[0].default_value = 1.0
    nt.links.new(a.outputs['Color'], mm.inputs[6]); nt.links.new(a.outputs['Alpha'], mm.inputs[7])
    nt.links.new(mm.outputs[2], b.inputs['Base Color'])
    nt.links.new(u.outputs[0], s.inputs[0]); nt.links.new(s.outputs[0], b.inputs['Roughness'])
    inv = nt.nodes.new('ShaderNodeMath'); inv.operation = 'SUBTRACT'; inv.inputs[0].default_value = 1.0; nt.links.new(s.outputs[1], inv.inputs[1])
    met = nt.nodes.new('ShaderNodeMath'); met.operation = 'LESS_THAN'; met.inputs[1].default_value = 1.01; nt.links.new(inv.outputs[0], met.inputs[0])
    mul = nt.nodes.new('ShaderNodeMath'); mul.operation = 'MULTIPLY'; nt.links.new(met.outputs[0], mul.inputs[0]); nt.links.new(inv.outputs[0], mul.inputs[1])
    nt.links.new(mul.outputs[0], b.inputs['Metallic'])
    em = nt.nodes.new('ShaderNodeMath'); em.operation = 'SUBTRACT'; em.inputs[1].default_value = 1.0; em.use_clamp = False; nt.links.new(inv.outputs[0], em.inputs[0])
    mx = nt.nodes.new('ShaderNodeMath'); mx.operation = 'MAXIMUM'; mx.inputs[1].default_value = 0.0; nt.links.new(em.outputs[0], mx.inputs[0])
    nt.links.new(a.outputs['Color'], b.inputs['Emission Color']); nt.links.new(mx.outputs[0], b.inputs['Emission Strength'])
    return m
