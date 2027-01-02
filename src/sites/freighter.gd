class_name Freighter
extends OrbitalDock
## The salvage deck is open to space. Its registry faces the landing circle.

const ID := WRECK
const REGISTRY := Vector3(0, 1.4, -18)
const SEALED := Vector3(-6, 1.4, -31.5)
const VENTED := Vector3(6, 1.4, -31.5)

var _hatch: MeshInstance3D
var _relay: MeshInstance3D
var _seam: MeshInstance3D
var _opening := 0.0

func build(w: World) -> void:
	name = "Meridian"
	route = ID
	super.build(w)
	var model := Props.spawn("meridian", Props.material(0.0, Vector3.ZERO, {"grime": 0.62}))
	add_child(model)
	_hatch = model.find_child("Hatch", true, false)
	_seam = model.find_child("Seam", true, false)
	_seam.position = Vector3(4.2, 1.02, -31.37)
	_relay = model.find_child("Relay", true, false)
	_box(Vector3(0, -1, -11), Vector3(19.5, 1, 30))
	_box(Vector3(0, 2, 18.4), Vector3(19, 2, 0.3))
	_box(Vector3(0, 4, -37.3), Vector3(19, 4, 3.3))
	_box(Vector3(0, 0.93, -18), Vector3(1.82, 0.93, 0.7))
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * 19, 3, -11), Vector3(0.6, 3, 30))
		_box(Vector3(side * 6, 2.46, -33), Vector3(3.4, 2.46, 1.55))
		_structure.box(Transform3D(Basis.IDENTITY, Vector3(side * 28, 5, -18)), Vector3(11, 15, 32))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, -8, -11)), Vector3(23, 11, 34))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 3, -83)), Vector3(39, 26, 54))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(0, 39, -83)), Vector3(22, 22, 19))
	_structure.box(Transform3D(Basis.IDENTITY, Vector3(-84, 11, -79)), Vector3(53, 45, 6))

func first_look() -> Vector3:
	return to_global(REGISTRY)

func objective(st: GameState) -> Vector3:
	match st.meridian.stage:
		Meridian.Stage.SEARCH: return first_look()
		Meridian.Stage.IDENTIFIED: return to_global(Vector3(0, 1, -28))
		Meridian.Stage.OPEN: return to_global(VENTED)
	return Vector3.INF

func prompt(p: Vector3, st: GameState) -> String:
	if st.meridian.stage == Meridian.Stage.SEARCH and to_local(p).distance_to(REGISTRY) < 4.0:
		return "READ LOG"
	if st.meridian.stage == Meridian.Stage.OPEN and _opening >= 1.0 and to_local(p).distance_to(VENTED) < 4.0:
		return "RECOVER"
	return ""

## -1 at the pressurised door, +1 at the vented door, zero out of reach.
func hatch_at(p: Vector3) -> int:
	var q := to_local(p)
	if q.distance_to(SEALED) < 4.8:
		return -1
	return 1 if q.distance_to(VENTED) < 4.8 else 0

func guide(st: GameState) -> String:
	match st.meridian.stage:
		Meridian.Stage.SEARCH: return "Read the torn flight record on the cargo deck"
		Meridian.Stage.IDENTIFIED: return "Hold Cut on the hatch with no pressure"
		Meridian.Stage.OPEN: return "Recover the relay from the open compartment"
		Meridian.Stage.ABOARD: return "Relay secured. Board Horizon for AURORA."
	return "Mount empty. The relay is at Flight Control."

func _animate(dt: float, st: GameState) -> void:
	_opening = move_toward(_opening, 1.0, dt * 1.55) if st.meridian.stage >= Meridian.Stage.OPEN else 0.0
	_hatch.position.y = -3.3 * smoothstep(0.0, 1.0, _opening)
	_hatch.visible = _opening < 1.0
	_seam.visible = _opening < 1.0 and st.meridian.cut_seconds > 0.0
	if _seam.visible:
		_seam.position.y = 1.02 + _hatch.position.y
		_seam.scale.x = maxf(st.meridian.cut_seconds / Meridian.CUT_SECONDS, 0.001)
	_relay.visible = st.meridian.stage < Meridian.Stage.ABOARD
