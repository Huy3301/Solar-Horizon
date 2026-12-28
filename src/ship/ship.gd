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

enum Phase { LANDED, TAKEOFF, FLY, LANDING, DRIVE }

const GEAR_HEIGHT := 2.05
const LOCAL_SPEED := 230.0
const HOVER_TAKEOFF := 16.0
const STEEP := 0.10                    ## no landing where 1 - cos(slope) is more than this: 26 degrees
const BOOST_AGAIN := 0.3               ## an empty boost tank must fill up this far before it can be used again
const ARRIVE_HEIGHT := 460.0               ## the drive ends this high above the ground ...
const ARRIVE_SHORT := 1250.0               ## ... and this far before the landing site

var world: World
var phase := Phase.LANDED
var throttle := 0.0
var speed := 0.0                       ## forward, m/s; can be astronomically large
var vel := Vector3.ZERO                ## actual velocity while below ~10 km/s
var boost := false
var boost_energy := 1.0
var boost_dry := false                 ## ran empty, and has not filled up to BOOST_AGAIN yet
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
var boost_drain := 0.16
var shield_mult := 1.0
var drive_k := 1.05

# autopilot
var auto_target := ""                  ## body id
var _view := PackedFloat64Array()      ## where the drive stops when there is no site
var auto_site := PackedFloat64Array()  ## optional direction on that body
var _land_from := Transform3D.IDENTITY
var _land_pos := Vector3.ZERO
var _land_up := Vector3.UP
var _land_fwd := Vector3.FORWARD
var _land_t := 0.0
var _hands_off := false                 # the controls have been let go of since the landing began
var _land_len := 1.0
var _land_arch := 0.0
var _ang := Vector3.ZERO
var _bank := 0.0
var _near := LOCAL_SPEED
var _pull := 0.0
var _hurt_wait := 0.0
var _hover := 0.0
var lift := 0.0                        ## height of the pad under the gear

var body_node: Node3D                  ## visual, banks and shakes
var _gears: Array[Node3D] = []
var _mat: ShaderMaterial
var _lit := 1.0
var _glow: ShaderMaterial
var _share := 0.35                     # how much of the main engines' fire shows
var _flames: Array[ShaderMaterial] = []
var _lifts: Array[ShaderMaterial] = []
var _lift_nodes: Array[MeshInstance3D] = []
var _dust: GPUParticles3D
var _dust_mat: ParticleProcessMaterial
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
	_glow = ShaderMaterial.new()
	_glow.shader = load("res://shaders/glowdisc.gdshader")
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("Glow"):
			mi.material_override = _glow
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.material_override = _mat
			if mi.name.begins_with("Gear"):
				_gears.append(mi)
	for sx: float in [-1.0, 1.0]:
		_flames.append(_flame(Vector3(sx * 2.62, 0.22, 7.25), 0.80, 9.0, Vector3(0, 0, 1))[1])
		for q: Array in [[0.72, -5.0, 0.20], [3.7, 4.4, 0.27]]:
			var f := _flame(Vector3(sx * q[0], -0.72, q[1]), q[2], 3.0, Vector3(0, -1, 0))
			_lift_nodes.append(f[0])
			_lifts.append(f[1])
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
	_dust = Fx.puffs(90, 2.6, 5.5)
	_dust_mat = _dust.process_material
	_dust_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_dust_mat.emission_ring_axis = Vector3.UP
	_dust_mat.emission_ring_radius = 4.5
	_dust_mat.emission_ring_inner_radius = 1.0
	_dust_mat.emission_ring_height = 0.2
	_dust_mat.direction = Vector3(0, 0.25, 0)
	_dust_mat.spread = 180.0
	_dust_mat.flatness = 0.85
	_dust_mat.initial_velocity_min = 5.0
	_dust_mat.initial_velocity_max = 16.0
	_dust_mat.radial_accel_min = 2.0
	_dust_mat.radial_accel_max = 6.0
	_dust_mat.damping_min = 3.0
	_dust_mat.damping_max = 6.0
	_dust.emitting = false
	_dust.top_level = true
	add_child(_dust)

# ---------------------------------------------------------------- placement

func forward() -> Vector3:
	return -basis.z

