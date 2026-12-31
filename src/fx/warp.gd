class_name Warp
extends MeshInstance3D
## Streaks of light and dust rushing past the ship. Rides on the camera.

var _mat: ShaderMaterial
var level := 0.0
var _travel := 0.0

func _init() -> void:
	name = "Warp"
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var seg := 40
	var rows := 5
	for j in rows + 1:
		for i in seg + 1:
			var a := TAU * i / seg
			var t := float(j) / rows
			var r := lerpf(9.0, 14.0, t)
			v.append(Vector3(cos(a) * r, sin(a) * r, 14.0 - t * 200.0))
			uv.append(Vector2(float(i) / seg, t))
	for j in rows:
		for i in seg:
			var a2 := j * (seg + 1) + i
			idx.append_array([a2, a2 + 1, a2 + seg + 2, a2, a2 + seg + 2, a2 + seg + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh = m
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/warp.gdshader")
	_mat.render_priority = 20
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 400.0
	visible = false

## Logarithmic response keeps the last part of the approach readable.
static func drive_intensity(speed: float) -> float:
	return clampf(remap(log(maxf(speed, 1.0)), log(1500.0), log(4.0e6), 0.15, 1.0), 0.0, 1.0)

func set_level(k: float, warm: float, dt: float) -> void:
	# Integrate the filtered speed, so changing throttle never shifts existing trails.
	var before := level
	level = lerpf(level, k, 1.0 - exp(-dt * 2.5))
	var swept := k * dt + (before - level) / 2.5
	_travel = fposmod(_travel + dt * 0.24 + swept * 1.15, 16.0)
	visible = level > 0.01
	if visible:
		_mat.set_shader_parameter("travel", _travel)
		_mat.set_shader_parameter("level", level)
		_mat.set_shader_parameter("warm", warm)
