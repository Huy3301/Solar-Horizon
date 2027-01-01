class_name Aurora
extends OrbitalDock
## A station keeping pace with Earth below the altitude where the reference frame slips.
## The pad is the origin. Positive Z points down the approach lane, away from the ring.

const ID := HUB
const DESK := Vector3(0, 1.4, -36)
const CHANNEL_ONE := Vector3(-8, 1.5, -32)
const CHANNEL_TWO := Vector3(8, 1.5, -32)
const RESCUE_TIME := 8.0

var _wheel: MeshInstance3D
var _boat: MeshInstance3D
var inbound_seconds := 0.0
var _beacon: ShaderMaterial

var _traffic: MeshInstance3D
var _contact: MeshInstance3D

signal recovered

func build(w: World) -> void:
	name = "Aurora"
	route = ID
	super.build(w)
	var model := Props.spawn("aurora", Props.material(0.0, Vector3.ZERO, {"grime": 0.22}))
	add_child(model)
	_traffic = model.find_child("Traffic", true, false)
	_contact = model.find_child("Contact", true, false)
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

func objective(st: GameState) -> Vector3:
	if st.codex.has("kestrel") and st.meridian.stage in [Meridian.Stage.UNASSIGNED, Meridian.Stage.ABOARD]:
		return to_global(DESK)
	if inbound_seconds > 0.0 or st.codex.has("kestrel"):
		return Vector3.INF
	if st.codex.has("mayday"):
		# Guide to the centre of the gallery. Identifying the right circuit is the player's job.
		return to_global(Vector3(0, 1, -31))
	return to_global(DESK)

func prompt(p: Vector3, st: GameState) -> String:
	if inbound_seconds > 0.0:
		return ""
	var q := to_local(p)
	if st.codex.has("kestrel"):
		if q.distance_to(DESK) < 4.0:
			match st.meridian.stage:
				Meridian.Stage.UNASSIGNED: return "BRIEFING"
				Meridian.Stage.ABOARD: return "INSTALL"
		return ""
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
		match st.meridian.stage:
			Meridian.Stage.UNASSIGNED: return "Vale has a lead. Return to the centre desk."
			Meridian.Stage.ABOARD: return "Fit the relay at the centre desk"
			Meridian.Stage.INSTALLED: return "Traffic online. Board Horizon to undock."
		return "Board and undock for Meridian" if st.can_reach("mars") else "Upgrade Drive for Mars, then select Meridian on the map"
	if st.codex.has("mayday"):
		return "Match two short pulses to the strips on a console"
	return "Listen at the centre desk in Flight Control"

func _animate(dt: float, st: GameState) -> void:
	_traffic.visible = st.meridian.stage == Meridian.Stage.INSTALLED
	_contact.visible = _traffic.visible
	if _contact.visible:
		_contact.position = Vector3(1.9 * sin(st.play_time * 0.86), 3.15, -36.36)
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
	if returning and inbound_seconds == 0.0:
		recovered.emit()