## Sets the ship down at a spot, gear out, engines cold.
func park(p: Vector3, heading: Vector3) -> void:
	var up := world.surface_normal(p, 3.0).lerp(world.up_at(p), 0.35).normalized()
	basis = Basis.looking_at((heading - up * heading.dot(up)).normalized(), up)
	position = world.surface_point(p, lift) + up * GEAR_HEIGHT
	phase = Phase.LANDED
	throttle = 0.0
	speed = 0.0
	vel = Vector3.ZERO
	_ang = Vector3.ZERO
	_bank = 0.0
	gear = 1.0
	gear_target = 1.0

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

func on_rebased(xf: Transform3D) -> void:
	transform = xf * transform
	vel = xf.basis * vel
	_land_from = xf * _land_from
	_land_pos = xf * _land_pos
	_land_up = xf.basis * _land_up
	_land_fwd = xf.basis * _land_fwd
	_dust.position = xf * _dust.position

func in_atmosphere() -> float:
	return world.air.density(altitude) if world.air else 0.0

func can_drive() -> bool:
	return phase == Phase.FLY and altitude > world.ref.radius * 0.035

func can_land() -> bool:
	return phase == Phase.FLY and world.field != null and ground < 900.0 and speed < 700.0

# ---------------------------------------------------------------- commands

func take_off() -> void:
	if phase != Phase.LANDED:
		return
	phase = Phase.TAKEOFF
	_land_t = 0.0
	_land_from = transform
	gear_target = 1.0
	took_off.emit()

func begin_landing(spot := Vector3.INF, heading := Vector3.ZERO) -> bool:
	var p := spot
	if p == Vector3.INF:
		p = find_landing_spot()
		if p == Vector3.INF:
			var wet := world.field.sea and world.ground_height(position) < 0.6
			message.emit("No solid ground below" if wet else "Too steep to land here", "" if wet else "Try flatter ground")
			return false
	phase = Phase.LANDING
	_land_from = transform
	_land_t = 0.0
	_hands_off = false
	var up := world.up_at(p)
	_land_up = world.surface_normal(p, 3.0).lerp(up, 0.35).normalized()
	_land_pos = world.surface_point(p, lift) + _land_up * GEAR_HEIGHT
	var f := heading if heading != Vector3.ZERO else forward()
	f = (f - _land_up * f.dot(_land_up))
	_land_fwd = f.normalized() if f.length() > 0.01 else (basis.y - _land_up * basis.y.dot(_land_up)).normalized()
	_land_len = clampf(1.6 + position.distance_to(_land_pos) / 55.0, 3.6, 12.0)
	_land_arch = 0.0
	_land_arch = _arch()
	gear_target = 1.0
	return true

## Where the ship is on its way down, t from 0 to 1: first a glide to a point over the spot, then straight down.
func _glide(t: float) -> Vector3:
	var up := world.up_at(_land_pos)
	var over := _land_pos + up * clampf(_land_from.origin.distance_to(_land_pos) * 0.35, 9.0, 42.0)
	var t1 := smoothstep(0.0, 1.0, clampf(t / 0.62, 0.0, 1.0))
	var t2 := smoothstep(0.0, 1.0, clampf((t - 0.5) / 0.5, 0.0, 1.0))
	return _land_from.origin.lerp(over, t1).lerp(_land_pos, t2) + up * _land_arch * _bow(t)

## Rises and falls without a kink at either end.
func _bow(t: float) -> float:
	return pow(sin(PI * minf(t / 0.8, 1.0)), 2.0)

## How far that glide must bend upwards to clear the hills in between.
func _arch() -> float:
	var clear := func(t: float) -> float:
		var p := _glide(t)
		return world.altitude(p) - world.surface_height(p)
	var room := clampf(minf(clear.call(0.0), 13.0) * 0.7, 0.0, 9.0)
	var need := 0.0
	for i in range(1, 41):
		var t := i / 40.0 * 0.6
		need = maxf(need, (room - clear.call(t)) / _bow(t))
	return minf(need, 400.0)

