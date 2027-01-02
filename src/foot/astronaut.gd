class_name Astronaut
extends Node3D
## The player on foot: third-person movement under the real gravity of each world, a jetpack, and
## a body that is animated by a little arithmetic instead of recorded clips, so it adapts to any
## speed, slope and gravity.

signal footstep(hard: float)
signal printed(at: Vector3, side: float)     ## a boot stands on open ground here: -1 left, 1 right
signal touched(speed: float)
signal hurt(amount: float)
signal fainted
signal jet_changed(on: bool)

enum Surface { GROUND, WATER, METAL, ROCK }

const HEIGHT := 1.9
const RADIUS := 0.36
const WALK := 2.4
const RUN := 6.2
const AIR_SPEED := 8.5
const STEP := 0.55
const LEDGE_GRACE := 0.10              ## seconds to finish a jump started at the edge of a drop
const SOFT := 5.0                      ## landing speed the jetpack aims for
const CATCH := 24.0                    ## how hard it brakes to get there
const COMES := 0.3                     ## seconds until it has gone aboard or come out

## How each world feels, tuned from its real gravity: [fall, jump height, ground grip]
const FEEL := {
	"earth": [15.0, 1.15, 30.0], "moon": [2.9, 2.7, 13.0], "mars": [5.6, 1.9, 19.0], "io": [3.1, 2.6, 14.0],
	"europa": [2.6, 2.8, 11.0], "titan": [2.3, 2.9, 12.0], "pluto": [1.6, 3.2, 10.0],
	"mercury": [5.6, 1.9, 19.0], "venus": [13.5, 1.2, 28.0], "ganymede": [2.7, 2.8, 12.5], "callisto": [2.5, 2.8, 12.0],
	"triton": [1.8, 3.1, 10.5], "charon": [1.35, 3.4, 9.5], "enceladus": [1.15, 3.7, 9.0],
	"jupiter": [22.0, 0.85, 36.0], "saturn": [15.5, 1.1, 30.0], "uranus": [13.5, 1.2, 28.0], "neptune": [16.0, 1.1, 30.0]}

var world: World
var vel := Vector3.ZERO
var face := Vector3.FORWARD
var grounded := true
var jetting := false
var fuel := 1.0                        ## 0..1
var fuel_seconds := 2.6
var jet_power := 1.0
var oxygen := 1.0
var oxygen_seconds := 300.0
var breathing := false                 ## outside air is good
var health := 1.0
var speed := 0.0                       ## along the ground
var in_water := 0.0
var ground_normal := Vector3.UP
var aim := Vector3.INF                 ## where the tool points, render space
var solids: Array = []                 ## [Transform3D of anchor, Colliders]
var hazard := Callable()               ## (render pos) -> damage per second
var lamp_on := false
var there := 1.0                       ## 0 while on board. In between the body comes or goes grain by grain
var body: Array[MeshInstance3D] = []

var _air := 0.0
var _phase := 0.25                     # one cycle per pair of steps, left contact at 0
var _step_w := 0.0
var _pace := 0.0
var _stride_dir := Vector3.FORWARD
var _pose_normal := Vector3.UP
var _aim_dir := Vector3.FORWARD
var _lead := 0
var _ankles: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _boots: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _land_time := 1.0
var _walked_off := false
var _was_jump := false
var _catching := false                 # the jetpack is breaking a fall by itself
var _land_squash := 0.0
var _gap := 0.0                        # to the floor
var _hurt_wait := 0.0
var _idle := 0.0
var _parts: Dictionary = {}
var aside := false                     ## the camera is so close that the body is only in the way
var _model: Node3D
var _mat: ShaderMaterial
var _whole: Shader
var _grains: Shader
var _out := true
var _lit := 1.0
var _flames: Array[MeshInstance3D] = []
var _fmat: ShaderMaterial
var _jet := 0.0
var _smoke: GPUParticles3D
var _lamp: SpotLight3D
var _wash: OmniLight3D
var _aim_w := 0.0
var _scan_w := 0.0
var scanning := false
var _lean := Vector2.ZERO
var surface := Surface.GROUND

