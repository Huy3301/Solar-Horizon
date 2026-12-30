class_name SurveyRun
extends Node3D
## A course of glowing rings laid over the landscape. Fly through the first and the clock starts.

signal passed(i: int, total: int)
signal finished(seconds: float, best: bool)
signal cancelled

const RADIUS := 15.0
const MEDAL_FACTORS := [1.0, 1.3, 1.8]   ## gold, silver, bronze

var site: Site
var points: Array[Vector3] = []        ## local to the site
var next := 0
var running := false
var clock := 0.0
var split := 0.0                     ## elapsed time at the last ring, held until the next one
var _distance := PackedFloat64Array()  ## course length to each ring
var par := 60.0
var timed := true
var _rings: Array[MeshInstance3D] = []
var _mats: Array[ShaderMaterial] = []

func setup(s: Site, start: Vector2, deg: float, n: int, alt: float, gap: float, turn: float, is_timed: bool) -> void:
	site = s
	timed = is_timed
	name = "Run"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(s.body_id) + n
	var p := start
	var a := deg_to_rad(deg)
	var wob := rng.randf() * TAU
	for i in n:
		var g := s.on_ground(p.x, p.y)
		points.append(g + s.up_of(p.x, p.y) * alt * (0.8 + 0.45 * sin(wob + i * 1.3)))
		a += deg_to_rad(turn) * sin(wob + i * 0.8) * 1.5
		p += Vector2(sin(a), -cos(a)) * gap
	var tm := TorusMesh.new()
	tm.inner_radius = RADIUS - 0.55
	tm.outer_radius = RADIUS + 0.25
	tm.rings = 48
	tm.ring_segments = 8
	var length := 0.0
	for i in n:
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/ring_marker.gdshader")
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var d: Vector3 = (points[mini(i + 1, n - 1)] - points[maxi(i - 1, 0)]).normalized()
		var x := d.cross(Vector3.UP).normalized()
		mi.transform = Transform3D(Basis(x, d, x.cross(d)), points[i])
		add_child(mi)
		_rings.append(mi)
		_mats.append(m)
		if i > 0:
			length += points[i].distance_to(points[i - 1])
		_distance.append(length)
	par = length / 165.0
	_style()

func _style() -> void:
	for i in _rings.size():
		var k := 0.0
		if i == next:
			k = 1.0
		elif i > next and (running or not timed):
			k = 0.35 if i == next + 1 else 0.14
		_rings[i].visible = k > 0.0
		_mats[i].set_shader_parameter("level", k)
		_mats[i].set_shader_parameter("tint", Vector3(1.0, 0.45, 0.12) if i == next and (running or not timed) else Vector3(0.25, 0.75, 1.0))

func current() -> Vector3:
	return site.transform * points[next] if next < points.size() else Vector3.INF

## Where the next ring stands. Its Y axis is the way through.
func ring() -> Transform3D:
	return site.transform * _rings[mini(next, _rings.size() - 1)].transform

## Compare the last crossing to a steady flight along the course at the target pace.
func pace_delta(target: float) -> float:
	return split - target * _distance[next - 1] / _distance[-1] if next > 0 else 0.0

## a, b: ship positions before and after this frame, render space.
func tick(a: Vector3, b: Vector3, dt: float) -> void:
	if next >= points.size():
		return
	if running:
		clock += dt
	var inv := ring().affine_inverse()
	var p := inv * a
	var q := inv * b
	if signf(p.y) != signf(q.y) and absf(p.y - q.y) > 1e-5:
		var fraction := p.y / (p.y - q.y)
		var h := p.lerp(q, fraction)
		if Vector2(h.x, h.z).length() < RADIUS + 3.0:
			# The clock starts and stops at the plane of the ring, partway through the frame.
			var after := dt * (1.0 - fraction)
			if next == 0:
				running = true
				clock = after
			split = clock - after
			next += 1
			passed.emit(next, points.size())
			if next >= points.size():
				running = false
				clock = split
				finished.emit(clock, false)
			_style()
			return
	if running and timed and (clock > par * 3.0 or b.distance_to(current()) > 2500.0):
		cancel()

func cancel() -> void:
	reset()
	cancelled.emit()

func reset() -> void:
	next = 0
	running = false
	clock = 0.0
	split = 0.0
	_style()

func limit(place: int) -> float:
	return par * MEDAL_FACTORS[place]

func medal(t: float) -> int:
	for i in MEDAL_FACTORS.size():
		if t <= limit(i):
			return i
	return MEDAL_FACTORS.size()
