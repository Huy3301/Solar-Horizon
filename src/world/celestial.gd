class_name Celestial
extends Node3D
## Everything that is effectively at infinity: Milky Way, stars, sun and every world too far
## away to need terrain. All of it is painted back to front on the far plane.

const SPHERE_LOW := 20
const SPHERE_HIGH := 56

class Globe:
	var body: SolarSystem.Body
	var node: MeshInstance3D
	var mat: ShaderMaterial
	var ring: MeshInstance3D
	var ring_mat: ShaderMaterial
	var veil := 0.0                       # closed clouds make it that much bigger
	var dist := 1.0
	var ang := 0.0
	var dir := Vector3.UP
	var hi := false

var milky: MeshInstance3D
var milky_mat: ShaderMaterial
var stars: MeshInstance3D
var stars_mat: ShaderMaterial
var sun: MeshInstance3D
var sun_mat: ShaderMaterial
var globes: Dictionary = {}
var _low: ArrayMesh
var _high: ArrayMesh

const RIM := {
	"jupiter": [Color(0.20, 0.40, 0.70), 5.0], "saturn": [Color(0.36, 0.54, 0.79), 4.2],
	"earth": [Color(0.42, 0.68, 1.0), 2.6], "venus": [Color(1.0, 0.86, 0.60), 2.4], "mars": [Color(0.85, 0.62, 0.48), 4.5],
	"titan": [Color(0.95, 0.62, 0.25), 1.8], "pluto": [Color(0.35, 0.55, 0.95), 5.5], "uranus": [Color(0.55, 0.85, 0.95), 2.5],
	"neptune": [Color(0.35, 0.55, 1.0), 2.5], "triton": [Color(0.5, 0.65, 0.9), 6.0]}

func setup(sol: SolarSystem) -> void:
	_low = cube_sphere(SPHERE_LOW)
	_high = cube_sphere(SPHERE_HIGH)
	milky_mat = _mat("res://shaders/milkyway.gdshader", -120)
	milky_mat.set_shader_parameter("tex", load("res://assets/sky/milkyway.jpg"))
	milky = _add(cube_sphere(6), milky_mat)
	stars_mat = _mat("res://shaders/stars.gdshader", -110)
	stars = _add(_star_mesh(), stars_mat)
	sun_mat = _mat("res://shaders/sun.gdshader", -45)
	var q := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	q.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	sun = _add(q, sun_mat)
	for id in sol.order:
		if id != "sun":
			_make_globe(sol.get_body(id))

func _mat(path: String, priority: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.render_priority = priority
	return m

func _add(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	return mi

static func cube_sphere(n: int) -> ArrayMesh:
	var faces := [
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, -1, 0)], [Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)], [Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, -1, 0)], [Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, -1, 0)]]
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	for f: Array in faces:
		var o := v.size()
		for j in n + 1:
			for i in n + 1:
				var s := tan((float(i) / n * 2.0 - 1.0) * PI / 4.0)
				var t := tan((float(j) / n * 2.0 - 1.0) * PI / 4.0)
				v.append((f[0] + f[1] * s + f[2] * t).normalized())
		for j in n:
			for i in n:
				var a := o + j * (n + 1) + i
				var b := a + 1
				var c := a + n + 1
				var d := c + 1
				idx.append_array([a, b, d, a, d, c])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

static func star_color(bv: float) -> Color:
	# B-V colour index -> temperature -> approximate blackbody tint
	var t := 4600.0 * (1.0 / (0.92 * bv + 1.7) + 1.0 / (0.92 * bv + 0.62))
	var x := clampf((t - 3000.0) / 9000.0, 0.0, 1.0)
	return Color(1.0, 0.72, 0.42).lerp(Color(1, 0.97, 0.94), smoothstep(0.0, 0.36, x)).lerp(Color(0.66, 0.78, 1.0), smoothstep(0.36, 1.0, x))

