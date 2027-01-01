class_name OrbitalDock
extends Anchor
## Earth and Mars use fixed body-space berths. Positive Z points out along the approach.

const HUB := "aurora"
const WRECK := "meridian"
var route := ""
var walls := Colliders.new()
var _structure := Colliders.new()

static func is_route(id: String) -> bool:
	return id == HUB or id == WRECK

static func body(id: String) -> String:
	match id:
		HUB: return "earth"
		WRECK: return "mars"
	return id

static func title(id: String) -> String:
	return "Meridian" if id == WRECK else "AURORA"

static func direction(b: SolarSystem.Body) -> PackedFloat64Array:
	if b.id == "mars":
		return SolarSystem.dir_from_lonlat(b, 74.8, 16.0)
	return SolarSystem.dir_from_lonlat(b, 137.35, -35.7)

static func height(b: SolarSystem.Body) -> float:
	return 9600.0 if b.id == "mars" else 16000.0

static func approach(b: SolarSystem.Body) -> Vector3:
	return Vector3(55, 118, 218) if b.id == "mars" else Vector3(90, 190, 320)

static func approach_point(b: SolarSystem.Body) -> PackedFloat64Array:
	var up := direction(b)
	return D3.add(D3.mul(up, b.radius + height(b)), D3.xform(D3.tangent_frame(up), D3.from3(approach(b))))

func build(w: World) -> void:
	pin(w, direction(w.ref), height(w.ref))

func objective(_st: GameState) -> Vector3:
	return Vector3.INF

func prompt(_p: Vector3, _st: GameState) -> String:
	return ""

func guide(_st: GameState) -> String:
	return ""

func first_look() -> Vector3:
	return to_global(Vector3(0, 1.4, -36))

func tick(dt: float, st: GameState, eye: Vector3) -> void:
	refresh()
	visible = position.distance_squared_to(eye) < 32000.0 * 32000.0
	if visible:
		_animate(dt, st)

func _animate(_dt: float, _st: GameState) -> void:
	pass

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
	berth.berth = route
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