func _ready() -> void:
	_model = (load("res://assets/models/astronaut.glb") as PackedScene).instantiate()
	add_child(_model)
	_mat = ShaderMaterial.new()
	_whole = load("res://shaders/hero.gdshader")
	_grains = load("res://shaders/hero_fade.gdshader")
	_mat.shader = _whole
	for t: String in ["albedo", "orm", "normal"]:
		_mat.set_shader_parameter("tex_" + t, load("res://assets/models/astronaut_%s.png" % t))
	_mat.set_shader_parameter("lamp_color", Color(0.75, 0.92, 1.0))
	for m in Props.meshes(_model):
		m.material_override = _mat
		body.append(m)
	for n: String in ["Hips", "Chest", "Head", "ArmUL", "ArmLL", "ArmUR", "ArmLR", "Tool", "LegUL", "LegLL", "FootL", "LegUR", "LegLR", "FootR"]:
		_parts[n] = _model if _model.name == n else _model.find_child(n, true, false)
	_fmat = ShaderMaterial.new()
	_fmat.shader = load("res://shaders/exhaust.gdshader")
	_fmat.set_shader_parameter("dense", 4.0)
	_fmat.set_shader_parameter("tex_noise", load("res://assets/noise/cloud.png"))
	_fmat.set_shader_parameter("r0", 0.05)
	_fmat.set_shader_parameter("len", 0.75)
	for sx: float in [-1.0, 1.0]:
		var f := MeshInstance3D.new()
		f.mesh = Ship.tube(0.05, 0.75)
		f.material_override = _fmat
		f.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0))
		f.position = Vector3(sx * 0.235, -0.12, 0.285)      # the nozzles of the pack
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_part("Chest").add_child(f)
		_flames.append(f)
	_smoke = Fx.puffs(36, 1.1, 0.9)
	var pm := _smoke.process_material as ParticleProcessMaterial
	pm.direction = Vector3.DOWN
	pm.spread = 16.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 5.0
	pm.damping_min = 2.0
	pm.damping_max = 4.0
	_smoke.position = Vector3(0, 0.9, 0.34)
	_smoke.emitting = false
	((_smoke.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("color", Vector3(0.7, 0.72, 0.75))
	add_child(_smoke)
	_lamp = SpotLight3D.new()
	_lamp.spot_range = 38.0
	_lamp.spot_angle = 32.0
	_lamp.spot_attenuation = 0.8
	_lamp.light_color = Color(0.9, 0.95, 1.0)
	_lamp.light_energy = 0.0
	_lamp.position = Vector3(0, 0.25, -0.2)
	_lamp.rotation.x = -0.12
	_part("Head").add_child(_lamp)
	_wash = OmniLight3D.new()
	_wash.omni_range = 6.0
	_wash.light_color = Color(0.5, 0.72, 1.0)
	_wash.light_energy = 0.0
	_wash.position = Vector3(0, 0.6, 0.6)
	add_child(_wash)

## Steps out of the ship or goes aboard, softly unless the picture changes anyway.
func appear(out: bool, softly := false) -> void:
	_out = out
	if not out:
		jetting = false
		_smoke.emitting = false
	if not softly:
		there = 1.0 if out else 0.0
	_show()

## Once per frame.
func fade(dt: float) -> void:
	if there == (1.0 if _out else 0.0):
		return
	there = move_toward(there, 1.0 if _out else 0.0, dt / COMES)
	if not _out:                       # nobody stops dead at the door
		var travel := vel.slide(basis.y) * dt
		position += travel
		_animate(dt, basis.y, travel)
	_show()

func _show() -> void:
	visible = there > 0.0
	_mat.shader = _whole if there >= 1.0 else _grains
	_mat.set_shader_parameter("there", there)
	_lamp.light_energy = minf(_lamp.light_energy, LAMP * there)

## Leaves the view to the camera. The shadow stays.
func step_aside(on: bool) -> void:
	if on == aside:
		return
	aside = on
	for m in body:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _part(n: String) -> Node3D:
	return _parts[n]

func feel(i: int) -> float:
	return (FEEL.get(world.ref.id, FEEL["moon"]) as Array)[i]

func on_rebased(xf: Transform3D) -> void:
	transform = xf * transform
	vel = xf.basis * vel
	face = xf.basis * face
	ground_normal = xf.basis * ground_normal
	_pose_normal = xf.basis * _pose_normal
	if aim != Vector3.INF:
		aim = xf * aim

func place(p: Vector3, facing: Vector3, on_deck := false) -> void:
	var up := world.up_at(p)
	position = p
	face = (facing - up * facing.dot(up)).normalized()
	vel = Vector3.ZERO
	grounded = false
	_air = 0.0
	_walked_off = false
	_phase = 0.25
	_step_w = 0.0
	_pace = 0.0
	_stride_dir = Vector3.FORWARD
	_land_time = 1.0
	_lean = Vector2.ZERO
	ground_normal = up
	_pose_normal = up
	if on_deck:
		grounded = true
		surface = Surface.METAL
		_orient(up)
	else:
		settle()

## Drops straight onto whatever is below.
func settle() -> void:
	var g := _floor_under(position)
	if g < -1.0e5:
		return
	position += world.up_at(position) * (g - world.altitude(position))
	grounded = true
	_orient(world.up_at(position))

func chest() -> Vector3:
	return position + basis.y * 1.25

func muzzle() -> Vector3:
	var t := _part("Tool")
	return t.global_transform * Vector3(0, 0.0, -0.3)

## Altitude of the floor below p. Clouds are none.
func _floor_under(p: Vector3) -> float:
	return world.ground_height(p) if world.firm(p) else -1.0e6

func can_jump() -> bool:
	return grounded or (_walked_off and _air < LEDGE_GRACE)

func simulate(dt: float, c: Controls, cam_fwd: Vector3) -> void:
	var up := world.up_at(position)
	var g := feel(0)
	var f := cam_fwd - up * cam_fwd.dot(up)
	f = f.normalized() if f.length() > 0.01 else face
	var r := f.cross(up)
	var stick := c.steer.limit_length(1.0)
	var wish := f * stick.y + r * stick.x
	var mag := wish.length()
	var vs := vel.dot(up)
	var vh := vel - up * vs
	# ---- ground
	if grounded:
		_air = 0.0
		var top := lerpf(WALK, RUN, smoothstep(0.55, 0.95, mag)) * minf(mag * 1.6, 1.0)
		if c.boost:
			top *= 1.3
		top *= 1.0 - in_water * 0.55
		var climb := (wish / maxf(mag, 0.01)).dot(ground_normal)
		top *= clampf(1.0 + climb * 0.9, 0.45, 1.12)
		var want := wish / maxf(mag, 0.01) * top
		var grip := feel(2) * (1.0 if mag > 0.05 else 1.15)
		vh = vh.move_toward(want, grip * dt)
		if ground_normal.dot(up) < 0.60:                 # too steep to stand on
			var down := ground_normal - up * ground_normal.dot(up)
			vh += down.normalized() * g * 0.9 * dt
	else:
		_air += dt
		var ctrl := (9.0 if jetting else 3.2)
		# the suit steadies itself when the thumb lets go
		vh = vh.move_toward(wish * AIR_SPEED, ctrl * dt * maxf(mag, 0.6 if jetting else 0.22))
	# ---- jump, then jet
	# A quick tap may have ended before the frame. Only the held state sustains thrust.
	var pressed := c.take("jump") or (c.jump and not _was_jump)
	var again := pressed and not can_jump()
	_was_jump = c.jump
	if pressed and not again and in_water < 0.8:
		vs = sqrt(2.0 * g * feel(1))
		grounded = false
		_walked_off = false
		_air = 0.0
		_land_squash = 0.0
		position += up * 0.06
		footstep.emit(1.0)
	var jet := not grounded and fuel > 0.0 and (again or (c.jump and _air > 0.22))
	if jet:
		fuel = maxf(fuel - dt / fuel_seconds, 0.0)
		var lift := g + (7.5 + g * 0.25) * jet_power
		if vs < 6.5 * jet_power:
			vs += lift * dt
	else:
		if grounded:
			fuel = minf(fuel + dt / 1.8, 1.0)
		elif not c.jump:
			fuel = minf(fuel + dt / 9.0, 1.0)
	# the pack keeps a reserve for landing: it catches a hard fall by itself, just in time
	if jet or grounded:
		_catching = false
	elif vs < -SOFT * 1.6 and _gap < (vs * vs - SOFT * SOFT) / (2.0 * CATCH) + 0.6:
		_catching = true
	if _catching:
		vs = minf(vs + (CATCH + g) * dt, -SOFT)
		jet = true
	if jet != jetting:
		jetting = jet
		jet_changed.emit(jet)
	if not grounded:
		vs -= g * dt
		var term := -32.0 if world.ref.id != "titan" else -7.0
		vs = maxf(vs, term)
	# ---- move
	vel = vh + (up * vs if not grounded else Vector3.ZERO)
	var before := position
	position += vel * dt
	up = world.up_at(position)
	var alt := world.altitude(position)
	var floor_alt := _floor_under(position)
	# the sea: wade in to the chest, no further
	if world.field and world.field.sea:
		in_water = clampf(-floor_alt / 1.2, 0.0, 1.0)
		if floor_alt < -1.25 and alt < 0.5:
			position = before
			vel = Vector3.ZERO
			alt = world.altitude(position)
			floor_alt = world.ground_height(position)
	else:
		in_water = 0.0
	# buildings and rocks
	surface = Surface.WATER if in_water > 0.0 else Surface.GROUND
	if world.field and world.field.gas:
		surface = Surface.METAL
	var on_solid := false
	for s: Array in solids:
		var inv: Transform3D = (s[0] as Transform3D).affine_inverse()
		var res := (s[1] as Colliders).resolve(inv * position, RADIUS, HEIGHT, STEP)
		if res["hit"]:
			position = (s[0] as Transform3D) * (res["pos"] as Vector3)
			alt = world.altitude(position)
			floor_alt = _floor_under(position)
		var fl: float = res["floor"]
		if not is_nan(fl):
			var lp := inv * position
			lp.y = fl
			var a := world.altitude((s[0] as Transform3D) * lp)
			if a > floor_alt:
				floor_alt = a
				on_solid = true
				surface = Surface.ROCK if res["natural"] else Surface.METAL
	var gap := alt - floor_alt
	_gap = gap
	var snap := 0.45 if grounded else 0.0
	if gap <= snap and vs <= 0.5:
		if not grounded:
			_touchdown(-vs)
		grounded = true
		_walked_off = false
		position += up * (floor_alt - alt) * (1.0 if gap < 0.0 else minf(dt * 18.0, 1.0))
	elif gap > snap:
		if grounded:
			_walked_off = true
			vel += up * minf((position - before).dot(up) / maxf(dt, 0.001), 3.0)
		grounded = false
	if grounded:
		ground_normal = up if on_solid else world.surface_normal(position, 0.7)
	# ---- turn
	if aim != Vector3.INF:
		var to := aim - position
		to -= up * to.dot(up)
		if to.length() > 0.2:
			_turn_to(to.normalized(), up, dt, 9.0)
	elif mag > 0.08:
		_turn_to(wish.normalized(), up, dt, 9.0 if grounded else 5.0)
	_orient(up)
	speed = (vel - up * vel.dot(up)).length()
	_survive(dt)
	_animate(dt, up, (position - before).slide(up))

func _turn_to(d: Vector3, up: Vector3, dt: float, rate: float) -> void:
	var a := face.signed_angle_to(d, up)
	_lean.x = lerpf(_lean.x, clampf(a, -1.0, 1.0) * minf(speed / 6.0, 1.0), 1.0 - exp(-dt * 6.0))
	face = face.rotated(up, a * (1.0 - exp(-rate * dt)))

func _orient(up: Vector3) -> void:
	face = (face - up * face.dot(up)).normalized()
	basis = Basis.looking_at(face, up)

func _touchdown(v: float) -> void:
	_land_time = 0.0
	_land_squash = clampf(v / 9.0, 0.1, 1.0)
	touched.emit(v)
	_print(-1.0, position - basis.x * 0.12)
	_print(1.0, position + basis.x * 0.12)
	var safe := 13.0
	if v > safe:
		damage(clampf((v - safe) / 16.0, 0.05, 0.7))

## Metal under the boots, and not the ground.
func on_metal() -> bool:
	return surface == Surface.METAL

func _print(side: float, at: Vector3) -> void:
	if surface == Surface.GROUND:
		printed.emit(at, side)

func damage(a: float) -> void:
	if a <= 0.0 or health <= 0.0:
		return
	health = maxf(health - a, 0.0)
	_hurt_wait = 5.0
	hurt.emit(a)
	if health <= 0.0:
		fainted.emit()

func _survive(dt: float) -> void:
	if hazard.is_valid():
		var h: float = hazard.call(position)
		if h > 0.0:
			health = maxf(health - h * dt, 0.0)
			_hurt_wait = 3.0
			hurt.emit(h * dt)
			if health <= 0.0:
				fainted.emit()
	_hurt_wait -= dt
	if _hurt_wait < 0.0 and health > 0.0:
		health = minf(health + dt * 0.10, 1.0)
	if breathing:
		oxygen = minf(oxygen + dt * 0.35, 1.0)
	else:
		oxygen = maxf(oxygen - dt / oxygen_seconds, 0.0)
		if oxygen <= 0.0:
			var was := health
			health = maxf(health - dt * 0.05, 0.0)
			_hurt_wait = 1.0
			if health <= 0.0 and was > 0.0:
				fainted.emit()

# ---------------------------------------------------------------- animation

const LAMP := 5.0
const THIGH := 0.43
const SHIN := 0.39
const SOLE := 0.125
const SIDES := ["L", "R"]

## Each boot travels backwards at ground speed while planted. A smooth recovery arc
## returns it to the front with matching speed at both ends. Low gravity lengthens flight,
## keeping the same reach. Local targets survive a change of world origin.
func _stride(i: int, stride: float, run: float, floor_n: Vector3, air: float, rise: float) -> void:
	var side := -1.0 if i == 0 else 1.0
	var t := fposmod(_phase + i * 0.5, 1.0)
	var reach := minf(0.25 * stride, 0.355)
	var plant := 2.0 * reach / stride
	var along := reach - stride * t
	var lift := 0.0
	var roll := lerpf(0.23, 0.47, run)
	var pitch := 0.14 * (1.0 - smoothstep(0.0, 0.25, t / plant)) - roll * smoothstep(0.64, 1.0, t / plant)
	if t > plant:
		var u := (t - plant) / (1.0 - plant)
		var arc := sin(PI * u)
		arc *= arc
		along = lerpf(-reach, reach, smoothstep(0.0, 1.0, u))
		# Round off the longer strides before the leg can overextend.
		along += (stride - 2.0 * reach) * u * (1.0 - u) * (2.0 * u - 1.0) / (1.0 + 18.0 * u * u * (1.0 - u))
		lift = lerpf(0.085, 0.235, run) * arc * (1.2 - u * 0.4)
		pitch = lerpf(-roll, 0.14, smoothstep(0.15, 0.87, u)) - 0.42 * arc * run
	pitch *= _step_w
	var stance := 0.12 + absf(_stride_dir.x) * 0.27 * _step_w
	var p := Vector3(side * stance, 0.0, 0.0) + _stride_dir * along * _step_w
	p.y = -p.dot(floor_n) / floor_n.y + lift * _step_w
	# Rotate about the toe at push-off and the heel at contact. The ankle goes
	# round the pivot while the point that bears the weight stays planted.
	var flat := Basis(Quaternion(Vector3.UP, floor_n)) * Basis(Vector3.UP, -side * 0.08)
	var foot := flat * Basis(Vector3.RIGHT, pitch)
	var pivot := Vector3(0.0, 0.0, lerpf(-0.21, 0.11, smoothstep(-0.05, 0.05, pitch)))
	p += flat * pivot - foot * (pivot + Vector3.DOWN * SOLE)
	if air > 0.0:
		var lead := i == _lead
		var hang := Vector3(side * (0.16 + 0.06 * _jet), SOLE + (0.21 if lead else 0.14) + rise * 0.05,
				(-0.12 if lead else 0.23) + 0.17 * _jet)
		p = p.lerp(hang, air)
		foot = foot.slerp(Basis(Vector3.RIGHT, -0.42 - 0.33 * _jet), air)
	_ankles[i] = p
	_boots[i] = foot

## Two rigid links with a hinge at the knee. The hip rolls out to reach the boot, then
## pitches forward by the angle to the boot plus the bend from the law of cosines.
func _leg(i: int, hips: Node3D) -> void:
	var thigh := _part("LegU" + SIDES[i])
	var shin := _part("LegL" + SIDES[i])
	var boot := _part("Foot" + SIDES[i])
	var v := hips.basis.transposed() * (_ankles[i] - hips.position) - thigh.position
	var spread := shin.position.x + boot.position.x
	var down := sqrt(maxf(0.001, v.x * v.x + v.y * v.y - spread * spread))
	var roll := atan2(v.x, -v.y) - atan2(spread, down)
	var cosine := (down * down + v.z * v.z - THIGH * THIGH - SHIN * SHIN) / (2.0 * THIGH * SHIN)
	var knee := acos(clampf(cosine, -1.0, 0.999))
	var hip := atan2(-v.z, down) + atan2(SHIN * sin(knee), THIGH + SHIN * cos(knee))
	thigh.basis = Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, hip)
	shin.rotation.x = -knee
	boot.basis = (hips.basis * thigh.basis * shin.basis).transposed() * _boots[i]

func _animate(dt: float, up: Vector3, travel: Vector3) -> void:
	var light := clampf(1.0 - feel(0) / 12.0, 0.0, 1.0)
	# Use actual motion after collisions. Pushing on a wall should not make prints.
	var v := minf(speed, travel.length() / maxf(dt, 0.001))
	_pace = move_toward(_pace, v, 36.0 * dt)
	var run := smoothstep(2.0, 5.5, _pace)
	if v > 0.05:
		var direction := basis.transposed() * travel.normalized()
		direction.x *= 0.22                       # shorten lateral steps when mining or turning
		_stride_dir = _stride_dir.lerp(direction, 1.0 - exp(-dt * 16.0))
	var stride := lerpf(1.42, 3.18, run) * lerpf(1.0, 1.32, light * run)
	var old := _phase
	if grounded:
		_step_w = move_toward(_step_w, minf(v / 1.5, 1.0), dt * 7.5)
		_phase = fposmod(_phase + v * dt / (stride * maxf(_step_w, 0.35)), 1.0)
		_lead = 0 if cos(TAU * _phase) > 0.0 else 1
	_idle += dt
	_land_time += dt
	var squash := _land_squash * smoothstep(0.0, 0.085, _land_time) * (1.0 - smoothstep(0.085, 0.34, _land_time))
	_jet = lerpf(_jet, 1.0 if jetting else 0.0, 1.0 - exp(-dt * 12.0))
	_aim_w = lerpf(_aim_w, 1.0 if aim != Vector3.INF else 0.0, 1.0 - exp(-dt * 14.0))
	_scan_w = lerpf(_scan_w, 1.0 if scanning else 0.0, 1.0 - exp(-dt * 9.0))
	var vs := vel.dot(up)
	# Extend the legs just before contact, then absorb the impact over several frames.
	var air := 0.0 if grounded else smoothstep(0.0, 0.18, _air)
	if vs < 0.0:
		air *= smoothstep(0.0, maxf(0.5, -vs * 0.18), _gap)
	var move := _step_w * (1.0 - air)
	var beat := cos(TAU * _phase) * move
	var sway := sin(TAU * _phase) * move
	var rest := (1.0 - move) * (1.0 - air) * (1.0 - _aim_w)
	var breathe := sin(_idle * 1.65) * rest
	var bank := _lean.x * 0.15
	var pitch := -(0.05 + 0.20 * run) * move - air * (0.10 + 0.22 * _jet * clampf(v / 5.0, 0.0, 1.0)) - squash * 0.35
	_lean.x = lerpf(_lean.x, 0.0, 1.0 - exp(-dt * 3.0))
	var hips := _part("Hips")
	hips.rotation = Vector3(0.0, -beat * 0.065, -sway * 0.024)
	hips.position = Vector3(-sway * 0.023 + sin(_idle * 0.85) * rest * 0.017, 0.0, 0.0)
	# Keep collision normals responsive. Let the boot pose ease over terrain and deck seams.
	_pose_normal = _pose_normal.slerp(ground_normal, 1.0 - exp(-dt * 14.0)).normalized()
	var floor_n := basis.transposed() * _pose_normal
	floor_n.y = maxf(floor_n.y, 0.8)
	floor_n = floor_n.normalized()
	var bounce := cos(TAU * 2.0 * _phase)
	var height := lerpf(0.912 - 0.014 * bounce, 0.895 - 0.024 * bounce + 0.022 * light, run)
	hips.position.y = lerpf(0.953 + 0.003 * breathe, height, move) - 0.16 * squash
	for i in 2:
		_stride(i, stride, run, floor_n, air, clampf(vs / 5.0, -1.0, 1.0))
		# Lower the pelvis for the downhill leg rather than stretching the suit.
		var socket := hips.basis * _part("LegU" + SIDES[i]).position
		socket.x += hips.position.x
		var d := _ankles[i] - socket
		var reach := THIGH + SHIN - 0.002
		var limit := d.y + sqrt(maxf(0.01, reach * reach - d.x * d.x - d.z * d.z))
		# Soften the handoff when the two legs trade which one limits hip height.
		var blend := maxf(0.018 - absf(hips.position.y - limit), 0.0) / 0.018
		hips.position.y = minf(hips.position.y, limit) - blend * blend * 0.0045
	for i in 2:
		_leg(i, hips)
	if _out and grounded and v > 0.5 and (old < 0.5) != (_phase < 0.5):
		var left := _phase < 0.5
		footstep.emit(run * 0.7 + 0.2)
		_print(-1.0 if left else 1.0, transform * _ankles[0 if left else 1])
	var chest_n := _part("Chest")
	chest_n.rotation = Vector3(pitch + breathe * 0.022, beat * 0.16, bank + sway * 0.045)
	var head := _part("Head")
	head.rotation = Vector3(-pitch * 0.80 + sin(_idle * 0.74) * 0.045 * rest,
			-beat * 0.115 + sin(_idle * 0.37) * 0.18 * rest + bank, -bank * 0.63)
	for i in 2:
		var s2: String = SIDES[i]
		var sg := -1.0 if i == 0 else 1.0
		var sw := sg * (beat + 0.14 * sway) * lerpf(0.27, 0.57, run) - 0.18 * run * move + 0.20 * squash + breathe * 0.03
		var eb := 0.23 + lerpf(0.26, 0.97, run) * move + 0.23 * sg * beat + 0.25 * squash
		var out := 0.12 + 0.08 * run + 0.15 * squash
		sw = lerpf(sw, 0.25 - _jet * 0.35, air)
		eb = lerpf(eb, 0.65, air)
		out = lerpf(out, 0.62 + 0.10 * sin(_idle * 3.0 + i), air * lerpf(1.0, 0.8, _jet))
		var ub := Basis.from_euler(Vector3(sw, 0, sg * out))
		var lb := Basis.from_euler(Vector3(eb, 0, 0))
		if i == 1 and _aim_w > 0.01:
			# Keep the last aim in shoulder space as the tool returns to rest.
			if aim != Vector3.INF:
				_aim_dir = (chest_n.to_local(aim) - _part("ArmUR").position).normalized()
			ub = Basis(Quaternion(ub).slerp(Quaternion(Vector3.DOWN, _aim_dir), _aim_w))
			lb = lb.slerp(Basis.from_euler(Vector3(0.06, 0, 0)), _aim_w)
		if i == 0 and _scan_w > 0.01:
			ub = ub.slerp(Basis.from_euler(Vector3(1.15, -0.35, 0.10)), _scan_w)
			lb = lb.slerp(Basis.from_euler(Vector3(0.95, 0, 0)), _scan_w)
		_part("ArmU" + s2).basis = ub
		_part("ArmL" + s2).basis = lb
	_part("Tool").rotation.x = lerpf(-0.35 - 0.5 * run * move, -PI * 0.5, _aim_w)
	# ---- effects
	_fmat.set_shader_parameter("power", _jet * 1.1)
	for f in _flames:
		f.visible = _jet > 0.03
	_smoke.emitting = jetting
	_wash.light_energy = _jet * 1.6
	_lamp.light_energy = move_toward(_lamp.light_energy, LAMP if lamp_on else 0.0, dt * 12.0)
	_lamp.visible = _lamp.light_energy > 0.02

## Same rig and paint at every tier. The save already owns the four levels.
func fit_suit(state: GameState) -> void:
	_mat.set_shader_parameter("suit_tiers", Vector4(state.tier("jet"), state.tier("oxygen"), state.tier("laser"), state.tier("scanner")))

func set_accent(c: Color) -> void:
	_mat.set_shader_parameter("accent", c)

## What hills and clouds leave of the sun here, 0..1.
func sunlit(k: float) -> void:
	if absf(k - _lit) > 0.002:
		_lit = k
		_mat.set_shader_parameter("lit", k)