func _star_mesh() -> ArrayMesh:
	var f := FileAccess.get_file_as_bytes("res://assets/sky/stars.bin").to_float32_array()
	var count := f.size() / 5
	var v := PackedVector3Array(); v.resize(count * 4)
	var uv := PackedVector2Array(); uv.resize(count * 4)
	var c := PackedByteArray(); c.resize(count * 16)       # bytes, not Colors: smaller and quicker to upload
	var idx := PackedInt32Array(); idx.resize(count * 6)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for i in count:
		var d := Vector3(f[i * 5], f[i * 5 + 1], f[i * 5 + 2])
		var flux := pow(10.0, -0.4 * (f[i * 5 + 3] - 1.0))   # 1.0 at magnitude 1
		var col := star_color(f[i * 5 + 4])
		col.a = clampf(sqrt(pow(flux, 0.72) / 6.0), 0.0, 1.0)  # shader squares it again
		for k in 4:
			v[i * 4 + k] = d
			uv[i * 4 + k] = corners[k]
			c.encode_u32((i * 4 + k) * 4, col.to_abgr32())
		var o := i * 4
		var p := i * 6
		idx[p] = o; idx[p + 1] = o + 1; idx[p + 2] = o + 2
		idx[p + 3] = o; idx[p + 4] = o + 2; idx[p + 5] = o + 3
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_CUSTOM0] = c
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return m

static func _tex(id: String, names: Array) -> Texture:
	for n: String in names:
		var p := "res://assets/planets/%s/%s" % [id, n]
		if ResourceLoader.exists(p):
			return load(p)
	return null

## Shared by the globe and the terrain, so a world keeps its colours on the way down.
static func apply_grade(mat: ShaderMaterial, id: String) -> void:
	var g: Dictionary = (Db.table("terrain").get(id, {}) as Dictionary).get("grade", {})
	if g.is_empty():
		return
	for k: String in ["lo", "hi", "k"]:
		mat.set_shader_parameter("grade_" + k, Vector3(g[k][0], g[k][1], g[k][2]))

func _make_globe(b: SolarSystem.Body) -> void:
	var g := Globe.new()
	g.body = b
	g.veil = World.VEIL.get(b.id, 0.0)
	g.mat = _mat("res://shaders/globe.gdshader", -90)
	apply_grade(g.mat, b.id)
	g.mat.set_shader_parameter("tex_albedo", _tex(b.id, ["albedo_lo.webp", "albedo_lo.jpg", "albedo.jpg"]))
	if not HeightField.exists(b.id):
		var nt := _tex(b.id, ["normal.jpg"])
		if nt:
			g.mat.set_shader_parameter("tex_normal", nt)
			g.mat.set_shader_parameter("has_normal", 1.0)
	g.mat.set_shader_parameter("gas", 1.0 if b.gas or b.id == "venus" else 0.0)
	g.mat.set_shader_parameter("lunar", 0.0 if b.gas or b.id in ["earth", "venus", "titan"] else 0.8)
	if RIM.has(b.id):
		var c: Color = RIM[b.id][0]
		g.mat.set_shader_parameter("rim_color", Vector3(c.r, c.g, c.b))
		g.mat.set_shader_parameter("rim_power", RIM[b.id][1])
	if b.id == "earth":
		g.mat.set_shader_parameter("has_clouds", 1.0)
		g.mat.set_shader_parameter("has_ocean", 1.0)
		g.mat.set_shader_parameter("tex_clouds", load("res://assets/planets/earth/clouds.jpg"))
		g.mat.set_shader_parameter("tex_night", load("res://assets/planets/earth/night.jpg"))
	g.node = _add(_low, g.mat)
	if b.ring.y > 0.0:
		var rt: Texture2D = load("res://assets/planets/%s/ring.png" % b.id)
		g.mat.set_shader_parameter("ring", Vector4(b.ring.x / b.radius, b.ring.y / b.radius, 1.0, 0.0))
		g.mat.set_shader_parameter("ring_tex", rt)
		g.ring_mat = _mat("res://shaders/ring.gdshader", -58)
		g.ring_mat.set_shader_parameter("ring", Vector4(b.ring.x / b.radius, b.ring.y / b.radius, 1.0, 0.0))
		g.ring_mat.set_shader_parameter("ring_tex", rt)
		g.ring = _add(_ring_mesh(b.ring.x / b.radius, b.ring.y / b.radius), g.ring_mat)
	globes[b.id] = g