## A dry patch near where the ship is heading: the nearest that is level. On a mountain side it can be 400 m away.
func find_landing_spot() -> Vector3:
	var up := world.up_at(position)
	var f := forward()
	f = (f - up * f.dot(up))
	f = f.normalized() if f.length() > 0.05 else basis.y
	var side := f.cross(up)
	var base := position + f * clampf(speed * 1.1, 0.0, 180.0)
	var best := Vector3.INF
	var best_s := INF
	for i in 70:
		var a := i * 2.399963
		var r := 7.0 * sqrt(float(i)) if i < 26 else 35.0 * pow(1.06, i - 25)
		if best_s < r * 0.0005:                       # nothing further out can be better
			break
		var p := base + (f * cos(a) + side * sin(a)) * r
		if world.field.sea and world.ground_height(p) < 0.6:
			continue
		var slope := 1.0 - world.surface_normal(p, 6.0).dot(up)
		var s := maxf(slope - 0.004, 0.0) * 5.0 + r * 0.0005
		if slope < STEEP and s < best_s:
			best_s = s
			best = p
	return best

func engage_drive(target: String, site := PackedFloat64Array()) -> void:
	auto_target = target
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

func disengage(quiet := false) -> void:
	if phase == Phase.DRIVE:
		phase = Phase.FLY
		throttle = 0.45
		speed = minf(speed, vmax)
		if not quiet:
			drive_changed.emit(false)
	auto_target = ""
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
			_sim_takeoff(dt)
		Phase.LANDING:
			_sim_landing(dt, c)
		Phase.DRIVE:
			_sim_drive(dt, c)
		_:
			_sim_fly(dt, c)
	# without this a held button would light the burner for one frame in every three
	if boost_energy <= 0.0:
		boost_dry = true
	elif boost_energy >= BOOST_AGAIN:
		boost_dry = false
	_hurt_wait -= dt
	if _hurt_wait <= 0.0:
		shield = minf(shield + dt * 0.12, 1.0)
	_visuals(dt)

func _sim_landed(dt: float) -> void:
	speed = 0.0
	vel = Vector3.ZERO
	engine_level = move_toward(engine_level, 0.0, dt * 0.7)
	boost_energy = minf(boost_energy + dt * 0.3, 1.0)

func _sim_takeoff(dt: float) -> void:
	_land_t += dt / 2.6
	var t := smoothstep(0.0, 1.0, clampf(_land_t, 0.0, 1.0))
	var up := world.up_at(position)
	var f := -_land_from.basis.z
	var level := Basis.looking_at((f - up * f.dot(up)).normalized(), up)
	position = _land_from.origin + up * HOVER_TAKEOFF * t * t
	basis = _land_from.basis.slerp(level, t).orthonormalized()
	engine_level = lerpf(engine_level, 0.75, 1.0 - exp(-dt * 4.0))
	if _land_t > 0.55:
		gear_target = 0.0
	if _land_t >= 1.0:
		phase = Phase.FLY
		speed = 6.0
		vel = up * 5.0
		throttle = maxf(throttle, 0.25)

func _sim_landing(dt: float, c: Controls) -> void:
	if c.steer.length() < 0.5 and c.throttle <= 0.5:
		_hands_off = true
	elif _hands_off and (c.steer.length() > 0.85 or c.throttle > 0.5) and can_call_off():
		call_off(c.throttle)                       # a fresh push: the pilot changed their mind
		return
	var before := position
	_land_t = minf(_land_t + dt / _land_len, 1.0)
	var up := world.up_at(_land_pos)
	var t1 := smoothstep(0.0, 1.0, clampf(_land_t / 0.62, 0.0, 1.0))
	var t2 := smoothstep(0.0, 1.0, clampf((_land_t - 0.5) / 0.5, 0.0, 1.0))
	position = _glide(_land_t)
	var h := world.surface_height(position) + GEAR_HEIGHT
	var a := world.altitude(position)
	if a < h:
		position += up * (h - a)
	var goal := Basis.looking_at(_land_fwd, _land_up)
	var level := Basis.looking_at((_land_fwd - up * _land_fwd.dot(up)).normalized(), up)
	basis = _land_from.basis.slerp(level, t1).slerp(goal, t2 * t2).orthonormalized()
	vel = (position - before) / maxf(dt, 0.0001)
	speed = vel.length()
	engine_level = lerpf(engine_level, 0.55 + 0.25 * t2, 1.0 - exp(-dt * 3.0))
	if _land_t >= 1.0:
		phase = Phase.LANDED
		throttle = 0.0
		speed = 0.0
		vel = Vector3.ZERO
		_ang = Vector3.ZERO
		touched_down.emit(1.0)
		landed.emit()

