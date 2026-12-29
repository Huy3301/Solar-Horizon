class_name Wisps
extends MultiMeshInstance3D
## Shreds rushing by while the camera is inside a cloud. Without them there would be nothing to tell that the ship moves.

const COUNT := 44
const BOX := 120.0                     ## they fill a box so many metres wide around the camera

var _mat: ShaderMaterial
var _gone := Vector3.ZERO
var _last := Vector3.INF

func _init() -> void:
	name = "Wisps"
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/wisp.gdshader")
	_mat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	_mat.set_shader_parameter("box", BOX)
	_mat.render_priority = 6
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = q
	multimesh.instance_count = COUNT
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for i in COUNT:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		multimesh.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6)
	visible = false

func on_rebased(xf: Transform3D) -> void:
	if _last != Vector3.INF:
		_last = xf * _last

func tick(world: World, eye: Vector3) -> void:
	visible = world.mist > 0.1
	if visible and _last != Vector3.INF:
		var way := eye - _last
		if way.length() < BOX:             # else it was not a flight but a cut
			_gone = (_gone + way / BOX).posmod(1.0)
			_mat.set_shader_parameter("gone", _gone)
	_last = eye
