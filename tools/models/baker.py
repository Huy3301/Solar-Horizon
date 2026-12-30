"""Procedural hard-surface and fabric materials, baked to textures with Cycles."""
import os, math
import bpy
import numpy as np
from PIL import Image
from lib import export


class Kit:
    def __init__(self, slots, work):
        self.slots = slots
        self.work = work
        self.mats = {s: bpy.data.materials.new(s) for s in slots}
        self.decal = None
        os.makedirs(work, exist_ok=True)

    def assign(self, ob, default, fn=None):
        """Gives a part the shared slots and assigns faces by rule fn(center, normal) -> slot name."""
        me = ob.data
        me.materials.clear()
        for s in self.slots:
            me.materials.append(self.mats[s])
        for p in me.polygons:
            n = default if fn is None else (fn(p.center, p.normal) or default)
            p.material_index = self.slots.index(n)
        if 'par' not in me.uv_layers:
            l = me.uv_layers.new(name='par')
            for p in me.polygons:
                ax = max(range(3), key=lambda k: abs(p.normal[k]))
                for li in p.loop_indices:
                    co = me.vertices[me.loops[li].vertex_index].co
                    l.data[li].uv = {0: (co.z, co.y), 1: (co.x, co.z), 2: (co.x, co.y)}[ax]
        return ob

    def build(self, name, base, rough, metal, panel=(1.55, 0.92), line=0.012, var=0.10, wear=0.5, dirt=0.35, decals=None,
              emit=None, bump=0.35, bevel=0.035, grit=5.0, streak=(5.0, 0.35, 5.0), depth=0.012, noise_bump=0.10, dirt_col=(0.12, 0.095, 0.075)):
        m = self.mats[name]; m.use_nodes = True
        nt = m.node_tree; N = nt.nodes; L = nt.links
        N.clear()
        out = N.new('ShaderNodeOutputMaterial'); bs = N.new('ShaderNodeBsdfPrincipled'); L.new(bs.outputs[0], out.inputs[0])
        def node(t, **kw):
            n = N.new(t)
            for k, v in kw.items(): setattr(n, k, v)
            return n
        def math_(op, a, b=None, clamp=False):
            n = node('ShaderNodeMath', operation=op, use_clamp=clamp)
            for i, x in enumerate((a, b)):
                if x is None: continue
                if isinstance(x, (int, float)): n.inputs[i].default_value = x
                else: L.new(x, n.inputs[i])
            return n.outputs[0]
        def mix(f, a, b, blend='MIX'):
            n = node('ShaderNodeMix', data_type='RGBA', blend_type=blend)
            for i, x in ((0, f), (6, a), (7, b)):
                if isinstance(x, (int, float)): n.inputs[i].default_value = x
                elif isinstance(x, tuple): n.inputs[i].default_value = (*x, 1)
                else: L.new(x, n.inputs[i])
            return n.outputs[2]
        uv = node('ShaderNodeUVMap', uv_map='par')
        obj = node('ShaderNodeTexCoord')
        # large panels, long side along the hull
        mp = node('ShaderNodeMapping'); mp.inputs['Rotation'].default_value = (0, 0, math.pi / 2); L.new(uv.outputs[0], mp.inputs[0])
        def bricks(w, h, mortar, smooth, offset):
            br = node('ShaderNodeTexBrick'); L.new(mp.outputs[0], br.inputs['Vector'])
            br.offset = offset; br.inputs['Scale'].default_value = 1.0
            br.inputs['Brick Width'].default_value = w; br.inputs['Row Height'].default_value = h
            br.inputs['Mortar Size'].default_value = mortar; br.inputs['Mortar Smooth'].default_value = smooth; br.inputs['Bias'].default_value = 0.0
            br.inputs['Color1'].default_value = (0, 0, 0, 1); br.inputs['Color2'].default_value = (1, 1, 1, 1); br.inputs['Mortar'].default_value = (0.5, 0.5, 0.5, 1)
            return br
        br = bricks(panel[0], panel[1], line, 0.35, 0.37)
        br2 = bricks(panel[0] / 3.1, panel[1] / 2.0, line * 0.55, 0.3, 0.5)
        lines = math_('MAXIMUM', br.outputs['Fac'], math_('MULTIPLY', br2.outputs['Fac'], 0.55))
        tone = math_('ADD', math_('MULTIPLY', math_('SUBTRACT', br.outputs['Color'], 0.5), var), math_('MULTIPLY', math_('SUBTRACT', br2.outputs['Color'], 0.5), var * 0.7))
        # grime: large noise, streaks along the airflow, dirt settling in occluded corners
        n1 = node('ShaderNodeTexNoise'); n1.inputs['Scale'].default_value = 0.9; n1.inputs['Detail'].default_value = 8; L.new(obj.outputs['Object'], n1.inputs['Vector'])
        ms = node('ShaderNodeMapping'); ms.inputs['Scale'].default_value = streak; L.new(obj.outputs['Object'], ms.inputs[0])
        n2 = node('ShaderNodeTexNoise'); n2.inputs['Scale'].default_value = 1.0; n2.inputs['Detail'].default_value = 6; L.new(ms.outputs[0], n2.inputs['Vector'])
        ao = node('ShaderNodeAmbientOcclusion', samples=12); ao.inputs['Distance'].default_value = 20 * bevel
        grime = math_('MULTIPLY', math_('ADD', math_('MULTIPLY', math_('SUBTRACT', n2.outputs[0], 0.42), 1.5, True), math_('MULTIPLY', math_('SUBTRACT', 1.0, ao.outputs['AO']), 0.9), True), dirt)
        # edge wear from the bevel shader
        bv = node('ShaderNodeBevel', samples=6); bv.inputs['Radius'].default_value = bevel
        geo = node('ShaderNodeNewGeometry')
        dt = node('ShaderNodeVectorMath', operation='DOT_PRODUCT'); L.new(bv.outputs[0], dt.inputs[0]); L.new(geo.outputs['Normal'], dt.inputs[1])
        edge = math_('MULTIPLY', math_('SUBTRACT', 1.0, dt.outputs['Value']), 9.0, True)
        n3 = node('ShaderNodeTexNoise'); n3.inputs['Scale'].default_value = 0.5 / bevel; n3.inputs['Detail'].default_value = 5; L.new(obj.outputs['Object'], n3.inputs['Vector'])
        worn = math_('MULTIPLY', math_('MULTIPLY', edge, math_('MULTIPLY', math_('SUBTRACT', n3.outputs[0], 0.46), 6.0, True)), wear, True)
        hv = node('ShaderNodeHueSaturation')
        hv.inputs['Color'].default_value = (*base, 1)
        L.new(math_('ADD', 1.0, tone), hv.inputs['Value'])
        c = hv.outputs[0]
        if decals:
            sep = node('ShaderNodeSeparateXYZ'); L.new(obj.outputs['Object'], sep.inputs[0])
            ns = node('ShaderNodeSeparateXYZ'); L.new(geo.outputs['Normal'], ns.inputs[0])
            def dec(u, v, mask):
                cv = node('ShaderNodeCombineXYZ'); L.new(u, cv.inputs[0]); L.new(v, cv.inputs[1])
                t = node('ShaderNodeTexImage', image=self.decal, extension='CLIP'); L.new(cv.outputs[0], t.inputs[0])
                return math_('MULTIPLY', t.outputs[0], mask)
            dd = decals(math_, dec, sep.outputs, ns.outputs)
            c = mix(math_('MULTIPLY', dd, 0.92), c, (0.035, 0.045, 0.06))
        c = mix(math_('MULTIPLY', lines, 0.62), c, tuple(x * 0.25 for x in base))
        c = mix(math_('MULTIPLY', grime, 0.75), c, dirt_col)
        c = mix(worn, c, (0.52, 0.52, 0.54) if max(base) > 0.06 else (0.20, 0.20, 0.21))
        L.new(c, bs.inputs['Base Color'])
        rg = math_('ADD', math_('ADD', rough, math_('MULTIPLY', math_('SUBTRACT', n1.outputs[0], 0.5), 0.22)), math_('MULTIPLY', grime, 0.25), True)
        rg = math_('ADD', rg, math_('MULTIPLY', math_('SUBTRACT', br2.outputs['Color'], 0.5), 0.10), True)
        L.new(rg, bs.inputs['Roughness'])
        mt = math_('MAXIMUM', metal, math_('MULTIPLY', worn, 0.8)) if metal < 1 else metal
        if isinstance(mt, (int, float)): bs.inputs['Metallic'].default_value = mt
        else: L.new(mt, bs.inputs['Metallic'])
        bp = node('ShaderNodeBump'); bp.inputs['Distance'].default_value = depth; bp.inputs['Strength'].default_value = bump
        n4 = node('ShaderNodeTexNoise'); n4.inputs['Scale'].default_value = grit; n4.inputs['Detail'].default_value = 3; L.new(obj.outputs['Object'], n4.inputs['Vector'])
        L.new(math_('ADD', math_('MULTIPLY', lines, -1.0), math_('ADD', math_('MULTIPLY', br.outputs['Color'], 0.12), math_('MULTIPLY', n4.outputs[0], noise_bump))), bp.inputs['Height'])
        L.new(bv.outputs[0], bp.inputs['Normal'])
        L.new(bp.outputs[0], bs.inputs['Normal'])
        if emit:
            bs.inputs['Emission Color'].default_value = (*emit, 1); bs.inputs['Emission Strength'].default_value = 1.0

    # ------------------------------------------------------------ baking
    def unwrap(self, obs, margin=0.0018):
        bpy.ops.object.select_all(action='DESELECT')
        for o in obs:
            o.select_set(True)
            l = o.data.uv_layers.new(name='UVMap'); o.data.uv_layers.active = l
        bpy.context.view_layer.objects.active = obs[0]
        bpy.ops.object.mode_set(mode='EDIT')
        bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=0.0015, area_weight=0.6, correct_aspect=True)
        bpy.ops.uv.select_all(action='SELECT')
        bpy.ops.uv.average_islands_scale()
        bpy.ops.uv.pack_islands(margin=margin, rotate=True)
        # Blender cannot export a tangent basis if even a single cap has >4 sides.
        # Split those after packing so the bake and the GLB agree on their diagonals.
        bpy.ops.mesh.select_all(action='DESELECT')
        bpy.ops.mesh.select_face_by_sides(number=4, type='GREATER')
        bpy.ops.mesh.quads_convert_to_tris(ngon_method='BEAUTY')
        bpy.ops.object.mode_set(mode='OBJECT')

    def _bake(self, obs, size, kind, fname, samples, route=None):
        im = bpy.data.images.new(fname, size, size, float_buffer=False, is_data=True)
        for s in self.slots:
            nt = self.mats[s].node_tree
            t = nt.nodes.get('BAKE') or nt.nodes.new('ShaderNodeTexImage'); t.name = 'BAKE'; t.image = im
            nt.nodes.active = t; t.select = True
            b = [n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'][0]
            out = [n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'][0]
            if route is None:
                nt.links.new(b.outputs[0], out.inputs[0])
            else:              # an input of the shader goes to emission, so it bakes exactly
                e = nt.nodes.get('EMIT') or nt.nodes.new('ShaderNodeEmission'); e.name = 'EMIT'
                for l in list(e.inputs[0].links): nt.links.remove(l)
                i = b.inputs[route]
                if i.links: nt.links.new(i.links[0].from_socket, e.inputs[0])
                else:
                    v = i.default_value
                    e.inputs[0].default_value = tuple(v) if hasattr(v, '__len__') else (v, v, v, 1)
                nt.links.new(e.outputs[0], out.inputs[0])
        bpy.context.scene.cycles.samples = samples
        bpy.ops.object.select_all(action='DESELECT')
        for o in obs: o.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        kw = dict(type=kind, margin=6, margin_type='EXTEND')
        if kind == 'NORMAL': kw.update(normal_space='TANGENT', normal_g='POS_Y')
        bpy.ops.object.bake(**kw)
        a = np.empty(size * size * 4, np.float32); im.pixels.foreach_get(a)
        a = a.reshape(size, size, 4)[::-1, :, :3].copy()
        print('baked', fname, a.reshape(-1, 3).mean(0), flush=True)
        return a

    def bake(self, obs, size, out_dir, prefix, ao_samples=48):
        """Albedo, ORM (occlusion, roughness, metallic) and normal maps."""
        os.makedirs(out_dir, exist_ok=True)
        bpy.context.scene.world = bpy.data.worlds.new('w')
        def srgb(x):
            x = np.clip(x, 0, 1); return np.where(x <= 0.0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - 0.055)
        def save(a, n):
            Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(os.path.join(out_dir, '%s_%s.png' % (prefix, n)))
        save(srgb(self._bake(obs, size, 'EMIT', 'albedo', 8, 'Base Color')), 'albedo')
        r = self._bake(obs, size, 'EMIT', 'rough', 4, 'Roughness')[..., 0]
        m = self._bake(obs, size, 'EMIT', 'metal', 4, 'Metallic')[..., 0]
        save(self._bake(obs, size, 'NORMAL', 'normal', 8), 'normal')
        ao = self._bake(obs, size, 'AO', 'ao', ao_samples)[..., 0]
        save(np.stack([ao, r, m], -1), 'orm')

    def finish(self, obs, flags):
        """Drops the materials; vertex colour R/G marks glass and lamps for the game's shader."""
        for o in obs:
            me = o.data
            c = me.color_attributes.new('Col', 'BYTE_COLOR', 'CORNER')
            for p in me.polygons:
                f = flags.get(self.slots[p.material_index], (0, 0, 0))
                for li in p.loop_indices:
                    c.data[li].color_srgb = (*f, 1.0)
            if 'par' in me.uv_layers:
                me.uv_layers.remove(me.uv_layers['par'])
            me.materials.clear()
            for p in me.polygons: p.material_index = 0