func can_call_off() -> bool:
	return phase == Phase.LANDING and _land_t < 0.75

## Gives the ship back to the pilot in the middle of a landing.
func call_off(thr := 0.0) -> void:
	if can_call_off():
		phase = Phase.FLY
		gear_target = 0.0
		throttle = maxf(thr, 0.3)
		speed = maxf(vel.length(), 20.0)

## Speed limit while the ground below is still being read from storage: the ship stays above it,
## at a height given in radii of the world.
func _wait_for_ground(height: float) -> float:
	return INF if world.ground_ready() else maxf(altitude - world.ref.radius * height, 0.0) * 0.6

func _local_limit() -> float:
	return LOCAL_SPEED * engine_mult

func _sim_fly(dt: float, c: Controls) -> void:
	if c.throttle >= 0.0:
		throttle = c.throttle
	throttle = clampf(throttle + c.throttle_delta, 0.0, 1.0)
	boost = c.boost and throttle > 0.05 and not boost_dry
	boost_energy = clampf(boost_energy + (-boost_drain if boost else 0.10) * dt, 0.0, 1.0)
	var others := world.nearest_other(position)
	var h := minf(_near, others)
	var limit := _local_limit()
	vmax = maxf(limit, 0.26 * engine_mult * h)
	var want := minf(throttle * vmax * (1.75 if boost else 1.0), _wait_for_ground(0.05))
	var rate := 1.1 if want > speed else 1.5
	if boost:
		rate = 1.9
	speed = lerpf(speed, want, 1.0 - exp(-rate * dt))
	_steer(dt, c, clampf(1.15 - speed / maxf(limit, 1.0) * 0.18, 0.62, 1.15) if h < 3000.0 else 0.8)
	_advance(dt)
	if world.field and altitude < 9000.0:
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
	var yaw_axis := basis.y.lerp(up, low * 0.8).normalized() if basis.y.dot(up) > -0.95 else basis.y
	rotate_basis(yaw_axis, _ang.y * dt)
	var pitch_now := asin(clampf(forward().dot(up), -1.0, 1.0))
	var dp := _ang.x * dt
	if low > 0.4:
		dp = clampf(dp, deg_to_rad(-78.0) - pitch_now, deg_to_rad(78.0) - pitch_now) if absf(pitch_now) < 1.4 else dp
	rotate_basis(basis.x, dp)
	# keep the horizon level near the ground
	if low > 0.01 and absf(pitch_now) < 1.35:
		var err := atan2(basis.x.dot(up), basis.y.dot(up))
		rotate_basis(basis.z, clampf(-err, -1.0, 1.0) * low * 2.4 * dt)
		if absf(steer.y) < 0.05 and speed < 60.0:      # ease back to level when hovering
			rotate_basis(basis.x, -pitch_now * dt * 0.8 * slow)
	_bank = lerpf(_bank, -steer.x * lerpf(0.30, 0.95, clampf(speed / 160.0, 0.0, 1.0)), 1.0 - exp(-3.6 * dt))

func rotate_basis(axis: Vector3, angle: float) -> void:
	if absf(angle) > 1e-7 and axis.length() > 0.5:
		basis = (Basis(axis.normalized(), angle) * basis).orthonormalized()

func _advance(dt: float) -> void:
	var f := forward()
	var want := f * speed
	if speed < 4000.0:
		var before := vel
		vel = vel.lerp(want, 1.0 - exp(-dt * 3.2)) if speed < 700.0 else want
		g_load = lerpf(g_load, (vel - before).length() / maxf(dt, 0.001) / 9.8, 0.1)
		var up0 := world.up_at(position)
		position += vel * dt
		_carry(up0)
	else:
		vel = f * 4000.0
		world.shift_origin(position, f, speed * dt)

## Rounds the planet: what was level stays level.
func _carry(up0: Vector3) -> void:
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
		else:
			rotate_basis(basis.x, 1.2 * dt)

