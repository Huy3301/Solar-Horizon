class_name Ship
extends Node3D
## S.V. Horizon. Arcade flight that scales smoothly from hovering over a pad to crossing the
## solar system: top speed is always proportional to the distance from the nearest surface.

signal landed
signal took_off
signal touched_down(speed: float)
signal arrived(target: String)
signal drive_changed(on: bool)
signal scraped(damage: float)
signal message(text: String, hint: String)
signal ignited                         ## the main engines, during take-off
signal gear_moved
signal squeezed                        ## the hull creaks: too deep in the clouds of a giant

enum Phase { LANDED, TAKEOFF, FLY, LANDING, DRIVE }

const GEAR_HEIGHT := 2.05
const LOCAL_SPEED := 230.0
const SHIFT_SPEED := 4000.0             ## above this speed the world moves around the ship
const BY_HAND := 2.0e6 * SolarSystem.KM  ## further than this from every world the ship gets no faster: by hand one flies around a planet and its moons, the rest is for the drive
const ARRIVE_HEIGHT := 460.0               ## the drive ends this high above the ground ...
const ARRIVE_SHORT := 1250.0               ## ... and this far before the landing site
const DEEP := 900.0                    ## metres under the cloud tops of a giant where the hull begins to creak ...
const TOO_DEEP := 1700.0               ## ... and where it is crushed
const SLACK := 0.16                    ## so far the legs hang out when no weight is on them

var world: World
var station: OrbitalDock
var phase := Phase.LANDED
var throttle := 0.0
var speed := 0.0                       ## forward, m/s; can be astronomically large
var vel := Vector3.ZERO                ## actual velocity while below ~10 km/s
var boost := false
var hull := 1.0
var shield := 1.0
var altitude := 0.0                    ## over the datum
var ground := 0.0                      ## clearance over the ground
var steer := Vector2.ZERO
var vmax := LOCAL_SPEED
var g_load := 0.0
var heat := 0.0
var gear := 1.0
var gear_target := 1.0
var lights_on := false
var engine_level := 0.0                ## 0..2, for sound and flames
var flame := 0.0                       ## what is seen of it
var accent := Color(1, 1, 1)

# upgrades
var engine_mult := 1.0
var shield_mult := 1.0
var drive_k := 1.05

# autopilot
var drive_eta := 0.0                   ## estimated seconds to the approach, before landing
var drive_elapsed := 0.0
var auto_target := ""                  ## body id
var _view := PackedFloat64Array()      ## where the drive stops when there is no site
var auto_site := PackedFloat64Array()  ## optional direction on that body
var footing: Footing                   ## knows where it can stand
var stand: Footing.Stand               ## where it stands
var landing: Touchdown                 ## while it comes down
var leaving: Liftoff                   ## while it goes up
var ring := LandingRing.new()
var _ang := Vector3.ZERO
var _bank := 0.0
var _near := LOCAL_SPEED
var _pull := 0.0
var _hurt_wait := 0.0
var _hover := 0.0
var _creak := 0.0
var jets := 0.0                        ## the lift engines, 0..1
var squat := SLACK                     ## the body over its resting height: the springs in the legs
var _squat_v := 0.0

var body_node: Node3D                  ## visual, banks and shakes
var _gears: Array[Node3D] = []
var _gear_rest: Array[Vector3] = []
var _mat: ShaderMaterial
const PILOT := Vector3(0, 0.72, -3.25)
const EXTERIOR_LAYER := 2
var console: Node3D
var _panel: ShaderMaterial
var _kit: Node3D
var _hardware: ShaderMaterial
var _lit := 1.0
var _glow: ShaderMaterial
var _share := 0.35                     # how much of the main engines' fire shows
var _flames: Array[ShaderMaterial] = []
var _lifts: Array[ShaderMaterial] = []
var _lift_nodes: Array[MeshInstance3D] = []
var _dust: GPUParticles3D
var _kick: GPUParticles3D               # one ring of dust, when it leaves the ground and when it meets it
var _beam: SpotLight3D
var _wash: OmniLight3D
var _flash := 0.0

func _ready() -> void:
	body_node = Node3D.new()
	body_node.name = "Body"
	add_child(body_node)
	var model: Node3D = (load("res://assets/models/ship.glb") as PackedScene).instantiate()
	body_node.add_child(model)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/hero.gdshader")
	_mat.set_shader_parameter("fill", 0.035)
	for t: String in ["albedo", "orm", "normal"]:
		_mat.set_shader_parameter("tex_" + t, load("res://assets/models/ship_%s.png" % t))
	_hardware = ShaderMaterial.new()
	_hardware.shader = load("res://shaders/fittings.gdshader")
	_kit = Props.spawn("fittings", _hardware)
	for mi in Props.meshes(_kit):
		mi.layers = EXTERIOR_LAYER
	_kit.visible = false
	body_node.add_child(_kit)
	_glow = ShaderMaterial.new()
	_glow.shader = load("res://shaders/glowdisc.gdshader")
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name != &"Wings":
			mi.layers = EXTERIOR_LAYER
		if mi.name.begins_with("Glow"):
			mi.material_override = _glow
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.material_override = _mat
			if mi.name.begins_with("Gear"):
				_gears.append(mi)
				_gear_rest.append(mi.position)
	for sx: float in [-1.0, 1.0]:
		_flames.append(_flame(Vector3(sx * 2.62, 0.22, 7.25), 0.80, 9.0, Vector3(0, 0, 1))[1])
		for q: Array in [[0.72, -5.0, 0.20], [3.7, 4.4, 0.27]]:
			var f := _flame(Vector3(sx * q[0], -0.72, q[1]), q[2], 3.0, Vector3(0, -1, 0))
			_lift_nodes.append(f[0])
			_lifts.append(f[1])
	_panel = Props.own(Props.material(0.0, Vector3.ZERO, {"grime": 0.12}))
	console = Props.spawn("cockpit", _panel)
	for mi in Props.meshes(console):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	console.position = PILOT
	console.visible = false
	add_child(console)
	_beam = SpotLight3D.new()
	_beam.position = Vector3(0, -0.6, -6.5)
	_beam.rotation.x = -0.16
	_beam.spot_range = 220.0
	_beam.spot_angle = 26.0
	_beam.spot_attenuation = 0.7
	_beam.light_energy = 0.0
	_beam.light_color = Color(0.86, 0.94, 1.0)
	_beam.visible = false
	body_node.add_child(_beam)
	_wash = OmniLight3D.new()
	_wash.position = Vector3(0, 0.0, 9.0)
	_wash.omni_range = 26.0
	_wash.light_color = Color(0.45, 0.68, 1.0)
	_wash.light_energy = 0.0
	body_node.add_child(_wash)
	_make_dust()
	add_child(ring)