static func _ring_mesh(r0: float, r1: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var seg := 160
	for i in seg + 1:
		var a := TAU * i / seg
		for j in 5:
			var t := j / 4.0
			var r := lerpf(r0, r1, t)
			v.append(Vector3(cos(a) * r, 0, sin(a) * r))
			uv.append(Vector2(t, 0.5))
	for i in seg:
		for j in 4:
			var a := i * 5 + j
			idx.append_array([a, a + 1, a + 6, a, a + 6, a + 5])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## Its clouds never open: the globe shows them, and the ground has a picture of its own.
static func veiled(id: String) -> bool:
	return ResourceLoader.exists("res://assets/planets/%s/ground.jpg" % id)

## Swaps in the full-resolution maps while a world is the one we are at.
func set_detail(id: String, on: bool) -> void:
	var g: Globe = globes[id]
	if g.hi == on:
		return
	g.hi = on
	if on:
		g.mat.set_shader_parameter("tex_albedo", _tex(id, ["albedo.webp", "albedo.jpg"]))
		var nt := _tex(id, ["normal.jpg"]) if not veiled(id) else null
		if nt:
			g.mat.set_shader_parameter("tex_normal", nt)
			g.mat.set_shader_parameter("has_normal", 1.0)
	elif HeightField.exists(id):
		g.mat.set_shader_parameter("tex_albedo", _tex(id, ["albedo_lo.webp", "albedo_lo.jpg", "albedo.jpg"]))
		g.mat.set_shader_parameter("tex_normal", null)
		g.mat.set_shader_parameter("has_normal", 0.0)

func update(world: World, cam: Vector3, exposure: float) -> void:
	var list: Array = []
	var polar := Vector4(0, 0, 0, 1)
	for id: String in globes:
		var g: Globe = globes[id]
		var rel := world.body_offset(g.body, cam)
		g.dist = D3.length(rel)
		g.dir = Vector3(rel[0] / g.dist, rel[1] / g.dist, rel[2] / g.dist)
		var size := g.body.radius + g.veil
		g.ang = size / g.dist
		var seen := g.ang > 0.0006
		g.node.visible = seen and not (world.terrain_visible and g.body == world.ref) and g.dist > size * (1.0001 if g.veil > 0.0 else 1.002)
		if g.ring:
			g.ring.visible = seen                # it is still up there when the globe has become ground
		if g.node.visible or (g.ring and seen):
			list.append(g)
	list.sort_custom(func(a: Globe, b: Globe) -> bool: return a.dist > b.dist)
	for i in list.size():
		var g: Globe = list[i]
		var basis := world.body_basis(g.body)
		var to_sun := world.sun_dir_at(g.body)
		var e := world.sun_strength(g.body) * exposure
		var mesh := _high if g.ang > 0.12 else _low
		if g.node.mesh != mesh:
			g.node.mesh = mesh
		g.mat.render_priority = -100 + mini(i, 38)
		g.mat.set_shader_parameter("body_basis", basis)
		g.mat.set_shader_parameter("center_dir", g.dir)
		g.mat.set_shader_parameter("ang", g.ang)
		# the giants are wider than they are high. Their cloud tops, close up, are a ball like any ground: it becomes one on the way
		var oblate := Vector3(1.0, 1.0 - g.body.oblate * smoothstep(2.4, 8.0, 1.0 / g.ang), 1.0)
		g.mat.set_shader_parameter("oblate", oblate)
		if g.body == world.ref and oblate.y < 1.0:
			polar = Vector4(basis.y.x, basis.y.y, basis.y.z, oblate.y)
		g.mat.set_shader_parameter("to_sun", to_sun)
		g.mat.set_shader_parameter("sun_e", Vector3(e, e, e))
		g.mat.set_shader_parameter("haze_front", 2.0 if g.body == world.ref and world.air != null else 0.0)
		if g.body.id == "earth":
			g.mat.set_shader_parameter("night_gain", 0.55 * minf(exposure, 2.0))
		if g.ring:
			g.ring_mat.set_shader_parameter("body_basis", basis)
			g.ring_mat.set_shader_parameter("oblate", oblate)
			g.ring_mat.set_shader_parameter("center_dir", g.dir)
			g.ring_mat.set_shader_parameter("ang", g.ang)
			g.ring_mat.set_shader_parameter("to_sun", to_sun)
			g.ring_mat.set_shader_parameter("sun_e", Vector3(e, e, e))
	if world.dome.visible:
		(world.dome.material_override as ShaderMaterial).set_shader_parameter("polar", polar)