func _sim_drive(dt: float, c: Controls) -> void:
	if c.take("land") or c.steer.length() > 0.9:
		_hover += dt
		if _hover > 0.35 or c.steer.length() <= 0.9:
			_hover = 0.0
			disengage()
			return
	else:
		_hover = 0.0
	var b := world.sol.get_body(auto_target)
	var rel := world.body_offset(b, position)
	var goal := rel
	var on_site := auto_site.size() == 3
	var up_here := world.up_at(position)
	if on_site:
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
	var dir := Vector3(goal[0] / dist, goal[1] / dist, goal[2] / dist)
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
	if on_site:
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
		_carry(u0)
		if world.field and altitude < 9000.0:
			_avoid_ground(dt)
	else:
		vel = go * 4000.0
		world.shift_origin(position, go, step)
	heat = lerpf(heat, clampf(in_atmosphere() * pow(speed / 2600.0, 2.0), 0.0, 1.0), 1.0 - exp(-dt * 1.5))
	var done := dist < 260.0 if on_site else dist < b.radius * 0.02 and ang < 0.02
	if done:
		var t := auto_target
		throttle = 0.12 if on_site else 0.0
		speed = minf(speed, vmax) if on_site else 0.0
		phase = Phase.FLY
		auto_target = ""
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
	for g in _gears:
		var front := g.name.begins_with("GearF")
		var k := 1.0 - gear
		g.rotation = Vector3(k * 1.75, 0, 0) if front else Vector3(-k * 1.75, 0, 0)
		g.scale = Vector3.ONE * lerpf(1.0, 0.72, k)
		g.visible = gear > 0.02
	var shake := heat * 0.05 + (0.018 if boost else 0.0)
	body_node.rotation = Vector3(_ang.x * 0.10 + randf_range(-1, 1) * shake * 0.12, 0, _bank)
	body_node.position = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake
	if phase == Phase.TAKEOFF or phase == Phase.LANDING or (phase == Phase.FLY and speed < 30.0):
		body_node.position.y += sin(Time.get_ticks_msec() * 0.0021) * 0.10
	# the lift jets carry the ship near the pad, and the main engines are held back
	_share = move_toward(_share, 1.0 if phase == Phase.FLY or phase == Phase.DRIVE else 0.35, dt * 1.3)
	flame = clampf(engine_level, 0.0, 2.0) * _share
	for m in _flames:
		m.set_shader_parameter("power", flame)
	_glow.set_shader_parameter("power", flame)
	var jets := 0.0
	if phase == Phase.TAKEOFF or phase == Phase.LANDING:
		jets = 1.0
	elif phase == Phase.FLY:
		jets = (1.0 - smoothstep(8.0, 60.0, speed)) * 0.75
	for i in _lifts.size():
		_lifts[i].set_shader_parameter("power", jets)
		_lift_nodes[i].visible = jets > 0.02
	_wash.light_energy = flame * 1.2
	_beam.light_energy = move_toward(_beam.light_energy, 9.0 if lights_on else 0.0, dt * 20.0)
	_beam.visible = _beam.light_energy > 0.05
	_flash = maxf(_flash - dt * 2.5, 0.0)
	_mat.set_shader_parameter("flash", _flash)
	_mat.set_shader_parameter("heat", heat)
	_mat.set_shader_parameter("heat_dir", (forward() - basis.y * 0.55).normalized())
	_mat.set_shader_parameter("lamp", 0.55 + 0.45 * float(fmod(Time.get_ticks_msec() * 0.001, 1.6) < 0.8))
	# dust blown off the ground
	var near_ground := world.field != null and altitude < 4000.0 and ground < 24.0 and (jets > 0.1 or speed > 40.0) and phase != Phase.LANDED
	_dust.emitting = near_ground
	if near_ground:
		var up := world.up_at(position)
		_dust.position = world.surface_point(position, 0.4)
		_dust.basis = Basis(Quaternion(Vector3.UP, up))
		_dust.amount_ratio = clampf((26.0 - ground) / 18.0, 0.08, 1.0)
		var dc := world.dust_color()
		(_dust.draw_pass_1.surface_get_material(0) as ShaderMaterial).set_shader_parameter("color", dc)

func set_accent(c: Color) -> void:
	accent = c
	_mat.set_shader_parameter("accent", c)

## What hills and clouds leave of the sun here, 0..1.
func sunlit(k: float) -> void:
	if absf(k - _lit) > 0.002:
		_lit = k
		_mat.set_shader_parameter("lit", k)
