class_name Deposit
extends Node3D
## A lump of something useful. Shrinks and cracks as the beam eats it.

const YIELD := 4                       ## units in a full deposit
const REGROW := 300.0                  ## seconds of play until it fills up again
const SOON := 20.0                     ## the same, when the story needs it and nothing is left

var item := ""
var key := ""
var left := 1.0
var shape: Colliders.Shape
var solids: Colliders
var size := 1.0
var natural := true
var _paid := 0
var _mat: ShaderMaterial
var _visual: Node3D
var _centre: Vector3
var _hit := 0.0
var units := YIELD

func setup(item_id: String, k: String, s: float, dust: Vector3, model := "") -> void:
	item = item_id
	key = k
	size = s
	natural = model == ""
	if natural:
		model = Db.item(item_id)["model"]
	var clean := not model.begins_with("ore")
	_mat = Props.own(Props.material(0.0 if clean else 0.35, dust, {"grime": 0.2 if clean else 0.8}))
	_visual = Props.spawn(model, _mat)
	_visual.scale = Vector3.ONE * s
	add_child(_visual)
	# The model origin is at ground level. Find the centre of the exposed part
	# once, including the off-centre rocks in an ore cluster.
	var bounds := AABB()
	for mesh in Props.meshes(_visual):
		var xf := Transform3D.IDENTITY
		var part: Node3D = mesh
		while part != _visual:
			xf = part.transform * xf
			part = part.get_parent() as Node3D
		var box := xf * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_volume() else box
	_centre = bounds.get_center()
	_centre.y = (maxf(0.0, bounds.position.y) + bounds.end.y) * 0.5
	if model.begins_with("crystal_"):
		# Every cluster has one upright crystal at the origin. Its outer spikes
		# can move the centre of the bounds into an empty gap.
		_centre = Vector3.UP * _centre.y

## In site coordinates, following the model as it shrinks and grows back.
func target() -> Vector3:
	return transform * (_visual.transform * _centre)

func alive() -> bool:
	return left > 0.0

## Beam hits for dt seconds; returns units freed this frame.
func cut(dt: float, rate: float, bonus: float) -> int:
	if left <= 0.0:
		return 0
	_hit = 0.12
	left = maxf(left - dt * rate / (1.9 * float(Db.item(item)["hp"])), 0.0)
	var total := roundi(units * bonus)
	var due := mini(floori((1.0 - left) * total + 0.001), total)
	if left <= 0.0:
		due = total
	var n := due - _paid
	_paid = due
	return n

func animate(dt: float) -> void:
	if not visible:
		return
	_hit = maxf(_hit - dt, 0.0)
	var k := 0.0 if left <= 0.0 else 0.45 + 0.55 * left
	var j := _hit / 0.12 * 0.025
	_visual.scale = Vector3.ONE * size * lerpf(_visual.scale.x / size, k, 1.0 - exp(-dt * 12.0))
	_visual.position = Vector3(randf_range(-j, j), 0, randf_range(-j, j))
	_mat.set_shader_parameter("selected", clampf(_hit * 6.0, 0.0, 1.0))
	if left <= 0.0 and _visual.scale.x < 0.03:
		visible = false

func vanish() -> void:
	left = 0.0
	visible = false

func refill() -> void:
	left = 1.0
	_paid = 0
	_visual.scale = Vector3.ONE * size * 0.02
	visible = true
