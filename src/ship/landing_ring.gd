class_name LandingRing
extends Node3D
## Shows the pilot where the ship will stand: blue if it can, red if it can not.

var _ring: ShaderMaterial
var _post: ShaderMaterial
var _level := 0.0
var _good := 1.0

func _init() -> void:
	name = "LandingRing"
	top_level = true
	visible = false
	var plane := PlaneMesh.new()
	plane.size = Vector2(26, 26)
	_ring = _part(plane, false)
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.center_offset = Vector3(0, 0.5, 0)
	_post = _part(q, true)

func _part(mesh: Mesh, post: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/landing_ring.gdshader")
	m.set_shader_parameter("post", post)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if post:
		mi.custom_aabb = AABB(Vector3(-20, -1, -20), Vector3(40, 3000, 40))
	add_child(mi)
	return m

func on_rebased(xf: Transform3D) -> void:
	transform = xf * transform

## to: the place, or null when no landing is going on.
func update(to: Footing.Stand, high: float, dt: float) -> void:
	_level = move_toward(_level, 1.0 if to and high > 1.2 else 0.0, dt * (2.5 if to else 1.6))
	visible = _level > 0.01
	if not visible:
		return
	if to:
		transform = Transform3D(to.basis(), to.ground + to.up * 0.12)
		_good = move_toward(_good, 1.0 if to.good() else 0.0, dt * 6.0)
	for m: ShaderMaterial in [_ring, _post]:
		m.set_shader_parameter("level", _level)
		m.set_shader_parameter("good", _good)
		m.set_shader_parameter("high", maxf(high, 0.0))
