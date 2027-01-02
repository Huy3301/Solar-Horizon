class_name Footprints
extends MultiMeshInstance3D
## Boot prints in dust, sand and frost. There are only so many: the oldest one becomes the newest.

const COUNT := 220
const CONTRAST := {"moon": 1.0, "mars": 0.75, "io": 0.95, "europa": 0.7, "titan": 0.45, "pluto": 0.75}

var _at: Array[Transform3D] = []
var _depth := PackedFloat32Array()
var _exposure := PackedFloat32Array()
var _elapsed := 0.0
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
	multimesh.use_custom_data = true
	_depth.resize(COUNT)
	_exposure.resize(COUNT)
	multimesh.mesh = q
	multimesh.instance_count = COUNT
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)

func clear() -> void:
	_at.clear()
	_elapsed = 0.0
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
	_depth[_next] = 1.0
	_exposure[_next] = 1.0 - world.front.cover(world, at, world.altitude(at)) * 0.90 if world.front.active else 1.0
	multimesh.set_instance_custom_data(_next, Color.WHITE)
	multimesh.set_instance_transform(_next, t)
	_next = (_next + 1) % COUNT

## The front can reach the trail before it reaches the walker.
func erode(w: World, dt: float) -> void:
	if _at.is_empty() or not w.front.active:
		return
	_elapsed += dt
	if _elapsed < 0.25:
		return
	for i in _at.size():
		if _depth[i] <= 0.0:
			continue
		var k := DustFront.density(w.front.offset(w, _at[i].origin)) * w.front.strength
		if k > 0.0:
			_depth[i] = maxf(0.0, _depth[i] - k * _exposure[i] * _elapsed / 14.0)
			multimesh.set_instance_custom_data(i, Color(_depth[i], 0, 0))
	_elapsed = 0.0

const REACH := 2500.0                  ## further away than this nobody will come back for them

func on_rebased(xf: Transform3D) -> void:
	if _at.size() > 0 and (xf * _at[_next - 1].origin).length() > REACH:       # [-1] is the last one
		clear()
	for i in _at.size():
		_at[i] = xf * _at[i]
		multimesh.set_instance_transform(i, _at[i])
