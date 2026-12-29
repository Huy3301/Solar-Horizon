class_name Gate
extends Node3D
## Sixty metres of somebody else's engineering.

const RADIUS := 27.0
const CENTER := Vector3(0, 26.0, 0)

var open := 0.0
var opening := false
var _mat: ShaderMaterial
var _portal: MeshInstance3D
var _pmat: ShaderMaterial
var _light: OmniLight3D
var _shards: Array[Node3D] = []
var _t := 0.0

func setup(dust: Vector3) -> void:
	name = "Gate"
	_mat = Props.own(Props.material(0.05, dust, {"grime": 0.15, "pulse": 1.0, "lamp": 0.25}))
	add_child(Props.spawn("gate", _mat))
	_portal = MeshInstance3D.new()
	var d := PlaneMesh.new()
	d.size = Vector2(RADIUS, RADIUS) * 2.06
	d.orientation = PlaneMesh.FACE_Z
	_portal.mesh = d
	_pmat = ShaderMaterial.new()
	_pmat.shader = load("res://shaders/portal.gdshader")
	_pmat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	_pmat.set_shader_parameter("tex_sky", load("res://assets/sky/milkyway.jpg") if ResourceLoader.exists("res://assets/sky/milkyway.jpg") else null)
	_portal.material_override = _pmat
	_portal.position = CENTER
	_portal.visible = false
	_portal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_portal)
	_light = OmniLight3D.new()
	_light.position = Vector3(0, 14, 9)
	_light.omni_range = 90.0
	_light.light_color = Color(0.45, 0.8, 1.0)
	_light.light_energy = 0.0
	add_child(_light)

## Lays the shards on the dais one after another, then opens.
func place_shards(n: int) -> void:
	for i in n:
		var s := Relay.make_shard()
		var a := PI * (0.2 + 0.6 * i / maxf(n - 1, 1))
		s.position = Vector3(cos(a) * 4.4, 1.7, sin(a) * 4.4)
		s.scale = Vector3.ONE * 0.01
		add_child(s)
		_shards.append(s)
	opening = true

func set_open() -> void:
	opening = true
	open = 1.0
	if _shards.is_empty():
		place_shards(5)

func animate(dt: float) -> void:
	_t += dt
	for i in _shards.size():
		var k := clampf((_t if open >= 1.0 else open * 12.0) - i * 0.5, 0.01, 1.0)
		_shards[i].scale = Vector3.ONE * 0.62 * k
		_shards[i].rotate_y(dt * (0.8 + i * 0.12))
	if opening:
		open = minf(open + dt / 5.5, 1.0)
	var k2 := smoothstep(0.45, 1.0, open)
	_portal.visible = k2 > 0.001
	_pmat.set_shader_parameter("open", k2)
	_mat.set_shader_parameter("lamp", 0.25 + 1.25 * smoothstep(0.0, 0.6, open))
	_light.light_energy = k2 * 9.0

## True when a step from a to b (render space) goes through the ring.
func crossed(a: Vector3, b: Vector3) -> bool:
	if open < 0.98:
		return false
	var inv := global_transform.affine_inverse()
	var p := inv * a - CENTER
	var q := inv * b - CENTER
	if signf(p.z) == signf(q.z):
		return false
	var t := p.z / (p.z - q.z)
	return p.lerp(q, t).length() < RADIUS + 1.0
