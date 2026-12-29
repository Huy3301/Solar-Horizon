class_name D3
## Minimal double-precision 3-vector maths.
## Godot's Vector3 is 32-bit, GDScript floats are 64-bit: anything measured in
## planetary distances goes through these PackedFloat64Array helpers instead.

static func v(x: float, y: float, z: float) -> PackedFloat64Array:
	return PackedFloat64Array([x, y, z])

static func from3(a: Vector3) -> PackedFloat64Array:
	return PackedFloat64Array([a.x, a.y, a.z])

static func to3(a: PackedFloat64Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func add(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] + b[0], a[1] + b[1], a[2] + b[2]])

static func sub(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] - b[0], a[1] - b[1], a[2] - b[2]])

static func mul(a: PackedFloat64Array, s: float) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] * s, a[1] * s, a[2] * s])

static func dot(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

static func cross(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]])

static func length(a: PackedFloat64Array) -> float:
	return sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])

static func normalized(a: PackedFloat64Array) -> PackedFloat64Array:
	var l := sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])
	if l < 1e-30:
		return PackedFloat64Array([0.0, 1.0, 0.0])
	return PackedFloat64Array([a[0] / l, a[1] / l, a[2] / l])

## Frames are 9 doubles: the X, Y and Z axes, one after another, written in parent coordinates.
static func frame(x: PackedFloat64Array, y: PackedFloat64Array, z: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([x[0], x[1], x[2], y[0], y[1], y[2], z[0], z[1], z[2]])

## Local -> parent.
static func xform(f: PackedFloat64Array, a: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([
		f[0] * a[0] + f[3] * a[1] + f[6] * a[2],
		f[1] * a[0] + f[4] * a[1] + f[7] * a[2],
		f[2] * a[0] + f[5] * a[1] + f[8] * a[2]])

## Parent -> local.
static func xform_inv(f: PackedFloat64Array, a: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([
		f[0] * a[0] + f[1] * a[1] + f[2] * a[2],
		f[3] * a[0] + f[4] * a[1] + f[5] * a[2],
		f[6] * a[0] + f[7] * a[1] + f[8] * a[2]])

static func frame_basis(f: PackedFloat64Array) -> Basis:
	return Basis(Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8]))

## Tangent frame on a sphere: X = east, Y = up, Z = south (so -Z points north).
static func tangent_frame(up: PackedFloat64Array) -> PackedFloat64Array:
	var e := PackedFloat64Array([up[2], 0.0, -up[0]])   # north pole x up
	if absf(e[0]) + absf(e[2]) < 1e-9:
		e = PackedFloat64Array([1.0, 0.0, 0.0])
	e = normalized(e)
	return frame(e, up, cross(e, up))
