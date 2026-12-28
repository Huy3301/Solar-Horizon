class_name Footprints
extends MultiMeshInstance3D
## Boot prints in dust, sand and frost. There are only so many: the oldest one becomes the newest.

const COUNT := 220
const CONTRAST := {"moon": 1.0, "mars": 0.75, "io": 0.95, "europa": 0.7, "titan": 0.45, "pluto": 0.75}

var _at: Array[Transform3D] = []
var _next := 0
var _mat := ShaderMaterial.new()

func _init() -> void:
	name = "Footprints"
	_mat.shader = load("res://shaders/footprint.gdshader")
	var q := PlaneMesh.new()
	q.size = Vector2(0.36, 0.56)
	q.material = _mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = q
	multimesh.instance_count = COUNT
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)

func clear() -> void:
	_at.clear()
	_next = 0
	multimesh.visible_instance_count = 0

## side: -1 for the left boot, 1 for the right.
func add(world: World, at: Vector3, forward: Vector3, side: float) -> void:
	if not CONTRAST.has(world.ref.id):
		return
	_mat.set_shader_parameter("contrast", CONTRAST[world.ref.id])
	var n := world.surface_normal(at, 0.35)
	var z := -(forward - n * forward.dot(n)).normalized().rotated(n, -0.10 * side)
	var t := Transform3D(Basis(n.cross(z), n, z), world.surface_point(at - z * 0.05, 0.005))
	if _at.size() < COUNT:
		_at.append(t)
		multimesh.visible_instance_count = _at.size()
	else:
		_at[_next] = t
	multimesh.set_instance_transform(_next, t)
	_next = (_next + 1) % COUNT

const REACH := 2500.0                  ## further away than this nobody will come back for them

func on_rebased(xf: Transform3D) -> void:
	if _at.size() > 0 and (xf * _at[_next - 1].origin).length() > REACH:       # [-1] is the last one
		clear()
	for i in _at.size():
		_at[i] = xf * _at[i]
		multimesh.set_instance_transform(i, _at[i])
