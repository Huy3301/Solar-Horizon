class_name Aurora
extends Anchor
## A station keeping pace with Earth below the altitude where the reference frame slips.
## The pad is the origin. Positive Z points down the approach lane, away from the ring.

const ID := "aurora"
const HEIGHT := 16000.0
const APPROACH := Vector3(90, 190, 320)
const DESK := Vector3(0, 1.4, -36)
const CHANNEL_ONE := Vector3(-8, 1.5, -32)
const CHANNEL_TWO := Vector3(8, 1.5, -32)
const RESCUE_TIME := 8.0

var walls := Colliders.new()
var _structure := Colliders.new()
var _wheel: MeshInstance3D
var _boat: MeshInstance3D
var inbound_seconds := 0.0
var _beacon: ShaderMaterial

static func direction(earth: SolarSystem.Body) -> PackedFloat64Array:
	return SolarSystem.dir_from_lonlat(earth, 137.35, -35.7)

## Shared by Drive and navigation. Use body coordinates until the world is close.
static func approach_point(earth: SolarSystem.Body) -> PackedFloat64Array:
	var up := direction(earth)
	return D3.add(D3.mul(up, earth.radius + HEIGHT), D3.xform(D3.tangent_frame(up), D3.from3(APPROACH)))

func build(w: World) -> void:
	name = "Aurora"
	pin(w, direction(w.ref), HEIGHT)
	var model := Props.spawn("aurora", Props.material(0.0, Vector3.ZERO, {"grime": 0.22}))
	add_child(model)
	_wheel = model.find_child("Habitat", true, false)
	_boat = model.find_child("Lifeboat", true, false)
	_beacon = Props.own(_boat.material_override)
	_boat.material_override = _beacon
	_wheel.position = Vector3(0, 18, -99)
	# Continuous perimeter and pressure windows. The open doorway is 5.5 metres across.
	_box(Vector3(0, -0.9, -11), Vector3(19.5, 0.9, 30))
	_box(Vector3(0, 2, 18.4), Vector3(19, 2, 0.3))
	_box(Vector3(0, 3, -40), Vector3(19, 3, 0.4))
	_box(Vector3(0, 0.58, -36), Vector3(2.2, 0.58, 0.7))
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * 19, 2, -11), Vector3(0.6, 2, 30))
		_box(Vector3(side * 7, 3, -24), Vector3(4.23, 3, 0.4))
		_box(Vector3(side * 11, 3, -32), Vector3(0.4, 3, 8))
		_box(Vector3(side * 8, 0.68, -32), Vector3(0.95, 0.68, 0.75))

	# Swept hull clearances for manual flight. Leave the space around the ring open.
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, -3, -11)), Vector3(23, 6, 34))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 3, -32)), Vector3(15, 7, 12))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 18, -99)), Vector3(16, 16, 36))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 0, -61)), Vector3(10, 11, 26))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 18, -121)), Vector3(187, 6, 6))
	for side: float in [-1.0, 1.0]:
		_structure.box(Transform3D(Basis.IDENTITY, Vector3(side * 140, 18, -121)), Vector3(47, 49, 4))
	for i in 24:
		var axes := Basis(Vector3.BACK, TAU * i / 24.0)
		var center := _wheel.position + axes.x * 83.0
		_structure.box(Transform3D(axes, center), Vector3(10, 12, 11))

func protect_approach(ship: Ship, previous: Vector3) -> void:
	var delta := ship.position - previous
	var distance := delta.length()
	if distance < 0.0001 or position.distance_to(previous) > 250.0 + distance:
		return
	var direction := delta / distance
	var hit := _structure.ray(to_local(previous), direction * basis, distance)
	# A ship already inside a clearance volume must be able to fly out again.
	if hit <= 0.0 or hit > distance:
		return
	ship.position = previous + direction * maxf(hit - 0.15, 0.0)
	if ship.speed > 8.0:
		ship.scraped.emit(0.05)
	ship.speed = 0.0
	ship.vel = Vector3.ZERO

func _box(center: Vector3, half: Vector3) -> void:
	walls.box(Transform3D(Basis.IDENTITY, center), half)

func stand() -> Footing.Stand:
	var berth := Footing.Stand.new()
	berth.orbital = true
	berth.ground = position
	berth.up = basis.y
	berth.ahead = basis.z
	berth.at = position + basis.y * Ship.GEAR_HEIGHT
	berth.door = transform * Vector3(5.5, 0, -4.6)
	return berth

func can_dock(ship: Ship) -> bool:
	if ship.phase != Ship.Phase.FLY or ship.speed > 70.0:
		return false
	var local := to_local(ship.position)
	return local.length() < 650.0 and local.y >= 9.0 and local.z >= -5.0 and absf(local.x) < 220.0

func walk_point(p: Vector3) -> Vector3:
	var q := to_local(p)
	if not q.is_finite() or absf(q.x) > 18.4 or q.z < -39.6 or q.z > 18.1:
		return stand().door
	q.y = 0.0
	return to_global(q)

func objective(st: GameState) -> Vector3:
	if inbound_seconds > 0.0 or st.codex.has("kestrel"):
		return Vector3.INF
	if st.codex.has("mayday"):
		# Guide to the centre of the gallery. Identifying the right circuit is the player's job.
		return to_global(Vector3(0, 1, -31))
	return to_global(DESK)

func prompt(p: Vector3, st: GameState) -> String:
	if inbound_seconds > 0.0 or st.codex.has("kestrel"):
		return ""
	var q := to_local(p)
	if not st.codex.has("mayday"):
		return "LISTEN" if q.distance_to(DESK) < 4.0 else ""
	if q.distance_to(CHANNEL_ONE) < 3.4:
		return "LINK ONE"
	if q.distance_to(CHANNEL_TWO) < 3.4:
		return "LINK TWO"
	return ""

func guide(st: GameState) -> String:
	if inbound_seconds > 0.0:
		return "Watch Kestrel return outside the two-bar window"
	if st.codex.has("kestrel"):
		return "Pilot safe. Board Horizon to undock."
	if st.codex.has("mayday"):
		return "Match two short pulses to the strips on a console"
	return "Listen at the centre desk in Flight Control"

## True exactly once, when the capsule reaches its clamps.
func tick(dt: float, st: GameState, eye: Vector3) -> bool:
	refresh()
	visible = position.distance_squared_to(eye) < 32000.0 * 32000.0
	if not visible:
		return false
	_wheel.rotation.z = fposmod(st.play_time * 0.055, TAU)
	var returning := inbound_seconds > 0.0
	inbound_seconds = maxf(inbound_seconds - dt, 0.0)
	var rescued := st.codex.has("kestrel")
	var inbound := smoothstep(0.0, RESCUE_TIME, inbound_seconds) if returning or rescued else 1.0
	var phase := fposmod(st.play_time, 2.6)
	var flash := minf(absf(phase - 0.22), absf(phase - 0.64))
	_beacon.set_shader_parameter("lamp", 1.0 if rescued else 0.22 + 6.0 * (1.0 - smoothstep(0.07, 0.17, flash)))
	_boat.position = Vector3(22, 2.8, -33) + Vector3(91, 7, -8) * inbound
	_boat.rotation.z = PI * 0.5 + 0.16 * inbound * sin(st.play_time)
	_boat.rotation.x = 0.15 * inbound * sin(st.play_time * 0.7)
	return returning and inbound_seconds == 0.0
