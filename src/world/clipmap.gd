class_name Clipmap
extends Node3D
## Nested terrain rings around the camera ("geometry clipmaps", Losasso & Hoppe / GPU Gems 2),
## projected onto a sphere. The CPU only slides 9 blocks per level; vertices do the rest.

const BASE := 0.5               ## vertex spacing of the finest level, metres
const BASE_WIDE := 4.0          ## on worlds so big that the rings would not reach the horizon
const MAX_LEVELS := 16

var n := 96                     ## quads per ring side, must be a multiple of 8
var material: ShaderMaterial
var radius := 1000.0
var base := BASE
var bounds := Vector2(-100, 100)
var shadow_levels := 0

var _meshes: Array = []         # [variant 0..3][block 0..8] -> ArrayMesh
static var _small: ArrayMesh
var _inst: Array[RID] = []
var _state: PackedInt64Array = []
var _shown: PackedByteArray = []

# block rectangles in quarter-ring units: 8 blocks around the hole + the centre
const _BLOCKS := [
	[0, 0, 1, 1], [1, 0, 3, 1], [3, 0, 4, 1],
	[0, 1, 1, 3], [3, 1, 4, 3],
	[0, 3, 1, 4], [1, 3, 3, 4], [3, 3, 4, 4],
	[1, 1, 3, 3]]

func setup(quads: int) -> void:
	n = quads
	_build_meshes()
	if _inst.is_empty():
		_build_instances()
	if material:
		material.set_shader_parameter("half_quads", float(n) * 0.5)
	invalidate()

func set_body(mat: ShaderMaterial, r: float, b: Vector2) -> void:
	material = mat
	radius = r
	base = BASE_WIDE if r > 300000.0 else BASE
	bounds = b
	material.set_shader_parameter("half_quads", float(n) * 0.5)
	for i in _inst:
		RenderingServer.instance_geometry_set_material_override(i, material.get_rid())
	invalidate()

func _exit_tree() -> void:
	for r in _inst:
		RenderingServer.free_rid(r)
	_inst.clear()

## A tiny piece in the format of all the others, also for where there is no ground at all.
static func sample() -> Mesh:
	if _small == null:
		_small = _grid(0, 0, 1, 1, 0)
	return _small

func _edge(q: int, d: int) -> int:
	# block border in grid units; the inner borders shift by the parity of the finer level
	return q * n / 4 + (d if q == 1 or q == 3 else 0)

func _build_meshes() -> void:
	_meshes.clear()
	for variant in 4:
		var dx := variant & 1
		var dz := variant >> 1
		var row: Array = []
		for b: Array in _BLOCKS:
			row.append(_grid(_edge(b[0], dx), _edge(b[1], dz), _edge(b[2], dx), _edge(b[3], dz), n / 2))
		_meshes.append(row)

