class_name Anchor
extends Node3D
## A node nailed to the surface of a world. Its own space: X east, Y up, Z south, in metres.

var world: World
var body_id := ""
var bp := PackedFloat64Array([0, 1, 0])          ## position from the body's centre
var axes := PackedFloat64Array([1, 0, 0, 0, 1, 0, 0, 0, 1])

func pin(w: World, dir: PackedFloat64Array, h: float) -> void:
	world = w
	body_id = w.ref.id
	bp = D3.mul(dir, w.ref.radius + h)
	axes = D3.tangent_frame(dir)
	refresh()

func refresh() -> void:
	if world.ref.id != body_id:
		return
	transform = Transform3D(World._relative(world.frame, axes), world.from_body(bp))

## Direction from the body's centre to a point given in local metres.
func dir_of(x: float, z: float) -> PackedFloat64Array:
	var p := D3.add(bp, D3.xform(axes, PackedFloat64Array([x, 0.0, z])))
	return D3.normalized(p)

## Local position on the ground at (x, z).
func on_ground(x: float, z: float, above := 0.0) -> Vector3:
	var d := dir_of(x, z)
	var h := world.field.height(d[0], d[1], d[2])
	if world.field.sea:
		h = maxf(h, 0.0)
	return D3.to3(D3.xform_inv(axes, D3.sub(D3.mul(d, world.field.radius + h + above), bp)))

func up_of(x: float, z: float) -> Vector3:
	return D3.to3(D3.xform_inv(axes, dir_of(x, z)))

func normal_of(x: float, z: float, e := 1.5) -> Vector3:
	var a := on_ground(x + e, z) - on_ground(x - e, z)
	var b := on_ground(x, z + e) - on_ground(x, z - e)
	return b.cross(a).normalized()
