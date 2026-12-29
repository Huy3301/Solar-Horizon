class_name Props
## Loads models and gives them the right material and collision.

static var _mats: Dictionary = {}

## [kind, x, y, z, half/radius...] in model space: b = box centre + half size, d = drum base + radius, height
const SOLIDS := {
	"base_hangar": [["b", 0, 5.2, 0, 18.8, 5.4, 13.8]],
	"base_dome": [["d", 0, -1, 0, 10.0, 9.6], ["b", 0, 1.4, -14, 1.9, 1.8, 4.1]],
	"base_tower": [["d", 0, -1, 0, 3.6, 28.0]],
	"base_dish": [["d", 0, -1, 0, 3.6, 10.0]],
	"container": [["b", 0, 1.3, 0, 1.24, 1.3, 3.0]],
	"solar_array": [["b", 0, 0.9, 0, 0.35, 1.2, 0.35]],
	"light_mast": [["d", 0, 0, 0, 0.28, 6.6]],
	"beacon": [["d", 0, 0, 0, 0.3, 1.8]],
	"apollo": [["d", 0, 0, 0, 2.5, 3.2]],
	"drill": [["d", 0, 0, 0, 1.7, 6.0]],
	"monolith": [["d", 0, -1, 0, 1.5, 9.0]],
	"perseverance": [["b", 0, 0.95, 0, 1.3, 1.05, 1.5]],
	"huygens": [["d", 0, 0, 0, 0.7, 0.8]],
	"newhorizons": [["b", 0, 1.3, 0, 1.2, 0.9, 1.1]],
	"venera": [["d", 0, 0, 0, 1.4, 0.6], ["d", 0, 0.4, 0, 0.72, 2.6]],
	"station": [["d", 0, -0.5, -29, 5.5, 13.0], ["b", 15.5, 3, -28, 8.0, 3.2, 3.0], ["b", -15.5, 3, -28, 8.0, 3.2, 3.0], ["b", 0, 2, -28, 9.0, 2.1, 1.6],
		["d", 30.25, -0.5, -13, 2.7, 7.0], ["d", 31.75, -0.5, -6, 2.7, 7.0], ["d", 31.75, -0.5, 1, 2.7, 7.0], ["d", 30.25, -0.5, 8, 2.7, 7.0],
		["d", -33, -0.5, -6, 2.0, 7.0]],
	"gate": [["b", 18.2, 2, 0, 2.4, 7, 2.4], ["b", -18.2, 2, 0, 2.4, 7, 2.4], ["d", 0, -1.4, 0, 6.0, 1.75]]
}

static func material(dust: float, dust_color: Vector3, opts := {}) -> ShaderMaterial:
	var key := "%.2f|%s|%s" % [dust, dust_color, opts]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/prop.gdshader")
	m.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	m.set_shader_parameter("dust", dust)
	m.set_shader_parameter("dust_color", dust_color)
	for k: String in opts:
		m.set_shader_parameter(k, opts[k])
	if not opts.get("unique", false):
		_mats[key] = m
	return m

static func own(m: ShaderMaterial) -> ShaderMaterial:
	return m.duplicate() as ShaderMaterial

static func spawn(model: String, mat: Material) -> Node3D:
	var n: Node3D = (load("res://assets/models/%s.glb" % model) as PackedScene).instantiate()
	n.name = model
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		mi.material_override = mat
	if n is MeshInstance3D:
		(n as MeshInstance3D).material_override = mat
	return n

static func meshes(n: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		out.append(mi)
	return out

static func add_solids(c: Colliders, model: String, xf: Transform3D, s: float) -> void:
	for a: Array in SOLIDS.get(model, []):
		var p := xf * (Vector3(a[1], a[2], a[3]) * s)
		if a[0] == "b":
			c.box(Transform3D(xf.basis, p), Vector3(a[4], a[5], a[6]) * s)
		else:
			c.drum(Transform3D(xf.basis, p), a[4] * s, a[5] * s)