func _flame(pos: Vector3, r: float, length: float, dir: Vector3) -> Array:
	var mi := MeshInstance3D.new()
	mi.mesh = tube(r, length)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/exhaust.gdshader")
	m.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	m.set_shader_parameter("r0", r)
	m.set_shader_parameter("len", length)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	if dir.y != 0.0:
		mi.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
	body_node.add_child(mi)
	return [mi, m]

## A plain closed tube around a flame of the given nozzle radius; the shader draws the fire inside it.
static func tube(r: float, length: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	var seg := 12
	var rr := r * 2.3 / cos(PI / seg)
	for z: float in [0.0, length * 2.0]:
		for i in seg:
			v.append(Vector3(cos(TAU * i / seg) * rr, sin(TAU * i / seg) * rr, z))
	for i in seg:
		var k := (i + 1) % seg
		idx.append_array([i, seg + i, seg + k, i, seg + k, k])
		if i > 1:
			idx.append_array([0, i - 1, i, seg, seg + i, seg + i - 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _make_dust() -> void:
	_dust = _blower(110, 2.0, 5.5, 0.62)
	_kick = _blower(60, 2.4, 6.5, 0.6)
	_kick.one_shot = true
	_kick.explosiveness = 0.9

## Dust that starts under the ship and is swept outwards over the ground.
func _blower(count: int, life: float, size: float, dense: float) -> GPUParticles3D:
	var p := Fx.puffs(count, life, size)
	var look: ShaderMaterial = p.draw_pass_1.surface_get_material(0)
	look.set_shader_parameter("dense", dense)
	look.set_shader_parameter("rise", 0.24)
	var m := p.process_material as ParticleProcessMaterial
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	m.emission_ring_axis = Vector3.UP
	m.emission_ring_radius = 5.5
	m.emission_ring_inner_radius = 3.0
	m.emission_ring_height = 0.2
	m.direction = Vector3(1, 0, 0)          # a flat circle around the ship
	m.spread = 180.0
	m.flatness = 0.95
	m.scale_min = 0.55
	m.scale_max = 1.15
	m.scale_curve = Fx.curve([[0.0, 0.25], [0.3, 0.8], [1.0, 1.7]])
	m.alpha_curve = Fx.curve([[0.0, 0.0], [0.06, 1.0], [0.45, 0.55], [1.0, 0.0]])
	p.emitting = false
	p.top_level = true
	add_child(p)
	return p

## With air around, dust rolls out and billows. Without, it flies off flat and fast and falls back.
func _air_for_dust() -> void:
	var air := world.air != null
	for m: ParticleProcessMaterial in [_dust.process_material, _kick.process_material]:
		m.initial_velocity_min = 7.0 if air else 13.0
		m.initial_velocity_max = 17.0 if air else 27.0
		m.radial_accel_min = 0.0
		m.radial_accel_max = 3.0
		m.damping_min = 5.0 if air else 0.0
		m.damping_max = 10.0 if air else 3.0
		m.gravity = Vector3.UP * (1.6 if air else -0.35 * world.ref.gravity)

# ---------------------------------------------------------------- placement

func forward() -> Vector3:
	return -basis.z

## Sets the ship down, gear out, engines cold.
func park(s: Footing.Stand) -> void:
	stand = s
	landing = null
	leaving = null
	basis = s.basis()
	position = s.at
	phase = Phase.LANDED
	throttle = 0.0
	speed = 0.0
	vel = Vector3.ZERO
	_ang = Vector3.ZERO
	_bank = 0.0
	gear = 1.0
	gear_target = 1.0
	squat = 0.0
	_squat_v = 0.0

## Starts in mid-flight.
func place_flying(p: Vector3, b: Basis, v: float, thr: float) -> void:
	position = p
	basis = b.orthonormalized()
	phase = Phase.FLY
	speed = v
	throttle = thr
	vel = forward() * v
	gear = 0.0
	gear_target = 0.0
	stand = null
	landing = null
	leaving = null
	_ang = Vector3.ZERO
	_bank = 0.0

func on_rebased(xf: Transform3D) -> void:
	transform = xf * transform
	vel = xf.basis * vel
	if stand:
		stand.move(xf)
	if landing:
		landing.move(xf)
	if leaving:
		leaving.move(xf)
	ring.on_rebased(xf)
	_dust.position = xf * _dust.position
	_kick.position = xf * _kick.position

func in_atmosphere() -> float:
	return world.air.density(altitude) if world.air else 0.0

func can_drive() -> bool:
	return phase == Phase.FLY and altitude > world.ref.radius * 0.035

## Where it is about to rest if the game were left now, or null while it flies.
func rest() -> Footing.Stand:
	match phase:
		Phase.LANDED:
			return stand
		Phase.TAKEOFF:
			return leaving.from
		Phase.LANDING:
			return landing.spot
	return null

# ---------------------------------------------------------------- commands

func take_off() -> void:
	if phase != Phase.LANDED or stand == null:
		return
	phase = Phase.TAKEOFF
	leaving = Liftoff.new(self, stand)
	stand = null
	throttle = 0.0
	gear_target = 1.0
	took_off.emit()

## The main engines come in.
func ignite() -> void:
	_blow(0.7)
	ignited.emit()

func begin_landing(to: Footing.Stand) -> void:
	phase = Phase.LANDING
	boost = false
	landing = Touchdown.new(self, to)

func can_call_off() -> bool:
	return phase == Phase.LANDING and landing.height > Touchdown.COMMIT

## Gives the ship back to the pilot in the middle of a landing.
func call_off(thr := 0.0) -> void:
	if can_call_off():
		phase = Phase.FLY
		landing = null
		gear_target = 0.0
		throttle = maxf(thr, 0.3)
		speed = maxf(vel.dot(forward()), 0.0)

func _touch() -> void:
	var v := clampf(landing.sink, 0.4, 4.0)
	stand = landing.spot
	landing = null
	phase = Phase.LANDED
	throttle = 0.0
	speed = 0.0
	vel = Vector3.ZERO
	_ang = Vector3.ZERO
	_squat_v = -(0.9 + v * 1.5)
	_blow(1.0)
	touched_down.emit(v)
	landed.emit()

func engage_drive(target: String, site := PackedFloat64Array()) -> void:
	auto_target = target
	drive_elapsed = 0.0
	drive_eta = drive_time(target)
	_hover = 0.0
	auto_site = site
	_view = PackedFloat64Array() if site.size() == 3 else _viewpoint(world.sol.get_body(target))
	phase = Phase.DRIVE
	throttle = 1.0
	drive_changed.emit(true)

## Where to stop in front of a world nobody can land on: over its day side with the light coming in
## from one shoulder, above the lit face of its rings. From the centre of the world, in inertial axes.
func _viewpoint(b: SolarSystem.Body) -> PackedFloat64Array:
	var sun := D3.normalized(D3.mul(b.pos, -1.0))
	var pole := D3.mul(b.pole, 1.0 if D3.dot(b.pole, sun) >= 0.0 else -1.0)
	var side := D3.normalized(D3.cross(pole, sun))
	var here := D3.mul(world.body_offset(b, position), -1.0)
	if D3.dot(here, D3.from3(world.inertial_to_render(side))) < 0.0:
		side = D3.mul(side, -1.0)
	var d := D3.normalized(D3.add(D3.add(D3.mul(sun, 0.74), D3.mul(side, 0.67)), D3.mul(pole, 0.26)))
	return D3.mul(d, maxf(b.ring.y * 1.85, b.radius * 2.7))

## About how many seconds it takes to another world, from the pad to the sky over it. This is the law of _sim_drive()
## along a straight line. Climbing out, turning and swinging round worlds take as long again: that is what a tour of all
## of them says. Big worlds have a longer way round.
func trip_time(id: String) -> float:
	const DT := 0.1
	var b := world.sol.get_body(OrbitalDock.body(id))
	var all := maxf(D3.length(world.body_offset(b, position)) - b.radius, 1.0)
	if OrbitalDock.is_route(id) and b == world.ref:
		var distance := position.distance_to(world.from_body(OrbitalDock.approach_point(b)))
		return 6.0 + log(maxf(distance / 18.0, 1.0)) / 0.68 + log(1.0 + distance / maxf(altitude, 500.0)) / 0.7
	var near := maxf(altitude, world.ref.radius * 0.035)
	var x := 0.0
	var v := LOCAL_SPEED
	var t := 6.0
	while x < all - ARRIVE_HEIGHT and t < 600.0:
		var left := all - x
		var cap := maxf(left * lerpf(0.6, 1.3, smoothstep(0.1, 3.0, left / b.radius)), 60.0)
		v = lerpf(v, minf(maxf(LOCAL_SPEED, drive_k * minf(near + x, left)), cap), 1.0 - exp(-DT * 1.6))
		x += minf(v * DT, left * 0.9)
		t += DT
	return t * 2.0 + b.radius / 140000.0

## The estimate from the pad includes lift-off. In the air that part is done.
func drive_time(id: String) -> float:
	return maxf(trip_time(id) - 6.0, 1.0)

func disengage(quiet := false) -> void:
	if phase == Phase.DRIVE:
		phase = Phase.FLY
		throttle = 0.45
		speed = minf(speed, vmax)
		if not quiet:
			drive_changed.emit(false)
	auto_target = ""
	drive_eta = 0.0
	auto_site = PackedFloat64Array()

func damage(amount: float) -> void:
	var a := amount / shield_mult
	if shield > 0.0:
		_flash = 1.0
	var s := minf(shield, a)
	shield -= s
	hull = maxf(hull - (a - s), 0.0)
	_hurt_wait = 6.0

# ---------------------------------------------------------------- simulation

func simulate(dt: float, c: Controls) -> void:
	altitude = world.altitude(position)
	_near = maxf(altitude, 1.0)
	if altitude < 40000.0 and world.field:
		ground = altitude - world.surface_height(position)
		_near = maxf(ground, 1.0)
	else:
		ground = altitude
	if phase != Phase.FLY:
		boost = false
	match phase:
		Phase.LANDED:
			_sim_landed(dt)
		Phase.TAKEOFF:
			_sim_takeoff(dt, c)
		Phase.LANDING:
			_sim_landing(dt, c)
		Phase.DRIVE:
			_sim_drive(dt, c)
		_:
			_sim_fly(dt, c)
	_hurt_wait -= dt
	if _hurt_wait <= 0.0:
		shield = minf(shield + dt * 0.12, 1.0)
	_visuals(dt)

func _sim_landed(dt: float) -> void:
	speed = 0.0
	vel = Vector3.ZERO
	if stand:                              # the last centimetres
		var k := 1.0 - exp(-dt * 9.0)
		position = position.lerp(stand.at, k)
		basis = basis.slerp(stand.basis(), k).orthonormalized()
	_bank = lerpf(_bank, 0.0, 1.0 - exp(-dt * 6.0))
	engine_level = move_toward(engine_level, 0.0, dt * 0.45)

func _sim_takeoff(dt: float, c: Controls) -> void:
	var done := leaving.step(dt, c)
	var high := altitude - world.altitude(leaving.from.at)
	if high > 5.0 and gear_target > 0.0:
		gear_target = 0.0
		gear_moved.emit()
	speed = vel.length()
	var want := 0.75 + 0.6 * smoothstep(0.0, 0.8, leaving.burn) if leaving.burning else 0.5 * smoothstep(0.0, Liftoff.SPOOL * 1.4, leaving.time)
	engine_level = lerpf(engine_level, want, 1.0 - exp(-dt * 7.0))
	if done:
		phase = Phase.FLY
		speed = maxf(vel.dot(forward()), 0.0)
		leaving = null
		if throttle <= 0.0:
			throttle = clampf(speed / _local_limit(), 0.35, 1.0)

func _sim_landing(dt: float, c: Controls) -> void:
	if landing._hands_off and c.throttle > 0.5 and can_call_off():
		call_off(c.throttle)                       # the lever is up again: the pilot changed their mind
		return
	var done := landing.step(dt, c)
	speed = vel.length()
	throttle = move_toward(throttle, 0.0, dt * 1.5)
	_bank = lerpf(_bank, 0.0, 1.0 - exp(-dt * 3.5))
	_ang = _ang.lerp(Vector3.ZERO, 1.0 - exp(-dt * 4.0))
	if gear_target < 1.0 and (landing.height < 110.0 or speed < 40.0):
		gear_target = 1.0
		gear_moved.emit()
	var push := clampf(landing._acc.length() / 40.0, 0.0, 1.0)
	engine_level = lerpf(engine_level, 0.34 + 0.5 * push, 1.0 - exp(-dt * 3.0))
	if done:
		_touch()
	elif landing.time > 90.0:                      # it should never come to this
		call_off()

## Speed limit while the ground below is still being read from storage: the ship stays above it,
## at a height given in radii of the world.
func _wait_for_ground(height: float) -> float:
	return INF if world.ground_ready() else maxf(altitude - world.ref.radius * height, 0.0) * 0.6

func _local_limit() -> float:
	return LOCAL_SPEED * engine_mult

func _sim_fly(dt: float, c: Controls) -> void:
	if c.throttle >= 0.0:
		throttle = c.throttle
	boost = c.boost and throttle > 0.05
	var others := world.nearest_other(position)
	var h := minf(minf(_near, others), BY_HAND)
	var limit := _local_limit()
	vmax = maxf(limit, 0.26 * engine_mult * h)
	if station:
		# Make the last few hundred metres controllable even at full thrust.
		var range_to_dock := position.distance_to(station.position)
		vmax = minf(vmax, 36.0 + 0.47 * maxf(range_to_dock - 165.0, 0.0))
	var want := throttle * vmax * (1.75 if boost else 1.0)
	# A world that is still loading only limits a descent. Keep the outbound path open.
	var up := world.up_at(position)
	var cap := _wait_for_ground(0.05) if forward().dot(up) < 0.08 else INF
	want = minf(want, cap)
	var rate := 1.1 if want > speed else 1.5
	if throttle <= 0.001:
		rate = 4.6
	elif speed > cap:
		rate = 5.0
	elif boost:
		rate = 1.9
	# straight at a world the limit falls faster than the ship slows down: then it brakes with all it has
	rate = lerpf(rate, 5.0, clampf(speed / (vmax * (1.75 if boost else 1.0)) - 1.1, 0.0, 1.0))
	speed = lerpf(speed, want, 1.0 - exp(-rate * dt))
	_steer(dt, c, clampf(1.15 - speed / maxf(limit, 1.0) * 0.18, 0.62, 1.15) if h < 3000.0 else 0.8)
	_advance(dt)
	if world.field and altitude < 9000.0:
		if world.field.gas:
			_in_clouds(dt)
		else:
			_avoid_ground(dt)
	engine_level = lerpf(engine_level, 0.18 + throttle * 0.82 + (0.8 if boost else 0.0), 1.0 - exp(-dt * 5.0))
	var d := in_atmosphere()
	var hot := clampf(d * pow(maxf(speed, 0.0) / 1500.0, 2.0), 0.0, 1.0)
	heat = lerpf(heat, hot, 1.0 - exp(-dt * 1.5))

func _steer(dt: float, c: Controls, agility: float) -> void:
	steer = c.steer
	var up := world.up_at(position)
	var low := 1.0 - smoothstep(0.10, 0.45, altitude / world.ref.radius)
	# hovering turns on the spot; fast flight carves
	var slow := 1.0 - smoothstep(4.0, 45.0, speed)
	var want := Vector3(steer.y * 1.05, -steer.x * lerpf(0.85, 1.25, slow), 0.0) * agility
	_ang = _ang.lerp(want, 1.0 - exp(-5.0 * dt))
	if not Settings.auto_level:            # then a turn is flown as in space: the ship rolls with it and stays rolled
		rotate_basis(basis.z, -steer.x * low * 0.9 * dt)
	var yaw_axis := basis.y.lerp(up, low * 0.8).normalized() if basis.y.dot(up) > -0.95 else basis.y
	rotate_basis(yaw_axis, _ang.y * dt)
	var pitch_now := asin(clampf(forward().dot(up), -1.0, 1.0))
	var dp := _ang.x * dt
	if low > 0.4:
		dp = clampf(dp, deg_to_rad(-78.0) - pitch_now, deg_to_rad(78.0) - pitch_now) if absf(pitch_now) < 1.4 else dp
	rotate_basis(basis.x, dp)
	# keep the horizon level near the ground
	if Settings.auto_level and low > 0.01 and absf(pitch_now) < 1.35:
		var err := atan2(basis.x.dot(up), basis.y.dot(up))
		rotate_basis(basis.z, clampf(-err, -1.0, 1.0) * low * 2.4 * dt)
		if throttle <= 0.001 and absf(steer.y) < 0.05 and speed < 60.0:
			# Hold the pilot's line of sight when hovering above a docking lane.
			if not station or position.distance_to(station.position) > 1200.0:
				rotate_basis(basis.x, -pitch_now * dt * 0.8 * slow)
	_bank = lerpf(_bank, -steer.x * lerpf(0.30, 0.95, clampf(speed / 160.0, 0.0, 1.0)), 1.0 - exp(-3.6 * dt))

func rotate_basis(axis: Vector3, angle: float) -> void:
	if absf(angle) > 1e-7 and axis.length() > 0.5:
		basis = (Basis(axis.normalized(), angle) * basis).orthonormalized()

## The clouds of the giants have no bottom, only weight. The deeper, the thicker: they slow the fall, turn the nose up,
## and crush a ship that does not listen.
func _in_clouds(dt: float) -> void:
	_pull = lerpf(_pull, 0.0, 1.0 - exp(-7.0 * dt))
	_creak -= dt
	var deep := -ground
	if deep <= 0.0:
		return
	var up := world.up_at(position)
	var fall := -vel.dot(up) - lerpf(300.0, 0.0, clampf(deep / TOO_DEEP, 0.0, 1.0))
	if fall > 0.0:
		vel += up * fall * (1.0 - exp(-dt * 6.0))
	var k := clampf((deep - DEEP * 0.5) / (TOO_DEEP - DEEP * 0.5), 0.0, 1.5)
	if forward().dot(up) < 0.3:
		rotate_basis(basis.x, k * 2.2 * dt)
	if deep < DEEP:
		return
	if _creak <= 0.0:
		_creak = lerpf(5.0, 1.6, clampf(k, 0.0, 1.0))
		squeezed.emit()
		message.emit("The clouds press on the hull", "Climb")
	if deep > TOO_DEEP * 0.85:
		damage(dt * 0.12 * clampf(deep / TOO_DEEP, 0.5, 2.0))

## Manual flight starts to show the warp effect once the air thins and the ship is fast enough.
func free_warp() -> float:
	if phase != Phase.FLY:
		return 0.0
	var edge := maxf(world.ref.radius * 0.025, 3500.0)
	if world.air:
		edge = maxf(edge, world.air.top)
	var vacuum := smoothstep(edge * 0.7, edge * 1.12, altitude)
	return vacuum * smoothstep(2200.0, 13000.0, speed) * lerpf(0.58, 1.0, Warp.drive_intensity(speed))

## Local velocity trails the nose through a turn. At high speed it is capped for rendering.
func flight_velocity() -> Vector3:
	return vel if speed < SHIFT_SPEED else forward() * speed

func _advance(dt: float) -> void:
	var f := forward()
	var want := f * speed
	if speed < SHIFT_SPEED:
		var before := vel
		vel = vel.lerp(want, 1.0 - exp(-dt * 3.2)) if speed < 700.0 else want
		g_load = lerpf(g_load, (vel - before).length() / maxf(dt, 0.001) / 9.8, 0.1)
		var up0 := world.up_at(position)
		position += vel * dt
		carry(up0)
	else:
		vel = f * SHIFT_SPEED
		world.shift_origin(position, f, speed * dt)

## Rounds the planet: what was level stays level.
func carry(up0: Vector3) -> void:
	if altitude > world.ref.radius * 0.45:
		return
	var up1 := world.up_at(position)
	var ax := up0.cross(up1)
	var s := ax.length()
	if s > 1e-9:
		var q := Basis(ax / s, asin(minf(s, 1.0)))
		basis = (q * basis).orthonormalized()
		vel = q * vel

func _avoid_ground(dt: float) -> void:
	var up := world.up_at(position)
	var clear := world.altitude(position) - world.surface_height(position)
	# look ahead and pull the nose up in good time
	var danger := 0.0
	if speed > 25.0:
		for t: float in [0.45, 1.0, 1.9]:
			var p := position + vel * t
			var c := world.altitude(p) - world.surface_height(p)
			if c < 45.0 and footing.scatter:                                  # rocks are passed closer than the ground
				c = minf(c, world.altitude(p) - footing.scatter.roof(p, 7.0) + 6.0)
			danger = maxf(danger, clampf((14.0 - c) / (30.0 + speed * 0.25), 0.0, 1.0) * (1.25 - t * 0.35))
	_pull = lerpf(_pull, danger, 1.0 - exp(-7.0 * dt))
	if _pull > 0.01:
		rotate_basis(basis.x, _pull * 2.3 * dt)
	var min_clear := 3.2
	if clear < min_clear:
		var into := -vel.dot(up)
		position += up * (min_clear - clear)
		if into > 0.0:
			vel += up * into * 1.25
		if into > 14.0 and speed > 60.0:
			var hit := clampf(into / 160.0, 0.05, 0.4)
			speed *= 1.0 - hit
			damage(hit)
			scraped.emit(hit)
		elif into > 0.0 and forward().dot(up) < 0.1:
			rotate_basis(basis.x, 1.2 * dt)

func _sim_drive(dt: float, c: Controls) -> void:
	if c.take("land"):
		disengage()
		return
	if c.steer.length() > 0.9:
		_hover += dt
		if _hover > 0.35:
			_hover = 0.0
			disengage()
			return
	else:
		_hover = 0.0
	var orbital := OrbitalDock.is_route(auto_target)
	var b := world.sol.get_body(OrbitalDock.body(auto_target))
	var rel := world.body_offset(b, position)
	var goal := rel
	var on_site := auto_site.size() == 3
	var up_here := world.up_at(position)
	if orbital:
		var approach := OrbitalDock.approach_point(b)
		if b == world.ref:
			goal = D3.from3(world.from_body(approach) - position)
		else:
			goal = D3.add(rel, D3.from3(world.body_dir_to_render(b, approach)))
	elif on_site:
		# come down on the site from above, never along the ground, and stop short of it
		var up_site := world.body_dir_to_render(b, auto_site)
		var from_center := D3.mul(rel, -1.0)
		var r_now := D3.length(from_center)
		var cosang := (from_center[0] * up_site.x + from_center[1] * up_site.y + from_center[2] * up_site.z) / r_now
		var along := b.radius * acos(clampf(cosang, -1.0, 1.0))
		var hover := ARRIVE_HEIGHT + clampf((along - ARRIVE_SHORT * 1.5) * 0.32, 0.0, b.radius * 0.5)
		goal = D3.add(rel, D3.mul(D3.from3(up_site), b.radius + hover))
		goal = D3.sub(goal, D3.from3(up_here.cross(basis.x).normalized() * ARRIVE_SHORT))
		if world.field and b == world.ref:
			goal = D3.add(goal, D3.from3(up_site * world.surface_height(position + D3.to3(goal))))
	else:
		goal = D3.add(rel, D3.from3(world.inertial_to_render(_view)))
	var dist := D3.length(goal)
	var dir := D3.to3(goal).normalized() if dist > 0.001 else forward()
	if b != world.ref:
		# leave the old world behind before turning to the new one
		var clear := altitude / (world.ref.radius * 0.55)
		if clear < 1.0:
			var side := dir - up_here * minf(dir.dot(up_here), 0.0)
			dir = (up_here * (1.0 - clear * 0.75) + side.normalized() * (0.25 + 0.75 * clear)).normalized()
	dir = _around(dir, dist)
	var near := minf(_near, world.nearest_other(position))
	vmax = maxf(_local_limit() * 1.6, drive_k * near)
	var want := vmax
	# the nearer the goal, the slower: this limit is kept exactly, or the ship would slam into place
	var cap := dist * lerpf(0.8, 1.3, smoothstep(0.5, 6.0, dist / b.radius))
	if orbital:
		cap = dist * 0.72
	elif on_site:
		cap = maxf(dist * lerpf(0.6, 1.3, smoothstep(0.1, 3.0, dist / b.radius)), 60.0)
	cap = minf(cap, _wait_for_ground(0.12))
	# on the last stretch the nose turns to what there is to see while the ship glides on: the world
	# itself at a viewpoint, the landing site and the horizon above ground
	var glide := 0.0
	if on_site:
		glide = 1.0 - smoothstep(600.0, 3600.0, dist)
	elif b == world.ref:
		glide = 1.0 - smoothstep(0.2, 1.5, dist / b.radius)
	var go := forward().lerp(dir, glide).normalized()
	var aim := go.dot(dir)
	want *= clampf((aim - 0.2) / 0.75, 0.04, 1.0)
	speed = lerpf(speed, minf(want, cap), 1.0 - exp(-dt * (2.2 if want < speed else 1.6)))
	if speed > cap:
		speed = lerpf(speed, cap, 1.0 - exp(-dt * 9.0))
	# turn smoothly onto the course
	var nose := dir
	if glide > 0.0:
		var face := up_here.cross(basis.x).normalized() - up_here * 0.17 if on_site else D3.to3(D3.normalized(rel)) - basis.y * 0.13
		if orbital and station and station.route == auto_target:
			face = station.position - position
		nose = dir.lerp(face.normalized(), glide).normalized()
	var axis := forward().cross(nose)
	var ang := forward().angle_to(nose)
	if axis.length() > 1e-5:
		var turn := minf(ang, (0.25 + ang * 1.3) * dt * (1.4 + glide * 1.2))
		rotate_basis(axis.normalized(), turn)
		_bank = lerpf(_bank, clampf(-axis.dot(basis.y) * 1.4, -0.8, 0.8), 1.0 - exp(-2.5 * dt))
	if glide > 0.0 and not on_site:
		var north := world.inertial_to_render(b.pole)
		if north.dot(basis.y) < 0.0:
			north = -north
		rotate_basis(basis.z, clampf(0.16 - atan2(basis.x.dot(north), basis.y.dot(north)), -1.0, 1.0) * glide * 1.3 * dt)
	elif altitude < world.ref.radius * 0.6 and absf(forward().dot(up_here)) < 0.95:
		rotate_basis(basis.z, clampf(-atan2(basis.x.dot(up_here), basis.y.dot(up_here)), -1.0, 1.0) * 1.2 * dt)
	engine_level = lerpf(engine_level, 1.55, 1.0 - exp(-dt * 2.0))
	var step := minf(speed * dt, dist * 0.9)
	if speed < 3000.0:
		vel = go * speed
		var u0 := world.up_at(position)
		position += go * step
		carry(u0)
		if world.field and altitude < 9000.0 and not world.field.gas:
			_avoid_ground(dt)
	else:
		vel = go * SHIFT_SPEED
		world.shift_origin(position, go, step)
	heat = lerpf(heat, clampf(in_atmosphere() * pow(speed / 2600.0, 2.0), 0.0, 1.0), 1.0 - exp(-dt * 1.5))
	# Speed falls roughly in proportion to distance on approach. Use the actual
	# steering goal here, including the path over the horizon and the final offset.
	var stop := 18.0 if orbital else 260.0 if on_site else b.radius * 0.02
	var approach := log(maxf(dist / stop, 1.0)) / (0.64 if on_site else 0.82)
	if drive_elapsed == 0.0 and b == world.ref:
		drive_eta = approach + log(1.0 + dist / maxf(near, 500.0)) / 0.7 + ang
	drive_elapsed += dt
	drive_eta = maxf(0.1, drive_eta - dt)
	if b == world.ref and (near > dist * 0.25 or dist < 5000.0):
		# Converge gradually as the drive slows or takes a longer path around a world.
		drive_eta = move_toward(drive_eta, maxf(approach, 0.1), dt * 0.65)
	var done := dist < stop and (on_site or ang < 0.02)
	if done:
		var t := auto_target
		throttle = 0.12 if on_site and not orbital else 0.0
		speed = minf(speed, vmax) if on_site and not orbital else 0.0
		if orbital:
			vel = Vector3.ZERO
		phase = Phase.FLY
		auto_target = ""
		drive_eta = 0.0
		drive_changed.emit(false)
		arrived.emit(t)

## Bends a course so it never passes through a world. The way round is flown well above the ground,
## where the drive is fast, and sinks towards the goal as that comes into sight.
func _around(dir: Vector3, dist: float) -> Vector3:
	for id in world.sol.order:
		var b := world.sol.get_body(id)
		var o := world.body_offset(b, position)
		var d := D3.length(o)
		if d > b.radius * 400.0:
			continue
		var to := Vector3(o[0] / d, o[1] / d, o[2] / d)
		var ahead := dir.dot(to) * d
		if ahead <= 0.0:
			continue
		var r_goal := sqrt(maxf(dist * dist - 2.0 * dist * ahead + d * d, 0.0))
		var closest := sqrt(maxf(d * d - ahead * ahead, 0.0)) if ahead < dist else r_goal
		var need := minf(b.radius * 1.4, r_goal * 0.985)
		if closest >= need:
			continue
		var side := dir - to * dir.dot(to)
		side = side.normalized() if side.length() > 1e-4 else basis.y
		var a := asin(need / d) + 0.03 if need < d else PI * 0.5 + minf((need / d - 1.0) * 3.0, 0.6)
		dir = (to * cos(a) + side * sin(a)).normalized()
	return dir

# ---------------------------------------------------------------- looks

func _visuals(dt: float) -> void:
	gear = move_toward(gear, gear_target, dt * 0.75)
	_spring(dt)
	for i in _gears.size():
		var g := _gears[i]
		var front := g.name.begins_with("GearF")
		var k := 1.0 - gear
		g.rotation = Vector3(k * 1.75, 0, 0) if front else Vector3(-k * 1.75, 0, 0)
		g.scale = Vector3.ONE * lerpf(1.0, 0.72, k)
		g.position = _gear_rest[i] - Vector3(0, squat * gear, 0)       # the feet stay where they are
		g.visible = gear > 0.02
	# ---- the lift engines carry the ship near the ground, and the main engines are held back
	var want := 0.0
	match phase:
		Phase.TAKEOFF:
			want = 0.25 + 0.75 * smoothstep(0.1, Liftoff.SPOOL, leaving.time)
			want *= 1.0 - 0.75 * smoothstep(0.5, 2.2, leaving.burn)
		Phase.LANDING:
			want = 0.35 + 0.65 * (1.0 - smoothstep(15.0, 70.0, speed))
		Phase.FLY:
			want = (1.0 - smoothstep(8.0, 60.0, speed)) * 0.75
	jets = move_toward(jets, want, dt * (1.6 if want > jets else 1.1))
	var shake := heat * 0.05 + (0.018 if boost else 0.0)
	if phase == Phase.TAKEOFF:
		shake += 0.014 * jets * (1.0 - smoothstep(0.0, 1.5, leaving.time - Liftoff.SPOOL)) + 0.012 * smoothstep(0.0, 0.3, leaving.burn)
	body_node.rotation = Vector3(_ang.x * 0.10 + randf_range(-1, 1) * shake * 0.12, 0, _bank + randf_range(-1, 1) * shake * 0.1)
	body_node.position = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake
	body_node.position.y += squat * gear
	if phase == Phase.LANDING or (phase == Phase.FLY and speed < 30.0):
		body_node.position.y += sin(Time.get_ticks_msec() * 0.0021) * 0.10 * clampf(ground / 8.0 - 0.4, 0.0, 1.0)
	var burn := leaving.burn if phase == Phase.TAKEOFF else 0.0
	_share = move_toward(_share, 1.0 if phase == Phase.FLY or phase == Phase.DRIVE or burn > 0.0 else 0.35, dt * (3.0 if burn > 0.0 else 1.6))
	flame = clampf(engine_level, 0.0, 2.0) * _share
	for m in _flames:
		m.set_shader_parameter("power", flame)
	_glow.set_shader_parameter("power", flame)
	if console.visible:
		_panel.set_shader_parameter("lamp", 0.75 + flame * 0.32)
	for i in _lifts.size():
		_lifts[i].set_shader_parameter("power", jets * (0.9 + 0.1 * sin(Time.get_ticks_msec() * 0.031 + i)))
		_lift_nodes[i].visible = jets > 0.02
	_wash.light_energy = flame * 1.2 + jets * 0.5
	# ---- lamps: ahead in flight, down where it lands
	var down := phase == Phase.LANDING or phase == Phase.TAKEOFF
	var dark := world.sun_dir.dot(world.up_at(position)) < 0.03 or _lit < 0.1
	_beam.rotation.x = lerpf(_beam.rotation.x, -1.15 if down else -0.16, 1.0 - exp(-dt * 2.0))
	_beam.light_energy = move_toward(_beam.light_energy, 9.0 if lights_on or (dark and down) else 0.0, dt * 14.0)
	_beam.visible = _beam.light_energy > 0.05
	_flash = maxf(_flash - dt * 2.5, 0.0)
	_mat.set_shader_parameter("flash", _flash)
	if _kit.visible:
		_hardware.set_shader_parameter("power", flame)
		_hardware.set_shader_parameter("flash", _flash)
	_mat.set_shader_parameter("heat", heat)
	_mat.set_shader_parameter("heat_dir", (forward() - basis.y * 0.55).normalized())
	_mat.set_shader_parameter("lamp", 0.55 + 0.45 * float(fmod(Time.get_ticks_msec() * 0.001, 1.6) < 0.8))
	# ---- what is blown off the ground
	var blows := _dusty() and ground < 32.0 and (jets > 0.12 or speed > 40.0) and phase != Phase.LANDED
	if blows and not _dust.emitting:
		_air_for_dust()
	_dust.emitting = blows
	if blows:
		var up := world.up_at(position)
		_dust.position = world.surface_point(position, 0.4)
		_dust.basis = Basis(Quaternion(Vector3.UP, up))
		_dust.amount_ratio = clampf((34.0 - ground) / 22.0 * maxf(jets, 0.5), 0.05, 1.0) * (0.45 if _on_pad() else 1.0)
		_tint(_dust)
	ring.update(landing.spot if landing else null, landing.height if landing else 0.0, dt)

## Dust on the ground, spray on the sea, a breath of steam on a landing pad, nothing over clouds.
func _dusty() -> bool:
	return world.field != null and altitude < 9000.0 and world.firm(position)

func _on_pad() -> bool:
	return footing != null and footing.on_pad(world.surface_point(position))

func _tint(p: GPUParticles3D) -> void:
	var c := world.dust_color()
	if world.field.sea and world.ground_height(position) < 0.0:
		c = Vector3(0.55, 0.60, 0.63)
	elif _on_pad():
		c = c.lerp(Vector3(0.62, 0.62, 0.62), 0.75)
	var m: ShaderMaterial = p.draw_pass_1.surface_get_material(0)
	m.set_shader_parameter("color", c)
	# the plane of the ground, where the picture of a puff fades out instead of being cut off
	var b := p.basis
	var q := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	for i in 3:
		q[i] = world.surface_point(p.position + b.x.rotated(b.y, i * TAU / 3.0) * 13.0)
	var n: Vector3 = (q[2] - q[0]).cross(q[1] - q[0]).normalized()
	n = -n if n.dot(b.y) < 0.0 else n
	m.set_shader_parameter("ground", Vector4(n.x, n.y, n.z, -n.dot((q[0] + q[1] + q[2]) / 3.0)))

## One ring of dust, all at once.
func _blow(strength: float) -> void:
	if not _dusty() or ground > 25.0:
		return
	_air_for_dust()
	_kick.position = world.surface_point(position, 0.3)
	_kick.basis = Basis(Quaternion(Vector3.UP, world.up_at(position)))
	_kick.amount_ratio = strength * (0.45 if _on_pad() else 1.0)
	_tint(_kick)
	_kick.restart()

## The springs in the legs: they give when the ship comes down on them and stretch when the engines take its weight.
func _spring(dt: float) -> void:
	var g := clampf(world.ref.gravity / 9.8, 0.15, 1.2)
	var k := 95.0 * lerpf(0.4, 1.0, g)
	var goal := SLACK
	if phase == Phase.LANDED:
		goal = 0.0
	elif phase == Phase.TAKEOFF:
		goal = SLACK * smoothstep(0.35, Liftoff.SPOOL, leaving.time)
	for i in 2:
		_squat_v += ((goal - squat) * k - _squat_v * 8.5) * dt * 0.5
		squat = clampf(squat + _squat_v * dt * 0.5, -0.55, 0.4)

func fit_hull(state: GameState) -> void:
	var levels := Vector3(state.tier("drive"), state.tier("engine"), state.tier("shield"))
	_kit.visible = levels != Vector3.ZERO
	_hardware.set_shader_parameter("installed", levels)
	var plasma := levels.y >= 3.0
	_glow.set_shader_parameter("tint", Color(0.3, 1.0, 0.91) if plasma else Color(0.35, 0.62, 1.0))
	for m in _flames:
		m.set_shader_parameter("tint", Color(0.08, 0.84, 0.85) if plasma else Color(0.16, 0.42, 1.0))

func set_accent(c: Color) -> void:
	accent = c
	_mat.set_shader_parameter("accent", c)
	_hardware.set_shader_parameter("accent", c)

## What hills and clouds leave of the sun here, 0..1.
func sunlit(k: float) -> void:
	if absf(k - _lit) > 0.002:
		_lit = k
		_mat.set_shader_parameter("lit", k)
		_hardware.set_shader_parameter("lit", k)