static func _grid(x0: int, z0: int, x1: int, z1: int, half: int) -> ArrayMesh:
	var w := x1 - x0 + 1
	var h := z1 - z0 + 1
	var v := PackedVector3Array()
	v.resize(w * h)
	for z in h:
		for x in w:
			v[z * w + x] = Vector3(x0 + x - half, 0, z0 + z - half)
	var idx := PackedInt32Array()
	idx.resize((w - 1) * (h - 1) * 6)
	var k := 0
	for z in h - 1:
		for x in w - 1:
			var a := z * w + x
			# alternate the diagonal so ridges do not all lean one way
			if ((x + x0) + (z + z0)) & 1 == 0:
				idx[k] = a; idx[k + 1] = a + 1; idx[k + 2] = a + w + 1
				idx[k + 3] = a; idx[k + 4] = a + w + 1; idx[k + 5] = a + w
			else:
				idx[k] = a; idx[k + 1] = a + 1; idx[k + 2] = a + w
				idx[k + 3] = a + 1; idx[k + 4] = a + w + 1; idx[k + 5] = a + w
			k += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _build_instances() -> void:
	var sc := get_world_3d().scenario
	for i in MAX_LEVELS * 9:
		var r := RenderingServer.instance_create()
		RenderingServer.instance_set_scenario(r, sc)
		RenderingServer.instance_geometry_set_cast_shadows_setting(r, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		RenderingServer.instance_set_visible(r, false)
		_inst.append(r)
		_state.append(-1)
		_shown.append(0)

func hide_all() -> void:
	for i in _inst.size():
		if _shown[i]:
			RenderingServer.instance_set_visible(_inst[i], false)
			_shown[i] = 0

func invalidate() -> void:
	_state.fill(-1)

## eye: camera position on the anchor's tangent plane; eye_h: height over ground;
## alt: height over the datum; origin_alt: altitude of the render origin.
func update(eye: Vector2, eye_h: float, alt: float, origin_alt: float) -> void:
	var half := n * 0.5
	var x := log(maxf(eye_h, 0.01) / (half * 0.40 * base)) / log(2.0)
	var lmin := clampi(floori(x), 0, MAX_LEVELS - 3)
	# reach to the horizon, plus whatever mountains can peek over it
	var a := acos(radius / (radius + maxf(alt, 1.0))) + acos(radius / (radius + maxf(bounds.y, 1.0))) * 0.9
	var reach := radius * tan(minf(a, 1.42)) * 1.05 + eye.length() + 200.0
	var lmax := lmin
	while lmax < MAX_LEVELS - 1 and base * pow(2.0, lmax) * (half - 3.0) < reach:
		lmax += 1
	for l in MAX_LEVELS:
		var first := l * 9
		if l < lmin or l > lmax:
			for b in 9:
				if _shown[first + b]:
					RenderingServer.instance_set_visible(_inst[first + b], false)
					_shown[first + b] = 0
			continue
		var s := base * pow(2.0, l)
		var cx := floorf(eye.x / (2.0 * s))
		var cz := floorf(eye.y / (2.0 * s))
		var fx := floorf(eye.x / s)       # centre of the finer ring in units of s
		var fz := floorf(eye.y / s)
		var dx := int(fx - 2.0 * cx)
		var dz := int(fz - 2.0 * cz)
		var variant := dx + dz * 2
		var key := (int(cx) + 0x100000) * 0x400000 * 4 + (int(cz) + 0x100000) * 4 + variant
		for b in 9:
			var i := first + b
			var show := b < 8 or l == lmin
			if show != (_shown[i] == 1):
				RenderingServer.instance_set_visible(_inst[i], show)
				_shown[i] = 1 if show else 0
			if show and _state[i] != key:
				_state[i] = key
				_place(i, b, variant, dx, dz, s, 2.0 * s * cx, 2.0 * s * cz, origin_alt)

func _place(i: int, b: int, variant: int, dx: int, dz: int, s: float, ox: float, oz: float, origin_alt: float) -> void:
	RenderingServer.instance_set_base(_inst[i], _meshes[variant][b].get_rid())
	RenderingServer.instance_set_transform(_inst[i], Transform3D(Basis.from_scale(Vector3(s, s, s)), Vector3(ox, 0, oz)))
	var r: Array = _BLOCKS[b]
	var half := n / 2
	# one extra quad on each side covers morphing
	var x0 := (_edge(r[0], dx) - half - 1) * s + ox
	var x1 := (_edge(r[2], dx) - half + 1) * s + ox
	var z0 := (_edge(r[1], dz) - half - 1) * s + oz
	var z1 := (_edge(r[3], dz) - half + 1) * s + oz
	var ax := 0.0 if x0 <= 0.0 and x1 >= 0.0 else minf(absf(x0), absf(x1))
	var az := 0.0 if z0 <= 0.0 and z1 >= 0.0 else minf(absf(z0), absf(z1))
	var bx := maxf(absf(x0), absf(x1))
	var bz := maxf(absf(z0), absf(z1))
	var ri := 1.0 / radius
	var qn := (ax * ax + az * az) * ri * ri
	var qf := (bx * bx + bz * bz) * ri * ri
	var y1 := radius * (1.0 / sqrt(1.0 + qn) - 1.0) + bounds.y - origin_alt
	var y0 := radius * (1.0 / sqrt(1.0 + qf) - 1.0) + minf(bounds.x, 0.0) - origin_alt
	var grow := 1.0 + maxf(bounds.y, 0.0) * ri
	var wx0 := INF; var wx1 := -INF; var wz0 := INF; var wz1 := -INF
	for u: float in [x0, x1]:
		for w: float in [az, bz]:
			var c := u / sqrt(1.0 + (u * u + w * w) * ri * ri)
			wx0 = minf(wx0, c); wx1 = maxf(wx1, c)
	for u: float in [z0, z1]:
		for w: float in [ax, bx]:
			var c := u / sqrt(1.0 + (u * u + w * w) * ri * ri)
			wz0 = minf(wz0, c); wz1 = maxf(wz1, c)
	wx0 = minf(wx0, wx0 * grow); wx1 = maxf(wx1, wx1 * grow)
	wz0 = minf(wz0, wz0 * grow); wz1 = maxf(wz1, wz1 * grow)
	var k := 1.0 / s
	RenderingServer.instance_set_custom_aabb(_inst[i], AABB(
		Vector3((wx0 - ox) * k, y0 * k, (wz0 - oz) * k),
		Vector3((wx1 - wx0) * k, (y1 - y0) * k, (wz1 - wz0) * k)))
